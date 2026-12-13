import AppKit
import ApplicationServices

// Application handles are only identity tokens. No AX messages leave this fake.
@MainActor private final class FakeAX: AXClient {
    let first = AXUIElementCreateApplication(12001)
    let second = AXUIElementCreateApplication(12002)
    lazy var focused: AXUIElement = first
    var trusted = true
    var rect = CGRect(x: 30, y: 40, width: 900, height: 650)
    var attributes: [String: CFTypeRef] = [
        kAXRoleAttribute: kAXWindowRole as CFString,
        kAXSubroleAttribute: kAXStandardWindowSubrole as CFString,
        kAXMinimizedAttribute: kCFBooleanFalse,
        "AXFullScreen": kCFBooleanFalse
    ]
    var readOnly: Set<String> = []
    var writes: [String] = []
    var afterWrite: (() -> Void)?
    var closed: AXUIElement?
    var malformed = false

    func focusedWindow() throws -> AXUIElement { focused }

    func read(_ key: String, from element: AXUIElement) throws -> CFTypeRef {
        if key == kAXPositionAttribute {
            if malformed { return "bad" as CFString }
            var point = rect.origin
            return AXValueCreate(.cgPoint, &point)!
        }
        if key == kAXSizeAttribute {
            var size = rect.size
            return AXValueCreate(.cgSize, &size)!
        }
        return attributes[key]!
    }

    func writable(_ key: String, on element: AXUIElement) throws -> Bool {
        !readOnly.contains(key)
    }

    func write(_ value: AXValue, for key: String, on element: AXUIElement) throws {
        precondition(CFEqual(element, first))
        writes.append(key)
        switch key {
        case kAXPositionAttribute: precondition(AXValueGetValue(value, .cgPoint, &rect.origin))
        case kAXSizeAttribute: precondition(AXValueGetValue(value, .cgSize, &rect.size))
        default: preconditionFailure("Unexpected write")
        }
        afterWrite?()
    }

    func isClosed(_ element: AXUIElement) -> Bool {
        closed.map { CFEqual($0, element) } ?? false
    }
}

@main @MainActor struct AccessibilityTests {
    static func expectError(_ text: String, _ run: () throws -> Void) {
        do {
            try run()
            preconditionFailure("Expected \(text)")
        } catch {
            precondition(error.localizedDescription.contains(text), error.localizedDescription)
        }
    }

    static func main() throws {
        let cases: [(CGRect, CGRect)] = [
            (CGRect(x: 0, y: 54, width: 1400, height: 820), CGRect(x: 0, y: 26, width: 1400, height: 820)),
            (CGRect(x: -2100, y: 900, width: 2100, height: 1200), CGRect(x: -2100, y: -1200, width: 2100, height: 1200)),
            (CGRect(x: 1400, y: -800, width: 1000, height: 700), CGRect(x: 1400, y: 1000, width: 1000, height: 700))
        ]
        for (input, output) in cases {
            precondition(AXWindows.axRect(input, primaryHeight: 900) == output)
        }
        let fake = FakeAX()
        let windows = AXWindows(client: fake)
        fake.trusted = false
        expectError("辅助功能") { _ = try windows.focusedID() }
        fake.trusted = true
        let first = try windows.focusedID()
        fake.focused = AXUIElementCreateApplication(12001)
        let repeated = try windows.focusedID()
        precondition(first == repeated)
        let original = try windows.frame(of: first)
        precondition(original == fake.rect)
        fake.focused = fake.second
        let second = try windows.focusedID()
        precondition(first != second)

        let target = CGRect(x: 400, y: 225, width: 600, height: 450)
        expectError("切换") { try windows.setFrame(target, of: first) }
        fake.focused = fake.first
        for (key, value, reason): (String, CFTypeRef, String) in [
            (kAXSubroleAttribute, kAXDialogSubrole as CFString, "普通窗口"),
            (kAXMinimizedAttribute, kCFBooleanTrue, "最小化"),
            ("AXFullScreen", kCFBooleanTrue, "全屏")
        ] {
            let prior = fake.attributes[key]
            fake.attributes[key] = value
            expectError(reason) { try windows.setFrame(target, of: first) }
            fake.attributes[key] = prior
        }
        fake.malformed = true
        expectError("位置") { _ = try windows.frame(of: first) }
        fake.malformed = false
        fake.readOnly = [kAXPositionAttribute]
        expectError("移动") { try windows.setFrame(target, of: first) }
        fake.readOnly = [kAXSizeAttribute]
        expectError("大小") { try windows.setFrame(target, of: first) }
        precondition(fake.writes.isEmpty)

        let moved = original.offsetBy(dx: -400, dy: 50)
        try windows.setFrame(moved, of: first)
        precondition(fake.rect == moved && fake.writes == [kAXPositionAttribute])
        fake.readOnly = []
        fake.writes = []
        try windows.setFrame(moved, of: first)
        precondition(fake.writes.isEmpty)
        fake.afterWrite = { fake.focused = fake.second }
        expectError("切换") { try windows.setFrame(target, of: first) }
        precondition(fake.writes == [kAXSizeAttribute])
        fake.afterWrite = nil
        fake.focused = fake.first
        try windows.setFrame(original, of: first)
        precondition(fake.rect == original)
        try windows.setFrame(target, of: first)
        precondition(fake.rect == target)
        fake.writes = []
        try windows.setFrame(original, of: first)
        precondition(fake.writes == [kAXPositionAttribute, kAXSizeAttribute])
        precondition(fake.rect == original)
        fake.trusted = false
        expectError("辅助功能") { try windows.setFrame(target, of: first) }
        precondition(fake.rect == original)
        fake.trusted = true
        expectError("无效") { try windows.setFrame(.zero, of: first) }

        var removed: [UUID] = []
        windows.onClosed = { removed.append($0) }
        windows.pruneClosed()
        precondition(removed.isEmpty)
        fake.closed = fake.second
        windows.pruneClosed()
        windows.pruneClosed()
        precondition(removed == [second])
        expectError("关闭") { _ = try windows.frame(of: second) }
        let retained = try windows.focusedID()
        precondition(first == retained)
        print("PASS Accessibility – 3 display conversions, 2 simulated windows, identity, permissions, validation, focus changes, writes, rollback and pruning")
    }
}
