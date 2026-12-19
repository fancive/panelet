import AppKit
import SwiftUI

@MainActor private final class TestWindow: WindowAccess {
    let id = UUID()
    let otherID = UUID()
    var focusOnOther = false
    var rejectsQuarter = false
    var writes = [UUID]()
    var otherFrame = CGRect(x: 20, y: 50, width: 850, height: 560)
    let displays = [Display(id: 1, frame: CGRect(x: 0, y: 0, width: 1400, height: 930),
                            usable: CGRect(x: 0, y: 30, width: 1400, height: 900), primary: true)]
    var frame = CGRect(x: 40, y: 70, width: 880, height: 640)
    func focusedID() throws -> UUID { focusOnOther ? otherID : id }
    func frame(of id: UUID) throws -> CGRect { id == otherID ? otherFrame : frame }
    func setFrame(_ frame: CGRect, of id: UUID) throws {
        if rejectsQuarter && frame.width == 700 && frame.height == 450 { throw Notice("无法贴角") }
        writes.append(id)
        if id == otherID { otherFrame = frame } else { self.frame = frame }
    }
}

@main
struct PanelTests {
    @MainActor static func main() throws {
        let application = NSApplication.shared
        application.setActivationPolicy(.accessory)
        application.finishLaunching()
        let requestedAppearance: NSAppearance.Name?
        switch ProcessInfo.processInfo.environment["PANELET_PANEL_APPEARANCE"] {
        case "light": requestedAppearance = .aqua
        case "dark": requestedAppearance = .darkAqua
        case nil: requestedAppearance = nil
        default: preconditionFailure("PANELET_PANEL_APPEARANCE must be light or dark")
        }
        if let requestedAppearance {
            application.appearance = NSAppearance(named: requestedAppearance)
        }
        let suite = "Panelet.PanelTests.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let preferences = Preferences(defaults: defaults)
        let panel = ControllerPanel()
        var received = [Action]()
        let display = AXWindows().displays[0]
        let chinese = CommandLine.arguments.last == "(zh-Hans)"
        var settingsOpened = false
        @MainActor func controller() -> ControllerView {
            (panel.contentView as! NSHostingView<ControllerView>).rootView
        }
        // NSHostingView updates the panel's size on a subsequent layout pass.
        @MainActor func waitForHeight(_ matches: (CGFloat) -> Bool, line: UInt = #line) {
            let view = panel.contentView!
            let deadline = Date().addingTimeInterval(5)
            repeat {
                RunLoop.current.run(until: Date().addingTimeInterval(0.02))
                if matches(view.bounds.height) && abs(view.fittingSize.height - view.bounds.height) < 1 { return }
            } while Date() < deadline
            preconditionFailure("Panel bounds \(view.bounds) did not fit \(view.fittingSize)", line: line)
        }
        @MainActor func snapshot(_ suffix: String = "") throws {
            guard let output = ProcessInfo.processInfo.environment["PANELET_PANEL_SNAPSHOT"], !output.isEmpty,
                  let view = panel.contentView else { return }
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
            view.layoutSubtreeIfNeeded()
            let image = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
            view.cacheDisplay(in: view.bounds, to: image)
            let path = suffix.isEmpty ? output : URL(fileURLWithPath: output).deletingPathExtension().path + suffix + ".png"
            try image.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
        }
        @MainActor func show() {
            panel.present(commands: preferences.commands, displayID: display.id, appName: "TextEdit",
                          onOpenSettings: { settingsOpened = true }) {
                received.append($0)
                return $0
            }
            precondition(panel.isVisible)
            precondition(controller().feedback.status == .idle)
            precondition(panel.frame.width == min(682, display.usable.width) && panel.frame.height > 200)
        }
        @MainActor func send(_ code: UInt16, _ flags: NSEvent.ModifierFlags = []) {
            let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags,
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber,
                context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: code)!
            panel.sendEvent(event)
        }
        show()
        if let requestedAppearance {
            let actual = panel.contentView!.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua])
            precondition(actual == requestedAppearance, "Panel appearance override did not take effect")
        }
        try snapshot()
        let defaultFrame = panel.frame
        let title = controller().halvesTitle(\.keyLabel)
        precondition(title.contains("←") && title.contains("↑") && title.contains(chinese ? "顺序不限" : "either order"))
        let spoken = controller().halvesTitle(\.spokenKey)
        precondition(spoken.contains(chinese ? "左方向键" : "Left Arrow"))
        precondition(spoken.contains(chinese ? "上方向键" : "Up Arrow"))
        precondition(preferences.command(boundTo: 36)?.spokenKey == (chinese ? "回车" : "Return"))
        precondition(preferences.command(boundTo: 48)!.panelLabel.contains(presetSize(preferences.readingFrame)))
        send(48, .command)
        precondition(panel.isVisible && received.isEmpty)
        send(53)
        precondition(!panel.isVisible && received.isEmpty)
        show()
        send(48)
        precondition(received == [.preset(CGRect(x: 2.0/7, y: 0.25, width: 3.0/7, height: 0.5))])
        guard panel.isVisible else {
            print("FAIL: Tab closed the controller before the next action")
            exit(1)
        }
        send(123)
        send(124)
        send(6)
        precondition(panel.isVisible && Array(received.suffix(3)) == [.left, .right, .restore])
        send(53)
        precondition(!panel.isVisible && received.count == 4)
        send(48)
        precondition(received.count == 4)
        let firstActions: [UInt16: Action] = [123: .left, 124: .right, 125: .bottom, 126: .top]
        let pairs: [(UInt16, UInt16, Action)] = [
            (123, 126, .topLeft), (126, 123, .topLeft),
            (124, 126, .topRight), (126, 124, .topRight),
            (123, 125, .bottomLeft), (125, 123, .bottomLeft),
            (124, 125, .bottomRight), (125, 124, .bottomRight)
        ]
        for (first, second, corner) in pairs {
            show()
            let count = received.count
            send(first)
            guard panel.isVisible, received.count == count + 1, received.last == firstActions[first] else {
                print("FAIL: first key \(first) must immediately place the window on its half")
                exit(1)
            }
            send(second)
            precondition(controller().feedback.activeID == preferences.commands.first { $0.action == corner }?.id)
            if first == 123 && second == 126 {
                precondition(controller().feedback.status.announcement == (chinese ? "已应用左上角" : "Applied Top left"))
                try snapshot("-selected")
                precondition(panel.frame == defaultFrame)
            }
            guard panel.isVisible, received.count == count + 2, received.last == corner else {
                print("FAIL: expected \(corner), received \(String(describing: received.last))")
                exit(1)
            }
            send(53)
            precondition(controller().feedback.status == .idle)
        }
        show()
        for code: UInt16 in [123, 126, 124, 125, 123, 123, 124] { send(code) }
        precondition(Array(received.suffix(7)) == [.left, .topLeft, .topRight, .bottomRight, .bottomLeft, .left, .right])
        send(48)
        send(126)
        precondition(received.last == .top)
        send(53)
        show()
        send(123)
        precondition(received.last == .left)
        send(53)
        let window = TestWindow()
        let engine = WindowEngine(access: window)
        let target = try engine.capture()
        @MainActor func openLayoutPanel() {
            panel.present(commands: preferences.commands, appName: "TextEdit", target: target, engine: engine)
        }
        openLayoutPanel()
        send(123)
        let leftHalf = CGRect(x: 0, y: 30, width: 700, height: 900)
        precondition(window.frame == leftHalf)
        send(126)
        precondition(window.frame == CGRect(x: 0, y: 30, width: 700, height: 450))
        send(6)
        precondition(window.frame == leftHalf && panel.isVisible)
        precondition(controller().feedback.activeID == "restore")
        var failures = [String]()
        send(125)
        precondition(controller().feedback.activeID == "bottomLeft")
        if window.frame != CGRect(x: 0, y: 480, width: 700, height: 450) {
            failures.append("← ↑ Z ↓ expected bottom-left, got \(window.frame)")
        }
        send(6)
        send(53)
        precondition(window.frame == leftHalf && !panel.isVisible)

        openLayoutPanel()
        window.rejectsQuarter = true
        send(123)
        send(126)
        precondition(window.frame == leftHalf && panel.isVisible)
        precondition(controller().feedback.activeID == nil && controller().feedback.status == .failed("无法贴角"))
        send(126)
        precondition(controller().feedback.activeID == "top")
        if window.frame != CGRect(x: 0, y: 30, width: 1400, height: 450) {
            failures.append("← ↑(rejected) ↑ expected top, got \(window.frame)")
        }
        send(53)
        window.rejectsQuarter = false
        openLayoutPanel()
        send(124)
        let beforeSwitch = (window.frame, window.otherFrame, window.writes)
        window.focusOnOther = true
        send(126)
        precondition(controller().feedback.status == .failed(localized("window.changed")))
        if (window.frame, window.otherFrame, window.writes) != beforeSwitch {
            failures.append("Focus switched between keys but the second key wrote a window")
        }
        send(53)
        guard failures.isEmpty else {
            failures.forEach { print("FAIL: \($0)") }
            exit(1)
        }

        let rollback = localized("restore.failed", localized("window.rejected"),
                                 localized("restore.frame", -1024.5, 120.0, 1366.0, 768.0))
        panel.present(commands: preferences.commands, displayID: display.id, appName: "TextEdit",
                      onOpenSettings: { settingsOpened = true }) { action in
            if action == .fill { throw Notice(rollback) }
            return action == .restore ? nil : action
        }
        send(123)
        send(36)
        precondition(controller().feedback.status == .failed(rollback))
        precondition(controller().feedback.status.announcement == (chinese ? "错误。" : "Error. ") + rollback)
        waitForHeight { $0 > defaultFrame.height }
        try snapshot("-error")
        send(126)
        precondition(controller().feedback.activeID == "top")
        waitForHeight { $0 == defaultFrame.height }
        send(6) // A successful undo may restore a window outside any directional layout.
        precondition(controller().feedback.activeID == "restore")
        send(123)
        precondition(controller().feedback.activeID == "left")
        controller().openSettings?()
        precondition(settingsOpened && !panel.isVisible && controller().feedback.status == .idle)

        try preferences.bind(15, to: "reading")
        try preferences.setReadingSize(width: 0.65, height: 0.75)
        try preferences.add(name: "调整", relative: CGRect(x: 0.1, y: 0.2, width: 0.45, height: 0.65))
        try preferences.add(name: "Copy", relative: preferences.readingFrame)
        let copy = preferences.commands.last!
        try preferences.add(name: "Work", relative: CGRect(x: 0, y: 0, width: 0.5, height: 1))
        show()
        for item in preferences.commands {
            send(8) // reset the direction sequence with Center before checking the standalone binding
            let count = received.count
            send(item.keyCode)
            precondition(panel.isVisible && received.count == count + 1 && received.last == item.action)
            precondition(controller().feedback.activeID == item.id)
        }
        precondition(received.contains(.preset(Preferences.centeredFrame(width: 0.65, height: 0.75))))
        send(15)
        controller().pick(copy)
        precondition(controller().feedback.activeID == copy.id)
        send(15)
        precondition(controller().feedback.activeID == "reading")
        send(123)
        controller().pick(preferences.command(boundTo: 126)!)
        send(123)
        precondition(Array(received.suffix(3)) == [.left, .top, .left])
        panel.dismiss()
        precondition(!panel.isVisible)
        try preferences.bind(11, to: "left")
        show()
        send(11)
        send(126)
        precondition(received.last == .topLeft)
        panel.dismiss()

        try preferences.bind(1, to: "left") // S
        try preferences.bind(13, to: "top") // W
        try preferences.bind(123, to: copy.id)
        try preferences.bind(126, to: "fill")
        window.focusOnOther = false
        openLayoutPanel()
        let remapped = controller().halvesTitle(\.keyLabel)
        precondition(remapped == title.replacingOccurrences(of: "←", with: "S").replacingOccurrences(of: "↑", with: "W"))
        precondition(controller().halvesTitle(\.spokenKey) == remapped)
        precondition(preferences.command(boundTo: 1)?.panelLabel == (chinese ? "左半屏，按键 S" : "Left half, key S"))
        send(1)
        send(13)
        precondition(controller().feedback.activeID == "topLeft")
        send(6)
        precondition(controller().feedback.activeID == "restore" && window.frame == leftHalf)
        send(125)
        precondition(controller().feedback.activeID == "bottomLeft")
        send(123)
        precondition(controller().feedback.activeID == copy.id)
        try snapshot("-remapped")
        send(126)
        precondition(controller().feedback.activeID == "fill")
        send(13)
        send(1)
        precondition(controller().feedback.activeID == "topLeft")
        controller().exit()
        precondition(!panel.isVisible && controller().feedback.status == .idle)

        var attempts = 0
        panel.present(commands: preferences.commands, displayID: display.id, appName: "受限窗口") { action in
            attempts += 1
            if action == .restore { throw Notice("没有可还原的调整。") }
            return action
        }
        send(6)
        precondition(panel.isVisible && attempts == 1)
        send(124)
        precondition(panel.isVisible && attempts == 2)
        panel.resignKey()
        precondition(!panel.isVisible)
        send(124)
        precondition(attempts == 2)
        print("PASS: immediate first keys, eight corner sequences, restore continuation, failed corner retry, pinned focus, Esc, remapping and \(preferences.commands.count) command routes via synthetic events")
    }
}
