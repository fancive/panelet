import AppKit
import SwiftUI

enum ResizeHandle: Equatable {
    case left, right, top, bottom
    case topLeft, topRight, bottomLeft, bottomRight

    var adjustsWidth: Bool {
        switch self {
        case .top, .bottom: return false
        default: return true
        }
    }

    var adjustsHeight: Bool {
        switch self {
        case .left, .right: return false
        default: return true
        }
    }

    var cursor: NSCursor {
        let position: NSCursor.FrameResizePosition
        switch self {
        case .left: position = .left
        case .right: position = .right
        case .top: position = .top
        case .bottom: position = .bottom
        case .topLeft: position = .topLeft
        case .topRight: position = .topRight
        case .bottomLeft: position = .bottomLeft
        case .bottomRight: position = .bottomRight
        }
        return .frameResize(position: position, directions: .all)
    }
}

enum ReadingResize {
    static let menuBarHeight: CGFloat = 10
    static let screenInset: CGFloat = 6
    static let snapStep: Double = 5
    static let minPercent: Double = 20
    static let maxPercent: Double = 100

    static func screenRect(in size: CGSize) -> CGRect {
        CGRect(
            x: screenInset,
            y: menuBarHeight + screenInset,
            width: max(1, size.width - screenInset * 2),
            height: max(1, size.height - menuBarHeight - screenInset * 2)
        )
    }

    static func windowFrame(for relative: CGRect, in screen: CGRect) -> CGRect {
        CGRect(
            x: screen.minX + relative.minX * screen.width,
            y: screen.minY + relative.minY * screen.height,
            width: relative.width * screen.width,
            height: relative.height * screen.height
        ).intersection(screen)
    }

    static func hitTest(_ point: CGPoint, frame: CGRect) -> ResizeHandle? {
        let cornerRadius: CGFloat = 10
        let corners: [(ResizeHandle, CGPoint)] = [
            (.topLeft, CGPoint(x: frame.minX, y: frame.minY)),
            (.topRight, CGPoint(x: frame.maxX, y: frame.minY)),
            (.bottomLeft, CGPoint(x: frame.minX, y: frame.maxY)),
            (.bottomRight, CGPoint(x: frame.maxX, y: frame.maxY)),
        ]
        var bestCorner: (handle: ResizeHandle, distance: CGFloat)?
        for (handle, corner) in corners {
            let d = hypot(point.x - corner.x, point.y - corner.y)
            if d <= cornerRadius, bestCorner == nil || d < bestCorner!.distance {
                bestCorner = (handle, d)
            }
        }
        if let bestCorner { return bestCorner.handle }

        let edgeRadius: CGFloat = 8
        let nearX = point.x >= frame.minX - edgeRadius && point.x <= frame.maxX + edgeRadius
        let nearY = point.y >= frame.minY - edgeRadius && point.y <= frame.maxY + edgeRadius

        let edges: [(ResizeHandle, CGFloat, Bool)] = [
            (.left, abs(point.x - frame.minX), nearY),
            (.right, abs(point.x - frame.maxX), nearY),
            (.top, abs(point.y - frame.minY), nearX),
            (.bottom, abs(point.y - frame.maxY), nearX),
        ]
        return edges
            .filter { $0.2 && $0.1 <= edgeRadius }
            .min(by: { $0.1 < $1.1 })?
            .0
    }

    static func anchorPoint(for handle: ResizeHandle, on frame: CGRect) -> CGPoint {
        switch handle {
        case .left: return CGPoint(x: frame.minX, y: frame.midY)
        case .right: return CGPoint(x: frame.maxX, y: frame.midY)
        case .top: return CGPoint(x: frame.midX, y: frame.minY)
        case .bottom: return CGPoint(x: frame.midX, y: frame.maxY)
        case .topLeft: return CGPoint(x: frame.minX, y: frame.minY)
        case .topRight: return CGPoint(x: frame.maxX, y: frame.minY)
        case .bottomLeft: return CGPoint(x: frame.minX, y: frame.maxY)
        case .bottomRight: return CGPoint(x: frame.maxX, y: frame.maxY)
        }
    }

    static func resized(from initial: CGRect,
                        handle: ResizeHandle,
                        point: CGPoint,
                        in screen: CGRect,
                        fine: Bool) -> (width: Double, height: Double) {
        let step = fine ? 1.0 : snapStep
        var width = Double(initial.width)
        var height = Double(initial.height)

        if handle.adjustsWidth {
            let signedHalf: CGFloat
            switch handle {
            case .left, .topLeft, .bottomLeft:
                signedHalf = screen.midX - point.x
            case .right, .topRight, .bottomRight:
                signedHalf = point.x - screen.midX
            case .top, .bottom:
                signedHalf = 0
            }
            let rawPercent = Double(2 * signedHalf / screen.width) * 100
            width = snapAndClamp(rawPercent, step: step) / 100
        }

        if handle.adjustsHeight {
            let signedHalf: CGFloat
            switch handle {
            case .top, .topLeft, .topRight:
                signedHalf = screen.midY - point.y
            case .bottom, .bottomLeft, .bottomRight:
                signedHalf = point.y - screen.midY
            case .left, .right:
                signedHalf = 0
            }
            let rawPercent = Double(2 * signedHalf / screen.height) * 100
            height = snapAndClamp(rawPercent, step: step) / 100
        }

        return (width, height)
    }

    static func snapAndClamp(_ rawPercent: Double, step: Double) -> Double {
        let clamped = min(maxPercent, max(minPercent, rawPercent))
        let snapped = (clamped / step).rounded() * step
        return min(maxPercent, max(minPercent, snapped))
    }

    /// Convert Panelet's upper-left normalized rect to AppKit bottom-left coordinates inside `visible`.
    static func screenFrame(for relative: CGRect, in visible: NSRect) -> NSRect {
        let left = (relative.minX * visible.width).rounded()
        let right = (relative.maxX * visible.width).rounded()
        let top = (relative.minY * visible.height).rounded()
        let bottom = (relative.maxY * visible.height).rounded()
        return NSRect(
            x: visible.minX + left,
            y: visible.maxY - bottom,
            width: max(1, right - left),
            height: max(1, bottom - top)
        )
    }
}

@MainActor
final class ReadingOverlayController: ObservableObject {
    private var panel: NSPanel?
    private var hosting: NSHostingView<ReadingFootprintView>?
    private var pulseTimer: Timer?
    private var generation = 0

    func show(relative: CGRect, in hostWindow: NSWindow?) {
        pulseTimer?.invalidate()
        pulseTimer = nil
        present(relative: relative, in: hostWindow)
    }

    func pulse(relative: CGRect, in hostWindow: NSWindow?) {
        pulseTimer?.invalidate()
        present(relative: relative, in: hostWindow)
        pulseTimer = Timer.scheduledTimer(withTimeInterval: 0.9, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.hide()
            }
        }
    }

    func hide() {
        pulseTimer?.invalidate()
        pulseTimer = nil
        guard let panel, panel.isVisible else { return }
        generation &+= 1
        let token = generation
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.16
            panel.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, self.generation == token else { return }
                self.panel?.orderOut(nil)
            }
        })
    }

    private func present(relative: CGRect, in hostWindow: NSWindow?) {
        guard let screen = hostWindow?.screen ?? NSScreen.main else { return }
        let targetFrame = ReadingResize.screenFrame(for: relative, in: screen.visibleFrame)
        let view = ReadingFootprintView(
            widthPercent: Int((relative.width * 100).rounded()),
            heightPercent: Int((relative.height * 100).rounded()),
            pixelWidth: Int(targetFrame.width.rounded()),
            pixelHeight: Int(targetFrame.height.rounded())
        )

        let panel = ensurePanel()
        hosting?.rootView = view
        generation &+= 1

        if !panel.isVisible {
            panel.setFrame(targetFrame, display: true)
            panel.alphaValue = 0
            order(panel, relativeTo: hostWindow)
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.12
                panel.animator().alphaValue = 1
            }
        } else {
            order(panel, relativeTo: hostWindow)
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.08
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                panel.animator().setFrame(targetFrame, display: true)
                panel.animator().alphaValue = 1
            }
        }
    }

    private func order(_ panel: NSPanel, relativeTo hostWindow: NSWindow?) {
        if let hostWindow, hostWindow.isVisible {
            panel.order(.below, relativeTo: hostWindow.windowNumber)
        } else {
            panel.orderFrontRegardless()
        }
    }

    private func ensurePanel() -> NSPanel {
        if let panel { return panel }
        let panel = NSPanel(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isReleasedWhenClosed = false
        panel.level = .normal
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.moveToActiveSpace, .transient, .ignoresCycle]
        let hosting = NSHostingView(rootView: ReadingFootprintView(
            widthPercent: 43, heightPercent: 50, pixelWidth: 600, pixelHeight: 450
        ))
        panel.contentView = hosting
        self.panel = panel
        self.hosting = hosting
        return panel
    }

    deinit {
        pulseTimer?.invalidate()
    }
}

private struct ReadingFootprintView: View {
    let widthPercent: Int
    let heightPercent: Int
    let pixelWidth: Int
    let pixelHeight: Int

    var body: some View {
        ZStack(alignment: .top) {
            RoundedRectangle(cornerRadius: 14)
                .fill(Color.accentColor.opacity(0.14))
            RoundedRectangle(cornerRadius: 14)
                .strokeBorder(Color.accentColor.opacity(0.85), lineWidth: 2)

            HStack(spacing: 6) {
                Text(localized("action.reading"))
                    .fontWeight(.semibold)
                Text("·")
                    .foregroundStyle(.secondary)
                Text("\(widthPercent)% × \(heightPercent)%")
                    .monospacedDigit()
                Text("·")
                    .foregroundStyle(.secondary)
                Text("\(pixelWidth) × \(pixelHeight)")
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            .font(.system(size: 12, weight: .medium))
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(.regularMaterial, in: Capsule())
            .overlay(Capsule().strokeBorder(.primary.opacity(0.14), lineWidth: 1))
            .padding(.top, 14)
        }
        .ignoresSafeArea()
    }
}

struct ReadingPreview: View {
    let rect: CGRect
    let onDragStart: (NSWindow?) -> Void
    let onResize: (_ width: Double, _ height: Double, _ hostWindow: NSWindow?) -> Void
    let onDragEnd: () -> Void

    @State private var hoveredHandle: ResizeHandle?
    @State private var activeHandle: ResizeHandle?

    private var widthPercent: Int { Int((rect.width * 100).rounded()) }
    private var heightPercent: Int { Int((rect.height * 100).rounded()) }

    var body: some View {
        ZStack {
            Canvas { context, size in
                context.fill(
                    Path(CGRect(x: 0, y: 0, width: size.width, height: ReadingResize.menuBarHeight)),
                    with: .color(.primary.opacity(0.08))
                )

                let screen = ReadingResize.screenRect(in: size)

                var guides = Path()
                guides.move(to: CGPoint(x: screen.midX, y: screen.minY))
                guides.addLine(to: CGPoint(x: screen.midX, y: screen.maxY))
                guides.move(to: CGPoint(x: screen.minX, y: screen.midY))
                guides.addLine(to: CGPoint(x: screen.maxX, y: screen.midY))
                context.stroke(guides, with: .color(.primary.opacity(0.09)),
                               style: StrokeStyle(lineWidth: 0.75, dash: [3, 3]))

                let frame = ReadingResize.windowFrame(for: rect, in: screen)
                let highlight = activeHandle ?? hoveredHandle
                let isActive = activeHandle != nil

                let windowPath = Path(roundedRect: frame, cornerRadius: 6)
                context.fill(windowPath, with: .color(.accentColor.opacity(isActive ? 0.28 : 0.20)))
                context.stroke(windowPath, with: .color(.accentColor), lineWidth: isActive ? 2 : 1.5)

                if frame.height >= 20 {
                    let titleBar = CGRect(x: frame.minX + 1, y: frame.minY + 1,
                                          width: max(0, frame.width - 2), height: min(8, frame.height * 0.22))
                    context.fill(Path(roundedRect: titleBar, cornerRadius: 5), with: .color(.accentColor.opacity(0.24)))
                }

                // Draw subtle corner & edge handles to afford direct manipulation.
                drawHandles(in: &context, frame: frame, highlighted: highlight)

                if frame.width >= 68, frame.height >= 28 {
                    let label = Text("\(widthPercent)% × \(heightPercent)%")
                        .font(.system(size: 11, weight: .semibold).monospacedDigit())
                        .foregroundStyle(Color.accentColor)
                    context.draw(label, at: CGPoint(x: frame.midX, y: frame.midY + 2), anchor: .center)
                }
            }

            ResizeInteractionOverlay(
                relative: rect,
                onHover: { hoveredHandle = $0 },
                onDragStart: { handle, window in
                    activeHandle = handle
                    onDragStart(window)
                },
                onResize: { width, height, window in
                    onResize(width, height, window)
                },
                onDragEnd: {
                    activeHandle = nil
                    onDragEnd()
                }
            )
        }
        .frame(width: 240, height: 150)
        .background(.quaternary.opacity(0.75))
        .clipShape(RoundedRectangle(cornerRadius: 9))
        .overlay(
            RoundedRectangle(cornerRadius: 9)
                .strokeBorder(activeHandle != nil ? Color.accentColor.opacity(0.45) : .primary.opacity(0.14), lineWidth: 1)
        )
        .accessibilityHidden(true)
    }

    private func drawHandles(in context: inout GraphicsContext, frame: CGRect, highlighted: ResizeHandle?) {
        // Side edge grips (visible pills on all 4 edges).
        let edgeLength: CGFloat = 14
        let edgeThickness: CGFloat = 3
        let edges: [(ResizeHandle, CGRect)] = [
            (.left, CGRect(x: frame.minX - edgeThickness / 2, y: frame.midY - edgeLength / 2, width: edgeThickness, height: edgeLength)),
            (.right, CGRect(x: frame.maxX - edgeThickness / 2, y: frame.midY - edgeLength / 2, width: edgeThickness, height: edgeLength)),
            (.top, CGRect(x: frame.midX - edgeLength / 2, y: frame.minY - edgeThickness / 2, width: edgeLength, height: edgeThickness)),
            (.bottom, CGRect(x: frame.midX - edgeLength / 2, y: frame.maxY - edgeThickness / 2, width: edgeLength, height: edgeThickness)),
        ]
        for (handle, pill) in edges {
            let hot = highlighted == handle
            let shown = (handle == .left || handle == .right) ? frame.height >= 26 : frame.width >= 34
            guard shown else { continue }
            let path = Path(roundedRect: pill.insetBy(dx: hot ? -0.5 : 0, dy: hot ? -0.5 : 0), cornerRadius: 2)
            context.fill(path, with: .color(hot ? .accentColor : .white.opacity(0.95)))
            context.stroke(path, with: .color(.accentColor), lineWidth: 1)
        }

        // Corner dots.
        let corners: [(ResizeHandle, CGPoint)] = [
            (.topLeft, CGPoint(x: frame.minX, y: frame.minY)),
            (.topRight, CGPoint(x: frame.maxX, y: frame.minY)),
            (.bottomLeft, CGPoint(x: frame.minX, y: frame.maxY)),
            (.bottomRight, CGPoint(x: frame.maxX, y: frame.maxY)),
        ]
        for (handle, center) in corners {
            let hot = highlighted == handle
            let r: CGFloat = hot ? 4.2 : 3.2
            let dot = Path(ellipseIn: CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2))
            context.fill(dot, with: .color(hot ? .accentColor : .white))
            context.stroke(dot, with: .color(.accentColor), lineWidth: 1.25)
        }
    }
}

private struct ResizeInteractionOverlay: NSViewRepresentable {
    let relative: CGRect
    let onHover: (ResizeHandle?) -> Void
    let onDragStart: (ResizeHandle, NSWindow?) -> Void
    let onResize: (Double, Double, NSWindow?) -> Void
    let onDragEnd: () -> Void

    func makeNSView(context: Context) -> ResizeInteractionNSView {
        let view = ResizeInteractionNSView()
        updateNSView(view, context: context)
        return view
    }

    func updateNSView(_ nsView: ResizeInteractionNSView, context: Context) {
        nsView.relative = relative
        nsView.onHover = onHover
        nsView.onDragStart = onDragStart
        nsView.onResize = onResize
        nsView.onDragEnd = onDragEnd
    }
}

private final class ResizeInteractionNSView: NSView {
    var relative: CGRect = Preferences.defaultReadingFrame
    var onHover: ((ResizeHandle?) -> Void)?
    var onDragStart: ((ResizeHandle, NSWindow?) -> Void)?
    var onResize: ((Double, Double, NSWindow?) -> Void)?
    var onDragEnd: (() -> Void)?

    private var trackingArea: NSTrackingArea?
    private var activeHandle: ResizeHandle?
    private var initialRelative: CGRect = .zero
    private var dragOffset: CGPoint = .zero
    private var lastWidthPercent: Int = 0
    private var lastHeightPercent: Int = 0

    override var isFlipped: Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    private func currentFrame() -> (screen: CGRect, frame: CGRect) {
        let screen = ReadingResize.screenRect(in: bounds.size)
        return (screen, ReadingResize.windowFrame(for: relative, in: screen))
    }

    override func mouseMoved(with event: NSEvent) {
        guard activeHandle == nil else { return }
        let point = convert(event.locationInWindow, from: nil)
        let handle = ReadingResize.hitTest(point, frame: currentFrame().frame)
        onHover?(handle)
        if let handle {
            handle.cursor.set()
        } else {
            NSCursor.arrow.set()
        }
    }

    override func mouseExited(with event: NSEvent) {
        guard activeHandle == nil else { return }
        onHover?(nil)
        NSCursor.arrow.set()
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let (_, frame) = currentFrame()
        guard let handle = ReadingResize.hitTest(point, frame: frame) else {
            super.mouseDown(with: event)
            return
        }
        activeHandle = handle
        initialRelative = relative
        let anchor = ReadingResize.anchorPoint(for: handle, on: frame)
        dragOffset = CGPoint(x: point.x - anchor.x, y: point.y - anchor.y)
        lastWidthPercent = Int((relative.width * 100).rounded())
        lastHeightPercent = Int((relative.height * 100).rounded())
        handle.cursor.set()
        onDragStart?(handle, window)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let handle = activeHandle else {
            super.mouseDragged(with: event)
            return
        }
        handle.cursor.set()
        let point = convert(event.locationInWindow, from: nil)
        let adjusted = CGPoint(x: point.x - dragOffset.x, y: point.y - dragOffset.y)
        let screen = ReadingResize.screenRect(in: bounds.size)
        let fine = event.modifierFlags.contains(.option)
        let (width, height) = ReadingResize.resized(
            from: initialRelative,
            handle: handle,
            point: adjusted,
            in: screen,
            fine: fine
        )
        let wPercent = Int((width * 100).rounded())
        let hPercent = Int((height * 100).rounded())
        guard wPercent != lastWidthPercent || hPercent != lastHeightPercent else { return }
        lastWidthPercent = wPercent
        lastHeightPercent = hPercent
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        onResize?(width, height, window)
    }

    override func mouseUp(with event: NSEvent) {
        guard activeHandle != nil else {
            super.mouseUp(with: event)
            return
        }
        activeHandle = nil
        onDragEnd?()
        let point = convert(event.locationInWindow, from: nil)
        let handle = bounds.contains(point) ? ReadingResize.hitTest(point, frame: currentFrame().frame) : nil
        onHover?(handle)
        if let handle {
            handle.cursor.set()
        } else {
            NSCursor.arrow.set()
        }
    }
}
