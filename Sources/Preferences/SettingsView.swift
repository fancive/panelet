import AppKit
import SwiftUI

enum RecordingTarget: Equatable {
    case globalShortcut
    case command(String)
}

struct PendingSwap: Identifiable, Equatable {
    let target: CommandItem
    let conflict: CommandItem
    let keyCode: UInt16
    var id: String { "\(target.id)-\(conflict.id)-\(keyCode)" }
    var keyLabel: String { Keycaps.labels[keyCode] ?? "?" }
}

@MainActor
final class SettingsRecorder: ObservableObject {
    @Published private(set) var target: RecordingTarget?
    @Published private(set) var liveModifiers: NSEvent.ModifierFlags = []
    @Published private(set) var error: String?
    @Published var pendingSwap: PendingSwap?

    private var monitor: Any?
    private var onRecordingChange: (Bool) -> Void = { _ in }

    var isRecording: Bool { target != nil }

    func start(_ target: RecordingTarget,
               preferences: Preferences,
               onRecordingChange: @escaping (Bool) -> Void,
               onError: @escaping (String) -> Void) {
        let wasRecording = self.target != nil
        self.onRecordingChange = onRecordingChange
        self.error = nil
        self.target = target
        self.liveModifiers = NSEvent.modifierFlags.intersection(Keycaps.supportedModifiers)
        if !wasRecording {
            onRecordingChange(true)
        }
        installMonitor(preferences: preferences, onError: onError)
    }

    func stop() {
        let wasRecording = target != nil
        removeMonitor()
        target = nil
        liveModifiers = []
        error = nil
        if wasRecording {
            onRecordingChange(false)
        }
    }

    func handleKey(keyCode: UInt16,
                   modifiers: NSEvent.ModifierFlags,
                   preferences: Preferences,
                   onError: (String) -> Void) {
        guard let target else { return }
        if keyCode == 53 && modifiers.isEmpty {
            stop()
            return
        }

        switch target {
        case .globalShortcut:
            let candidate = Shortcut(keyCode: keyCode, modifiers: modifiers)
            do {
                try preferences.setShortcut(candidate)
                stop()
            } catch {
                self.error = error.localizedDescription
            }

        case .command(let id):
            guard modifiers.isEmpty else {
                self.error = localized("key.noModifiers")
                return
            }
            guard Keycaps.labels[keyCode] != nil else {
                self.error = localized("key.unsupported")
                return
            }
            guard let item = preferences.commands.first(where: { $0.id == id }) else {
                stop()
                return
            }
            if item.keyCode == keyCode {
                stop()
                return
            }
            stop()
            assignKey(keyCode, to: item, preferences: preferences, onError: onError)
        }
    }

    func assignKey(_ code: UInt16,
                   to item: CommandItem,
                   preferences: Preferences,
                   onError: (String) -> Void) {
        if let conflict = preferences.command(boundTo: code), conflict.id != item.id {
            pendingSwap = PendingSwap(target: item, conflict: conflict, keyCode: code)
            return
        }
        do {
            try preferences.bind(code, to: item.id)
        } catch {
            onError(error.localizedDescription)
        }
    }

    private func installMonitor(preferences: Preferences, onError: @escaping (String) -> Void) {
        removeMonitor()
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { [weak self] event in
            let type = event.type
            let keyCode = event.keyCode
            let modifiers = event.modifierFlags.intersection(Keycaps.supportedModifiers)
            let isRepeat = event.isARepeat
            let consume = MainActor.assumeIsolated { () -> Bool in
                guard let self, self.target != nil, NSApp.modalWindow == nil else { return false }
                if type == .flagsChanged {
                    self.liveModifiers = modifiers
                    return false
                }
                if Keycaps.modifierKeyCodes.contains(keyCode) {
                    return false
                }
                if isRepeat {
                    return true
                }
                self.handleKey(keyCode: keyCode, modifiers: modifiers, preferences: preferences, onError: onError)
                return true
            }
            return consume ? nil : event
        }
    }

    private func removeMonitor() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
    }

    deinit {
        if let monitor {
            NSEvent.removeMonitor(monitor)
        }
    }
}

struct SettingsContent: View {
    let sizeLimit: NSSize
    let trusted: Bool
    let registeredOK: Bool
    let checkAccess: () -> Void
    let authorize: () -> Void
    let settings: SettingsView

    static func sizeLimit(for window: NSWindow, in visibleFrame: NSRect) -> NSSize {
        let size = window.contentRect(forFrameRect: visibleFrame).size
        return NSSize(width: min(620, max(600, size.width.rounded(.down))), height: size.height.rounded(.down))
    }

    static func constrainedOrigin(of frame: NSRect, in visible: NSRect) -> NSPoint {
        NSPoint(x: max(visible.minX, min(frame.minX, visible.maxX - frame.width)),
                y: max(visible.minY, min(frame.minY, visible.maxY - frame.height)))
    }

    var body: some View {
        VStack(spacing: 0) {
            if !trusted {
                HStack {
                    Image(systemName: "lock.fill").foregroundStyle(.secondary)
                    Text(localized("access.why"))
                    Spacer()
                    Button(localized("access.check"), action: checkAccess)
                    Button(localized("access.settings"), action: authorize)
                }
                .padding(12)
                Divider()
            }
            if !registeredOK {
                Label {
                    Text(localized("shortcut.warning")).foregroundStyle(.primary)
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                }
                .padding(10)
                Divider()
            }
            settings
        }
        .frame(width: sizeLimit.width)
        .frame(maxHeight: sizeLimit.height)
        .fixedSize()
    }
}

struct SettingsView: View {
    @ObservedObject var preferences: Preferences
    var onRecordingChange: (Bool) -> Void

    @StateObject private var recorder: SettingsRecorder
    @StateObject private var overlay = ReadingOverlayController()
    @State private var renaming: CommandItem?
    @State private var deleting: CommandItem?
    @State private var confirmingReset = false
    @State private var errorMessage: String?

    @MainActor init(preferences: Preferences,
                    recorder: SettingsRecorder? = nil,
                    onRecordingChange: @escaping (Bool) -> Void = { _ in }) {
        self.preferences = preferences
        self.onRecordingChange = onRecordingChange
        _recorder = StateObject(wrappedValue: recorder ?? SettingsRecorder())
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 12) {
                    Image(systemName: "keyboard").font(.title).foregroundStyle(.tint)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(localized("settings.open")).font(.headline)
                        Text(localized("settings.instructions"))
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    Spacer()
                    globalShortcutButton
                }
                if recorder.target == .globalShortcut, let error = recorder.error {
                    Text(error)
                        .font(.callout)
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    Text(localized("settings.presets")).font(.headline)
                    GroupBox {
                        let presets = preferences.commands.filter(\.isPreset)
                        VStack(spacing: 0) {
                            ForEach(presets) { item in
                                if item.id != presets.first?.id { Divider() }
                                presetRow(item).padding(.vertical, 6)
                            }
                        }
                        .padding(.horizontal, 6)
                    }
                    Text(localized("settings.save"))
                        .font(.callout).foregroundStyle(.secondary)
                    Text(localized("settings.actions")).font(.headline).padding(.top, 8)
                    GroupBox {
                        let columns = [GridItem(.flexible(), spacing: 30), GridItem(.flexible())]
                        LazyVGrid(columns: columns, spacing: 9) {
                            ForEach(preferences.commands.filter { !$0.isPreset }) { item in
                                HStack {
                                    Text(item.title)
                                    Spacer()
                                    keyRecorderButton(item)
                                }
                            }
                        }
                        .padding(6)
                    }
                }
            }
            .scrollBounceBehavior(.basedOnSize)

            HStack(spacing: 12) {
                if recorder.target != .globalShortcut, let error = recorder.error {
                    Text(error)
                        .font(.callout)
                        .foregroundStyle(.red)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text(localized("settings.recordHint"))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                Button(localized("settings.resetShortcuts")) {
                    recorder.stop()
                    confirmingReset = true
                }
                .disabled(!preferences.hasCustomShortcuts)
            }
        }
        .padding(22)
        .frame(idealWidth: 620, maxWidth: 620, idealHeight: 660, maxHeight: 660)
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { notification in
            if let window = notification.object as? NSWindow, window.styleMask.contains(.titled) {
                recorder.stop()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.willCloseNotification)) { notification in
            if let window = notification.object as? NSWindow, window.styleMask.contains(.titled) {
                recorder.stop()
                overlay.hide()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in
            recorder.stop()
            overlay.hide()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSMenu.didBeginTrackingNotification)) { _ in
            recorder.stop()
        }
        .onDisappear {
            recorder.stop()
            overlay.hide()
        }
        .sheet(item: $renaming) { item in
            RenameEditor(preferences: preferences, id: item.id, name: item.title)
        }
        .alert(localized("key.swapTitle"), isPresented: .init(
            get: { recorder.pendingSwap != nil }, set: { if !$0 { recorder.pendingSwap = nil } }
        ), presenting: recorder.pendingSwap) { swap in
            Button(localized("button.cancel"), role: .cancel) {}
            Button(localized("key.swapConfirm")) {
                perform { try preferences.bind(swap.keyCode, to: swap.target.id, swapOnConflict: true) }
            }
        } message: { swap in
            Text(localized("key.swapMessage", swap.keyLabel, swap.conflict.title, swap.target.title))
        }
        .alert(localized("preset.confirm", deleting?.title ?? ""), isPresented: .init(
            get: { deleting != nil }, set: { if !$0 { deleting = nil } }
        ), presenting: deleting) { item in
            Button(localized("button.cancel"), role: .cancel) {}
            Button(localized("button.delete"), role: .destructive) { perform { try preferences.delete(item.id) } }
        } message: { _ in
            Text(localized("preset.removal"))
        }
        .alert(localized("settings.resetConfirmTitle"), isPresented: $confirmingReset) {
            Button(localized("button.cancel"), role: .cancel) {}
            Button(localized("settings.resetConfirmButton"), role: .destructive) {
                perform { try preferences.resetShortcuts() }
            }
        } message: {
            Text(localized("settings.resetConfirmMessage"))
        }
        .alert(localized("settings.failed"), isPresented: .init(
            get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }
        )) {
            Button(localized("button.ok"), role: .cancel) {}
        } message: { Text(errorMessage ?? "") }
    }

    private var globalShortcutButton: some View {
        let isRecording = recorder.target == .globalShortcut
        let labelText: String = {
            guard isRecording else { return preferences.shortcut.label }
            let mods = Keycaps.modifierSymbols(for: recorder.liveModifiers)
            return mods.isEmpty ? localized("shortcut.recording") : mods + "…"
        }()

        return HStack(spacing: 4) {
            Button {
                if isRecording {
                    recorder.stop()
                } else {
                    recorder.start(.globalShortcut, preferences: preferences,
                                   onRecordingChange: onRecordingChange) { errorMessage = $0 }
                }
            } label: {
                Text(labelText)
                    .font(.system(size: 13, weight: .medium))
                    .monospaced()
                    .frame(minWidth: 112)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(
                        RoundedRectangle(cornerRadius: 7)
                            .fill(isRecording ? Color.accentColor.opacity(0.14) : Color.primary.opacity(0.06))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 7)
                            .strokeBorder(isRecording ? Color.accentColor : Color.primary.opacity(0.15),
                                          lineWidth: isRecording ? 1.5 : 1)
                    )
            }
            .buttonStyle(.plain)
            .help(isRecording ? localized("shortcut.cancelHint") : localized("settings.change"))
            .accessibilityLabel(localized("settings.shortcut"))
            .accessibilityValue(preferences.shortcut.label)
            .contextMenu {
                if preferences.shortcut != Preferences.defaultShortcut {
                    Button(localized("shortcut.resetDefault", Preferences.defaultShortcut.label)) {
                        recorder.stop()
                        perform { try preferences.setShortcut(Preferences.defaultShortcut) }
                    }
                }
            }

            if isRecording {
                Button {
                    recorder.stop()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.borderless)
                .help(localized("button.cancel"))
                .accessibilityLabel(localized("button.cancel"))
            }
        }
    }

    @ViewBuilder private func presetRow(_ item: CommandItem) -> some View {
        if case .preset(let rect) = item.action {
            if item.id == "reading" {
                HStack(alignment: .center, spacing: 18) {
                    ReadingPreview(
                        rect: rect,
                        onDragStart: { hostWindow in
                            recorder.stop()
                            overlay.show(relative: preferences.readingFrame, in: hostWindow)
                        },
                        onResize: { width, height, hostWindow in
                            perform { try preferences.setReadingSize(width: width, height: height) }
                            overlay.show(relative: preferences.readingFrame, in: hostWindow)
                        },
                        onDragEnd: {
                            overlay.hide()
                        }
                    )
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(item.title).font(.headline).lineLimit(1)
                                    Text(localized("preset.builtIn")).font(.caption).foregroundStyle(.secondary)
                                }
                                Text(presetSize(rect))
                                    .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                            }
                            Spacer()
                            Button(localized("button.rename"), systemImage: "pencil") {
                                recorder.stop()
                                renaming = item
                            }
                            .labelStyle(.iconOnly).buttonStyle(.borderless).help(localized("button.rename"))

                            Button(localized("reading.resetSize"), systemImage: "arrow.counterclockwise") {
                                recorder.stop()
                                perform { try preferences.resetReadingSize() }
                                overlay.pulse(relative: preferences.readingFrame, in: settingsWindow)
                            }
                            .labelStyle(.iconOnly).buttonStyle(.borderless)
                            .disabled(preferences.isReadingDefault)
                            .help(localized("reading.resetSize"))

                            keyRecorderButton(item)
                        }

                        ReadingSizeControls(preferences: preferences, recorder: recorder) { width, height in
                            perform { try preferences.setReadingSize(width: width, height: height) }
                            overlay.pulse(relative: preferences.readingFrame, in: settingsWindow)
                        }

                        Text(localized("reading.dragHint"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.vertical, 4)
            } else {
                HStack(spacing: 12) {
                    PresetPreview(rect: rect)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.title).lineLimit(1)
                        Text(presetSize(rect))
                            .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                    }
                    Spacer()
                    Button(localized("button.rename"), systemImage: "pencil") {
                        recorder.stop()
                        renaming = item
                    }
                    .labelStyle(.iconOnly).buttonStyle(.borderless).help(localized("button.rename"))

                    Button(localized("button.delete"), systemImage: "trash", role: .destructive) {
                        recorder.stop()
                        deleting = item
                    }
                    .labelStyle(.iconOnly).buttonStyle(.borderless).disabled(!item.canDelete)
                    .help(item.canDelete ? localized("preset.delete") : localized("preset.permanent"))

                    keyRecorderButton(item)
                }
            }
        }
    }

    private func keyRecorderButton(_ item: CommandItem) -> some View {
        let isRecording = recorder.target == .command(item.id)
        return Button {
            if isRecording {
                recorder.stop()
            } else {
                recorder.start(.command(item.id), preferences: preferences,
                               onRecordingChange: onRecordingChange) { errorMessage = $0 }
            }
        } label: {
            Text(isRecording ? localized("key.recording") : item.keyLabel)
                .font(.system(size: 12, weight: .medium))
                .monospaced()
                .frame(width: 82, height: 24)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(isRecording ? Color.accentColor.opacity(0.14) : Color.primary.opacity(0.05))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .strokeBorder(isRecording ? Color.accentColor : Color.primary.opacity(0.14),
                                      lineWidth: isRecording ? 1.5 : 1)
                )
        }
        .buttonStyle(.plain)
        .help(isRecording ? localized("shortcut.cancelHint") : localized("key.clickToRecord"))
        .accessibilityLabel(localized("key.label", item.title, item.keyLabel))
        .contextMenu {
            KeyMenuContent(selection: item.keyCode) { code in
                recorder.stop()
                recorder.assignKey(code, to: item, preferences: preferences) { errorMessage = $0 }
            }
        }
    }

    private var settingsWindow: NSWindow? {
        if let key = NSApp.keyWindow, key.styleMask.contains(.titled) { return key }
        return NSApp.windows.first { $0.isVisible && $0.styleMask.contains(.titled) }
    }

    private func perform(_ change: () throws -> Void) {
        do { try change() } catch { errorMessage = error.localizedDescription }
    }
}

private struct ReadingSizeControls: View {
    @ObservedObject var preferences: Preferences
    @ObservedObject var recorder: SettingsRecorder
    let onChange: (Double, Double) -> Void

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 8) {
            dimensionRow(title: localized("reading.width"), axis: .width)
            dimensionRow(title: localized("reading.height"), axis: .height)
        }
    }

    private enum Axis { case width, height }

    private func dimensionRow(title: String, axis: Axis) -> some View {
        func percent() -> Int {
            let size = preferences.readingFrame.size
            let value = axis == .width ? size.width : size.height
            return min(100, max(20, Int((value * 100).rounded())))
        }

        func apply(_ next: Int) {
            let clamped = min(100, max(20, next))
            // The displayed 43% may represent exactly 3/7. Preserve untouched values.
            guard clamped != percent() else { return }
            let size = preferences.readingFrame.size
            let fraction = Double(clamped) / 100
            onChange(axis == .width ? fraction : size.width, axis == .height ? fraction : size.height)
        }

        return GridRow {
            Text(title)
                .font(.callout)
                .foregroundStyle(.secondary)
            HStack(spacing: 4) {
                PercentageField(percent: percent, preferences: preferences, recorder: recorder, onCommit: apply)
                    .frame(width: 54)
                    .accessibilityLabel(title)
                Text("%")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Stepper(
                "",
                value: Binding(get: percent, set: { next in
                    recorder.stop()
                    apply(next)
                }),
                in: 20...100,
                step: 1
            )
            .labelsHidden()
            .controlSize(.small)
            .accessibilityLabel(title)
        }
    }
}

// Keep drafts in the native field editor. Focus must stop the local shortcut
// monitor synchronously, before the next key can reach it.
private struct PercentageField: NSViewRepresentable {
    let percent: () -> Int
    let preferences: Preferences
    let recorder: SettingsRecorder
    let onCommit: (Int) -> Void

    final class Field: NSTextField {
        var input: PercentageField?
        var editingSize: CGSize?

        override func becomeFirstResponder() -> Bool {
            // Focus can arrive before SwiftUI refreshes after a drag, reset or sibling edit.
            if let input, currentEditor() == nil {
                editingSize = input.preferences.readingFrame.size
                stringValue = String(input.percent())
            }
            guard super.becomeFirstResponder() else { return false }
            if let input, input.recorder.isRecording { input.recorder.stop() }
            return true
        }

        override func textDidEndEditing(_ notification: Notification) {
            // AppKit can focus the next field inside super, so commit before Tab traversal.
            if let input, !input.recorder.isRecording, editingSize == input.preferences.readingFrame.size,
               let editor = notification.object as? NSText,
               let next = Int(editor.string.trimmingCharacters(in: .whitespacesAndNewlines)) {
                input.onCommit(next)
            }
            super.textDidEndEditing(notification)
            if let input, currentEditor() == nil { stringValue = String(input.percent()) }
        }
    }

    func makeNSView(context: Context) -> Field {
        let field = Field()
        field.bezelStyle = .roundedBezel
        field.alignment = .right
        field.font = .monospacedDigitSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
        return field
    }

    func updateNSView(_ field: Field, context: Context) {
        // A drag, reset or step can invalidate the draft even if the displayed percentage is unchanged.
        if field.currentEditor() != nil, recorder.isRecording || field.editingSize != preferences.readingFrame.size {
            field.abortEditing()
        }
        field.input = self
        if field.currentEditor() == nil { field.stringValue = String(percent()) }
    }
}

private struct KeyMenuContent: View {
    let selection: UInt16
    let choose: (UInt16) -> Void

    var body: some View {
        keys(Keycaps.groups[0])
        Divider()
        Menu(localized("key.numbers")) { keys(Keycaps.groups[1]) }
        Menu(localized("key.letters")) { keys(Keycaps.groups[2]) }
        Menu(localized("key.symbols")) { keys(Keycaps.groups[3]) }
        Menu(localized("key.function")) { keys(Keycaps.groups[4]) }
    }

    private func keys(_ group: [UInt16]) -> some View {
        ForEach(group, id: \.self) { code in
            Button { choose(code) } label: {
                let name = Keycaps.labels[code] ?? "?"
                if code == selection { Label(name, systemImage: "checkmark") } else { Text(name) }
            }
        }
    }
}

private struct RenameEditor: View {
    let preferences: Preferences
    let id: String
    @State var name: String
    @State private var problem: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(localized("preset.rename")).font(.headline)
            TextField(localized("preset.name"), text: $name)
            if let problem { Text(problem).foregroundStyle(.red) }
            HStack {
                Spacer()
                Button(localized("button.cancel")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(localized("button.save")) {
                    do {
                        try preferences.rename(id, to: name)
                        dismiss()
                    } catch { problem = error.localizedDescription }
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .frame(width: 320).padding(20)
    }
}

private struct PresetPreview: View {
    let rect: CGRect
    var body: some View {
        Canvas { context, size in
            let frame = rect.applying(.init(scaleX: size.width, y: size.height))
            context.fill(Path(roundedRect: frame, cornerRadius: 2), with: .color(.accentColor))
        }
        .frame(width: 64, height: 40)
        .background(.quaternary)
        .clipShape(RoundedRectangle(cornerRadius: 5))
        .accessibilityHidden(true)
    }
}
