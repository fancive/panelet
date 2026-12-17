import SwiftUI
import AppKit

@MainActor final class ControllerPanel: NSPanel {
    private var commands = [CommandItem]()
    private var onSelect: ((Action) throws -> Action?)?
    private let feedback = PanelFeedback()
    private var lastKeyboardAction: Action?
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        level = .floating
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        collectionBehavior = [.moveToActiveSpace, .transient, .ignoresCycle]
        title = localized("panel.title")
    }

    func present(commands: [CommandItem], appName: String, target: Target, engine: WindowEngine,
                 onOpenSettings: (() -> Void)? = nil) {
        // Keep the original window identity across key presses, even if focus changes.
        present(commands: commands, displayID: target.display.id, appName: appName,
                onOpenSettings: onOpenSettings) { action in
            try engine.apply(action, to: target)
        }
    }

    func present(commands: [CommandItem], displayID: UInt32, appName: String,
                 onOpenSettings: (() -> Void)? = nil,
                 onSelect: @escaping (Action) throws -> Action?) {
        feedback.error = nil
        lastKeyboardAction = nil
        self.commands = commands
        self.onSelect = onSelect
        let screen = NSScreen.screens.first { ($0.deviceDescription[.init("NSScreenNumber")] as? NSNumber)?.uint32Value == displayID }
        guard let visible = (screen ?? NSScreen.main)?.visibleFrame else { dismiss(); return }
        let content = NSHostingView(rootView: ControllerView(
            commands: commands, appName: appName, feedback: feedback,
            width: min(682, visible.width),
            maxHeight: max(120, min(620, visible.height - 110)),
            pick: { [weak self] action in self?.apply(action) },
            openSettings: onOpenSettings.map { open in
                { [weak self] in
                    self?.dismiss()
                    open()
                }
            },
            exit: { [weak self] in self?.dismiss() }
        ))
        contentView = content
        let size = content.fittingSize
        let origin = NSPoint(x: (visible.midX - size.width / 2).rounded(), y: (visible.midY - size.height / 2).rounded())
        setFrame(NSRect(origin: origin, size: size), display: true)
        makeKeyAndOrderFront(nil)
    }

    override func sendEvent(_ event: NSEvent) {
        guard event.type == .keyDown else { super.sendEvent(event); return }
        if event.keyCode == 53 { dismiss(); return }
        guard event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty,
              !event.isARepeat else { return }
        if let item = commands.first(where: { $0.keyCode == event.keyCode }) {
            apply(item.action, fromKeyboard: true)
        } else {
            NSSound.beep()
        }
    }

    override func resignKey() {
        super.resignKey()
        if isVisible { dismiss() }
    }

    func dismiss() {
        guard onSelect != nil else { return }
        onSelect = nil
        lastKeyboardAction = nil
        orderOut(nil)
    }

    // Combine only within this session, without a timing threshold.
    private func combined(_ next: Action) -> Action {
        guard let last = lastKeyboardAction else { return next }
        switch (last, next) {
        case (.left, .top), (.top, .left), (.bottomLeft, .top), (.topRight, .left): return .topLeft
        case (.right, .top), (.top, .right), (.bottomRight, .top), (.topLeft, .right): return .topRight
        case (.left, .bottom), (.bottom, .left), (.topLeft, .bottom), (.bottomRight, .left): return .bottomLeft
        case (.right, .bottom), (.bottom, .right), (.topRight, .bottom), (.bottomLeft, .right): return .bottomRight
        default: return next
        }
    }

    private func apply(_ action: Action, fromKeyboard: Bool = false) {
        guard let onSelect else { return }
        let resolved = fromKeyboard ? combined(action) : action
        do {
            let applied = try onSelect(resolved)
            lastKeyboardAction = fromKeyboard ? applied : nil
            feedback.error = nil
        } catch {
            // Let the next key act independently after the app rejects a corner.
            lastKeyboardAction = nil
            feedback.error = error.localizedDescription
        }
    }
}

final class PanelFeedback: ObservableObject {
    @Published var error: String?
}

struct ControllerView: View {
    let commands: [CommandItem]
    let appName: String
    @ObservedObject var feedback: PanelFeedback
    let width: CGFloat
    let maxHeight: CGFloat
    let pick: (Action) -> Void
    let openSettings: (() -> Void)?
    let exit: () -> Void

    private var presets: [CommandItem] { commands.filter(\.isPreset) }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "rectangle.split.2x1.fill")
                    .font(.system(size: 18)).foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .background(.indigo.gradient, in: RoundedRectangle(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Panelet").font(.system(size: 16, weight: .semibold))
                    if let error = feedback.error {
                        Text(error).font(.callout).foregroundStyle(.red).lineLimit(2).help(error)
                    } else {
                        Text(localized("panel.target", appName)).font(.callout).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                Spacer()
                if let openSettings {
                    Button(action: openSettings) {
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.secondary)
                            .frame(width: 26, height: 26)
                            .background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 6))
                    }
                    .buttonStyle(.plain)
                    .help(localized("menu.settings"))
                    .accessibilityLabel(localized("menu.settings"))
                }
                Button(action: exit) {
                    HStack(spacing: 6) {
                        Text(localized("panel.exit")).font(.callout).foregroundStyle(.secondary)
                        KeyCap(label: "esc")
                    }
                }
                .buttonStyle(.plain).accessibilityLabel(localized("panel.exit"))
            }
            .padding(.horizontal, 20).padding(.vertical, 15)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    section(localized("panel.presets"), columns: min(3, max(1, presets.count)), items: presets)
                    section(localized("panel.halves"), columns: 4, items: ordered([.left, .right, .top, .bottom, .topLeft, .topRight, .bottomLeft, .bottomRight]))
                    section(localized("panel.thirds"), columns: 3, items: ordered([.firstThird, .middleThird, .lastThird]))
                    section(localized("panel.adjust"), columns: 3, items: ordered([.center, .fill, .restore]))
                }
                .padding(.horizontal, 20).padding(.vertical, 16)
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: min(maxHeight, 358 + 46 * CGFloat(max(0, (presets.count - 1) / 3))))
        }
        .frame(width: width)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 19))
        .overlay(RoundedRectangle(cornerRadius: 19).strokeBorder(.primary.opacity(0.12)))
        .clipShape(RoundedRectangle(cornerRadius: 19))
    }

    private func ordered(_ actions: [Action]) -> [CommandItem] {
        actions.compactMap { action in commands.first { $0.action == action } }
    }

    private func section(_ title: String, columns: Int, items: [CommandItem]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 7), count: columns), spacing: 7) {
                ForEach(items) { item in
                    CommandButton(item: item, expanded: columns == 1) { pick(item.action) }
                }
            }
        }
    }
}

private struct KeyCap: View {
    let label: String
    var body: some View {
        Text(label).font(.system(size: 11, weight: .medium, design: .rounded))
            .padding(.horizontal, 5).frame(minWidth: 21, minHeight: 21)
            .background(.background.opacity(0.85), in: RoundedRectangle(cornerRadius: 5))
            .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(.primary.opacity(0.13)))
    }
}

private struct CommandButton: View {
    let item: CommandItem
    let expanded: Bool
    let run: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: run) {
            HStack(spacing: 6) {
                CommandGlyph(action: item.action).frame(width: 20, height: 15)
                Text(item.title).font(.system(size: 12, weight: .medium)).lineLimit(1).minimumScaleFactor(0.85)
                if expanded, case .preset(let region) = item.action {
                    Text(presetSize(region))
                        .font(.callout).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                KeyCap(label: item.keyLabel)
            }
            .padding(.horizontal, 8).frame(height: 39)
            .background(hover ? Color.indigo.opacity(0.16) : Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).onHover { hover = $0 }.help(item.title)
    }
}

private struct CommandGlyph: View {
    let action: Action
    var body: some View {
        if action == .restore {
            Image(systemName: "arrow.uturn.backward").foregroundStyle(.indigo)
        } else {
            Canvas { context, size in
                let outline = CGRect(origin: .zero, size: size).insetBy(dx: 0.5, dy: 0.5)
                context.stroke(Path(roundedRect: outline, cornerRadius: 2), with: .color(.primary.opacity(0.45)), lineWidth: 1)
                let area = outline.insetBy(dx: 1.5, dy: 1.5)
                let region = portion
                let tile = CGRect(x: area.minX + region.minX * area.width, y: area.minY + region.minY * area.height,
                                  width: region.width * area.width, height: region.height * area.height)
                context.fill(Path(roundedRect: tile.intersection(area), cornerRadius: 1), with: .color(.indigo))
            }
        }
    }

    private var portion: CGRect {
        WindowEngine.iconRegion(for: action) ?? CGRect(x: 0.2, y: 0.2, width: 0.6, height: 0.6)
    }
}
