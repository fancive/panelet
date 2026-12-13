import CoreGraphics
import Foundation

@MainActor
private final class FakeAccess: WindowAccess {
    var displays: [Display] = []
    var focused = UUID()
    var windows: [UUID: CGRect] = [:]
    var writes: [UUID] = []
    var denied = false
    var unreadable = false
    var effects: [(CGRect) throws -> Void] = []

    func focusedID() throws -> UUID {
        if denied { throw Notice("请允许辅助功能权限") }
        return focused
    }

    func frame(of id: UUID) throws -> CGRect {
        if unreadable { throw Notice("无法读取窗口") }
        guard let rect = windows[id] else { throw Notice("窗口已关闭") }
        return rect
    }

    func setFrame(_ frame: CGRect, of id: UUID) throws {
        writes.append(id)
        if effects.isEmpty {
            windows[id] = frame
        } else {
            try effects.removeFirst()(frame)
        }
    }
}

@MainActor
@main
struct CoreTests {
    private static var checks = 0

    private static func check(_ value: Bool, line: UInt = #line) {
        precondition(value, "Core check failed on line \(line)")
        checks += 1
    }

    private static func fails(_ contains: String = "", line: UInt = #line, _ body: () throws -> Void) {
        do {
            try body()
            preconditionFailure("Expected failure on line \(line)")
        } catch {
            check(contains.isEmpty || error.localizedDescription.contains(contains), line: line)
        }
    }

    private static func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect {
        CGRect(x: x, y: y, width: w, height: h)
    }

    private static let laptop = Display(id: 1, frame: rect(0, 0, 1400, 940),
                                        usable: rect(0, 30, 1400, 900), primary: true)
    private static let external = Display(id: 2, frame: rect(-2120, -100, 2120, 1260),
                                          usable: rect(-2100, -70, 2100, 1200), primary: false)
    private static let reading = Action.preset(rect(2 / 7, 1 / 4, 3 / 7, 1 / 2))

    static func main() throws {
        try readingAndRestore()
        try restoredDirection()
        try partitions()
        try selection()
        try saveAndValidate()
        try displayChanges()
        try verifyAndRollback()
        print("Core PASS (\(checks) checks)")
    }

    private static func readingAndRestore() throws {
        let access = FakeAccess()
        access.displays = [laptop, external]
        let engine = WindowEngine(access: access)
        let browser = access.focused
        let editor = UUID()
        let initial = [browser: rect(75, 90, 940, 700), editor: rect(-2000, 80, 1500, 760)]
        access.windows = initial
        try engine.apply(reading, to: engine.capture())
        let browserReading = rect(400, 255, 600, 450)
        check(access.windows[browser] == browserReading)
        check(access.windows[editor] == initial[editor])
        access.focused = editor
        try engine.apply(reading, to: engine.capture())
        check(access.windows[editor] == rect(-1500, 230, 900, 600))
        check(access.windows[browser] == browserReading)
        for id in [editor, browser] {
            access.focused = id
            try engine.apply(reading, to: engine.capture()) // no-op preserves the prior record
            check(try engine.apply(.restore, to: engine.capture()) == nil)
            check(access.windows[id] == initial[id])
            fails { try engine.apply(.restore, to: engine.capture()) }
        }
        check(access.writes == [browser, editor, editor, browser])
        try engine.apply(.left, to: engine.capture())
        try engine.apply(.right, to: engine.capture())
        try engine.apply(.restore, to: engine.capture())
        check(access.windows[browser] == rect(0, 30, 700, 900))
        fails { try engine.apply(.restore, to: engine.capture()) }
        try engine.apply(.fill, to: engine.capture())
        engine.forget(browser)
        fails { try engine.apply(.restore, to: engine.capture()) }
    }

    private static func restoredDirection() throws {
        let access = FakeAccess()
        access.displays = [laptop]
        let id = access.focused
        access.windows[id] = rect(75, 90, 940, 700)
        let engine = WindowEngine(access: access)
        let target = try engine.capture()
        check(try engine.apply(.left, to: target) == .left)
        check(try engine.apply(.topLeft, to: target) == .topLeft)
        check(try engine.apply(.topLeft, to: target) == .topLeft)
        check(try engine.apply(.restore, to: target) == .left)
        check(access.windows[id] == rect(0, 30, 700, 900) && access.writes.count == 3)
        fails { try engine.apply(.restore, to: target) }

        // A no-op restore reports the current corner and preserves the undo record.
        let corner = rect(701, 480, 700, 450)
        access.windows[id] = corner
        try engine.apply(.fill, to: target)
        access.windows[id] = corner
        check(try engine.apply(.restore, to: target) == .bottomRight)
        check(access.writes.count == 4)

        // The readback can be within one point of the record but two points from the corner.
        access.windows[id] = laptop.usable
        access.effects = [{ frame in access.windows[id] = frame.offsetBy(dx: 1, dy: 0) }]
        check(try engine.apply(.restore, to: target) == nil)
        check(access.windows[id] == rect(702, 480, 700, 450))
    }

    private static func partitions() throws {
        let access = FakeAccess()
        let area = rect(-1001, -200, 1001, 701)
        access.displays = [Display(id: 3, frame: area, usable: area, primary: true)]
        let engine = WindowEngine(access: access)
        let cases: [(Action, CGRect)] = [
            (.left, rect(-1001, -200, 501, 701)), (.right, rect(-500, -200, 500, 701)),
            (.top, rect(-1001, -200, 1001, 351)), (.bottom, rect(-1001, 151, 1001, 350)),
            (.topLeft, rect(-1001, -200, 501, 351)), (.topRight, rect(-500, -200, 500, 351)),
            (.bottomLeft, rect(-1001, 151, 501, 350)), (.bottomRight, rect(-500, 151, 500, 350)),
            (.firstThird, rect(-1001, -200, 334, 701)), (.middleThird, rect(-667, -200, 333, 701)),
            (.lastThird, rect(-334, -200, 334, 701)), (.fill, area), (.center, rect(-701, 0, 401, 301))
        ]
        for (action, expected) in cases {
            access.windows[access.focused] = rect(-900, 50, 401, 301)
            check(try engine.apply(action, to: engine.capture()) == action)
            check(access.windows[access.focused] == expected)
        }
    }

    private static func selection() throws {
        let access = FakeAccess()
        let engine = WindowEngine(access: access)
        let id = access.focused
        access.displays = [laptop, external]
        access.windows[id] = rect(-350, 100, 600, 600)
        check(try engine.capture().display == external)
        let overlap = Display(id: 10, frame: laptop.frame, usable: laptop.usable, primary: false)
        let other = Display(id: 9, frame: laptop.frame, usable: laptop.usable, primary: false)
        access.windows[id] = rect(10, 30, 600, 600)
        access.displays = [overlap, laptop]
        check(try engine.capture().display == laptop)
        for order in [[overlap, other], [other, overlap]] {
            access.displays = order
            check(try engine.capture().display == other)
        }
        let narrow = rect(210, 30, 200, 600)
        access.displays = [Display(id: 11, frame: narrow, usable: narrow, primary: false),
                           Display(id: 12, frame: rect(0, 0, 210, 940), usable: rect(0, 30, 210, 900), primary: true)]
        check(try engine.capture().display.id == 11)
        access.windows[id] = rect(4000, 3000, 50, 50)
        fails { _ = try engine.capture() }
    }

    private static func saveAndValidate() throws {
        let access = FakeAccess()
        let engine = WindowEngine(access: access)
        let id = access.focused
        access.displays = [laptop, external]
        access.windows[id] = rect(140, 120, 560, 270)
        let saved = try engine.capture()
        let preset = try engine.relativeFrame(for: saved)
        check(preset == rect(0.1, 0.1, 0.4, 0.3))
        access.focused = UUID()
        access.windows[access.focused] = rect(-1200, 0, 700, 700)
        fails { try engine.apply(.fill, to: saved) }
        fails { _ = try engine.relativeFrame(for: saved) }
        check(access.writes.isEmpty)
        try engine.apply(.preset(preset), to: engine.capture())
        check(access.windows[access.focused] == rect(-1890, 50, 840, 360))

        access.focused = id
        access.windows[id] = nil
        fails { try engine.apply(.left, to: saved) }
        access.windows[id] = rect(-1000, 40, 750, 500)
        fails { try engine.apply(.left, to: saved) }
        access.displays = [external]
        fails { try engine.apply(.left, to: saved) }
        fails { _ = try engine.relativeFrame(for: saved) }
        access.displays = [laptop, external]
        access.windows[id] = saved.frame
        access.denied = true
        fails("辅助功能") { try engine.apply(.left, to: saved) }
        access.denied = false
        for invalid in [rect(.nan, 0, 1, 1), rect(0, 0, -1, 1), rect(-1, 0, 1, 1), .zero] {
            fails { try engine.apply(.preset(invalid), to: saved) }
        }
        check(access.writes.count == 1)

        let moved = rect(900, 90, 400, 600)
        access.windows[id] = moved
        try engine.apply(.left, to: saved)
        let adjusted = access.windows[id]
        let smaller = rect(0, 30, 1000, 900)
        access.displays = [Display(id: 1, frame: laptop.frame, usable: smaller, primary: true)]
        fails { try engine.apply(.restore, to: engine.capture()) }
        access.displays = [laptop, external]
        access.windows[id] = rect(-1000, 0, 400, 600)
        fails { try engine.apply(.restore, to: engine.capture()) }
        check(access.writes.count == 2)
        access.windows[id] = adjusted
        try engine.apply(.restore, to: engine.capture())
        check(access.windows[id] == moved)
    }

    private static func displayChanges() throws {
        let access = FakeAccess()
        let engine = WindowEngine(access: access)
        let id = access.focused
        access.displays = [laptop, external]
        let straddling = rect(-350, 100, 900, 600)
        access.windows[id] = straddling
        let original = try engine.capture()
        let relative = try engine.relativeFrame(for: original)
        check(relative.origin.x == -0.25)
        check(WindowEngine.iconRegion(for: .preset(relative)) == relative)
        check(WindowEngine.iconRegion(for: .center) == nil)
        check(WindowEngine.iconRegion(for: .restore) == nil)
        try engine.apply(.right, to: original)
        access.displays = [laptop]
        fails { try engine.apply(.restore, to: engine.capture()) }
        check(access.writes.count == 1)
        access.displays = [external, laptop]
        try engine.apply(.restore, to: engine.capture())
        check(access.windows[id] == straddling)
        let smaller = rect(0, 30, 1100, 840)
        access.displays = [Display(id: 1, frame: laptop.frame, usable: smaller, primary: true), external]
        try engine.apply(.fill, to: original)
        check(access.windows[id] == smaller)

        try engine.apply(.left, to: original)
        try engine.apply(.fill, to: original)
        access.displays = [laptop, external]
        check(try engine.apply(.restore, to: original) == nil)
        check(access.windows[id] == rect(0, 30, 550, 840))
    }

    private static func verifyAndRollback() throws {
        let access = FakeAccess()
        access.displays = [laptop]
        let engine = WindowEngine(access: access)
        let id = access.focused
        let initial = rect(55, 80, 920, 720)
        access.windows[id] = initial
        access.effects = [{ frame in access.windows[id] = frame.insetBy(dx: 0.5, dy: 0.5) }]
        try engine.apply(.left, to: engine.capture())
        let adjusted = access.windows[id]
        let limited = rect(700, 30, 840, 800)
        access.effects = [{ _ in }]
        fails { try engine.apply(.right, to: engine.capture()) }
        check(access.writes.count == 2)
        access.effects = [{ _ in access.windows[id] = limited }]
        fails { try engine.apply(.right, to: engine.capture()) }
        check(access.windows[id] == adjusted && access.writes.count == 4)
        access.effects = [{ _ in
            access.windows[id] = limited
            throw Notice("拒绝移动")
        }]
        fails("拒绝移动") { try engine.apply(.right, to: engine.capture()) }
        check(access.windows[id] == adjusted && access.writes.count == 6)
        access.effects = [{ _ in throw Notice("拒绝缩放") }]
        fails("拒绝缩放") { try engine.apply(.restore, to: engine.capture()) }
        check(access.writes.count == 7)
        access.effects = [{ _ in access.windows[id] = limited }, { _ in throw Notice("无法写入") }]
        fails("840") { try engine.apply(.right, to: engine.capture()) }
        check(access.windows[id] == limited && access.writes.count == 9)
        access.effects = [{ _ in access.unreadable = true }, { _ in throw Notice("无法写入") }]
        fails("无法确认") { try engine.apply(.left, to: engine.capture()) }
        check(access.writes.count == 11)
        access.unreadable = false
        try engine.apply(.restore, to: engine.capture())
        check(access.windows[id] == initial)
    }
}
