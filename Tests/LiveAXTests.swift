import AppKit
import ApplicationServices

// Never ask SystemAX for the frontmost application. Pin one child window for the whole run.
@MainActor private final class FixtureAX: AXClient {
    private let system = SystemAX()
    private let child: Process
    private let title: String
    private let window: AXUIElement
    private var identityFailed = false
    private(set) var probeStatus: AXError?
    var trusted: Bool { system.trusted }

    init(child: Process, title: String) throws {
        self.child = child
        self.title = title
        guard child.isRunning, child.processIdentifier > 0 else { throw Notice("Fixture exited") }
        let app = AXUIElementCreateApplication(child.processIdentifier)
        guard AXUIElementSetMessagingTimeout(app, 0.25) == .success,
              let list = try system.read(kAXWindowsAttribute, from: app) as? [AXUIElement],
              list.count == 1, AXUIElementSetMessagingTimeout(list[0], 0.25) == .success else {
            throw Notice("Expected exactly one fixture window")
        }
        window = list[0]
        try verify(window)
    }

    private func verify(_ element: AXUIElement) throws {
        // A failed check must also stop any subsequent WindowEngine rollback.
        guard !identityFailed else { throw Notice("Fixture no longer trusted") }
        identityFailed = true
        var pid: pid_t = 0
        guard trusted, child.isRunning, CFEqual(element, window),
              AXUIElementGetPid(element, &pid) == .success, pid == child.processIdentifier,
              try system.read(kAXTitleAttribute, from: element) as? String == title else {
            throw Notice("Fixture identity mismatch")
        }
        identityFailed = false
    }

    func focusedWindow() throws -> AXUIElement { window }

    func read(_ key: String, from element: AXUIElement) throws -> CFTypeRef {
        try system.read(key, from: window)
    }

    func writable(_ key: String, on element: AXUIElement) throws -> Bool {
        try system.writable(key, on: window)
    }

    func write(_ value: AXValue, for key: String, on element: AXUIElement) throws {
        guard key == kAXPositionAttribute || key == kAXSizeAttribute else { throw Notice("Unexpected write") }
        try verify(element)
        try system.write(value, for: key, on: window)
    }

    func makeCloseProbe(for element: AXUIElement) -> @Sendable () -> AXError {
        probeStatus = nil
        let probe = system.makeCloseProbe(for: window)
        return {
            let result = probe()
            DispatchQueue.main.async { self.probeStatus = result }
            return result
        }
    }
}

@main @MainActor struct LiveAXTests {
    static func main() {
        if CommandLine.arguments.count == 2 {
            fixture(title: CommandLine.arguments[1])
            return
        }
        guard AXIsProcessTrusted() else {
            print("SKIP LiveAX – Accessibility trust unavailable, no fixture launched")
            exit(77)
        }
        signal(SIGPIPE, SIG_IGN)
        do {
            try test()
            print("PASS LiveAX – fixture layout, undo, live identity and termination cleanup")
        } catch {
            print("FAIL LiveAX – \(error.localizedDescription)")
            exit(1)
        }
    }

    // A byte requests one native CGRect from the same executable. EOF disposes the
    // window even if the parent dies. The alarm also bounds a stalled AppKit loop.
    private static func fixture(title: String) {
        alarm(15)
        let app = NSApplication.shared
        guard app.setActivationPolicy(.accessory), let screen = NSScreen.screens.first else { exit(1) }
        let area = screen.visibleFrame
        let window = NSWindow(contentRect: area.insetBy(dx: area.width / 3, dy: area.height / 3).integral,
                              styleMask: [.titled, .closable, .miniaturizable, .resizable],
                              backing: .buffered, defer: false)
        window.isRestorable = false
        window.ignoresMouseEvents = true
        window.title = title
        let input = DispatchSource.makeReadSource(fileDescriptor: STDIN_FILENO, queue: .main)
        input.setEventHandler {
            var byte: UInt8 = 0
            guard read(STDIN_FILENO, &byte, 1) == 1 else { exit(0) }
            guard window.isVisible, !window.isKeyWindow, !app.isActive else { exit(1) }
            var frame = window.frame
            frame.origin.y = screen.frame.maxY - frame.maxY
            let size = MemoryLayout<CGRect>.size
            guard write(STDOUT_FILENO, &frame, size) == size else { exit(1) }
        }
        DispatchQueue.main.async {
            window.orderBack(nil)
            input.resume()
        }
        withExtendedLifetime(input) { app.run() }
    }

    private static func wait(_ reason: String, timeout: Double = 3, until done: () -> Bool) throws {
        let deadline = CACurrentMediaTime() + timeout
        while !done() {
            guard CACurrentMediaTime() < deadline else { throw Notice("Timed out: \(reason)") }
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }
    }

    private static func test() throws {
        let child = Process()
        let title = "Panelet AX \(UUID())"
        let requests = Pipe(), frames = Pipe()
        child.executableURL = Bundle.main.executableURL
        child.arguments = [title]
        child.standardInput = requests
        child.standardOutput = frames
        try child.run()
        let writer = requests.fileHandleForWriting
        defer {
            if child.isRunning {
                writer.closeFile()
                try? wait("fixture watchdog", timeout: 16) { !child.isRunning }
            }
        }

        func fixtureFrame() throws -> CGRect {
            var byte: UInt8 = 1
            var frame = CGRect.zero
            var reply = pollfd(fd: frames.fileHandleForReading.fileDescriptor, events: Int16(POLLIN), revents: 0)
            let size = MemoryLayout<CGRect>.size
            guard write(writer.fileDescriptor, &byte, 1) == 1, poll(&reply, 1, 3000) == 1,
                  read(reply.fd, &frame, size) == size else { throw Notice("Missing AppKit frame") }
            return frame
        }

        let original = try fixtureFrame()
        let client = try FixtureAX(child: child, title: title)
        let windows = AXWindows(client: client)
        let engine = WindowEngine(access: windows)
        var closed: [UUID] = []
        windows.onClosed = { closed.append($0); engine.forget($0) }

        func probe(_ expected: AXError) throws {
            windows.pruneClosed()
            try wait("close probe") { !windows.isProbing }
            guard client.probeStatus == expected else { throw Notice("Unexpected close probe result") }
        }

        let target = try engine.capture()
        try probe(.success)
        guard closed.isEmpty, try windows.focusedID() == target.id, target.frame.matchesWindowFrame(original) else {
            throw Notice("Live identity or initial frame mismatch")
        }
        var left = target.display.usable
        left.size.width = (left.width / 2).rounded()
        for (action, expected) in [(Action.left, left), (.restore, original)] {
            let start = CACurrentMediaTime()
            try engine.apply(action, to: target)
            let ms = (CACurrentMediaTime() - start) * 1000
            let actual = try windows.frame(of: target.id)
            let appKit = try fixtureFrame()
            guard actual.matchesWindowFrame(expected), appKit.matchesWindowFrame(expected) else {
                throw Notice("\(action) expected \(expected), AX \(actual), AppKit \(appKit)")
            }
            print("\(action) apply \(String(format: "%.2f", ms)) ms, AX and AppKit \(actual)")
        }

        writer.closeFile()
        try wait("fixture exit") { !child.isRunning }
        guard child.terminationStatus == 0 else { throw Notice("Abnormal fixture exit") }
        try probe(.invalidUIElement)
        windows.pruneClosed()
        guard !windows.isProbing, closed == [target.id] else { throw Notice("Expected exactly one removal") }
    }
}
