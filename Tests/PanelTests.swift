import AppKit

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
        let suite = "Panelet.PanelTests.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let preferences = Preferences(defaults: defaults)
        let panel = ControllerPanel()
        var received = [Action]()
        let display = AXWindows().displays[0]
        @MainActor func show() {
            panel.present(commands: preferences.commands, displayID: display.id, appName: "TextEdit") {
                received.append($0)
                return $0
            }
            precondition(panel.isVisible)
            precondition(panel.frame.width == min(682, display.usable.width) && panel.frame.height > 200)
        }
        @MainActor func send(_ code: UInt16, _ flags: NSEvent.ModifierFlags = []) {
            let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags,
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber,
                context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: code)!
            panel.sendEvent(event)
        }
        show()
        if let output = ProcessInfo.processInfo.environment["PANELET_PANEL_SNAPSHOT"], !output.isEmpty,
           let view = panel.contentView {
            RunLoop.current.run(until: Date().addingTimeInterval(0.25))
            let image = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
            view.cacheDisplay(in: view.bounds, to: image)
            try image.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: output))
        }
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
            guard panel.isVisible, received.count == count + 2, received.last == corner else {
                print("FAIL: expected \(corner), received \(String(describing: received.last))")
                exit(1)
            }
            send(53)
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
            panel.present(commands: preferences.commands, appName: "布局测试", target: target, engine: engine)
        }
        openLayoutPanel()
        send(123)
        let leftHalf = CGRect(x: 0, y: 30, width: 700, height: 900)
        precondition(window.frame == leftHalf)
        send(126)
        precondition(window.frame == CGRect(x: 0, y: 30, width: 700, height: 450))
        send(6)
        precondition(window.frame == leftHalf && panel.isVisible)
        var failures = [String]()
        send(125)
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
        send(126)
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
        if (window.frame, window.otherFrame, window.writes) != beforeSwitch {
            failures.append("Focus switched between keys but the second key wrote a window")
        }
        send(53)
        guard failures.isEmpty else {
            failures.forEach { print("FAIL: \($0)") }
            exit(1)
        }

        try preferences.bind(15, to: "reading")
        try preferences.setReadingSize(width: 0.65, height: 0.75)
        try preferences.add(name: "调整", relative: CGRect(x: 0.1, y: 0.2, width: 0.45, height: 0.65))
        show()
        for item in preferences.commands {
            send(8) // reset the direction sequence with Center before checking the standalone binding
            let count = received.count
            send(item.keyCode)
            precondition(panel.isVisible && received.count == count + 1 && received.last == item.action)
        }
        precondition(received.contains(.preset(Preferences.centeredFrame(width: 0.65, height: 0.75))))
        panel.dismiss()
        precondition(!panel.isVisible)
        try preferences.bind(11, to: "left")
        show()
        send(11)
        send(126)
        precondition(received.last == .topLeft)
        panel.dismiss()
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
