import AppKit

@MainActor private final class Fixture: WindowAccess {
    let a = UUID(), b = UUID()
    var second = false
    var displays: [Display] = []
    var frames = [UUID: CGRect]()
    func focusedID() throws -> UUID { second ? b : a }
    func frame(of id: UUID) throws -> CGRect { frames[id]! }
    func setFrame(_ frame: CGRect, of id: UUID) throws { frames[id] = frame }
}

@main @MainActor struct WorkflowTests {
    static func main() throws {
        let suite = "Panelet.Acceptance.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let fixture = Fixture()
        let left = CGRect(x: 0, y: 30, width: 1400, height: 900)
        let right = CGRect(x: 1400, y: -100, width: 2100, height: 1200)
        fixture.displays = [.init(id: 11, frame: left, usable: left, primary: true), .init(id: 22, frame: right, usable: right, primary: false)]
        let start = [fixture.a: CGRect(x: 140, y: 210, width: 700, height: 540), fixture.b: CGRect(x: 1600, y: 40, width: 1200, height: 900)]
        fixture.frames = start
        let engine = WindowEngine(access: fixture)
        let prefs = Preferences(defaults: defaults)
        try prefs.add(name: "测试", relative: engine.relativeFrame(for: engine.capture()))
        let id = prefs.commands.last!.id
        try prefs.rename(id, to: "复用")
        try prefs.bind(15, to: id)
        let restored = Preferences(defaults: defaults)
        func command(_ code: UInt16) -> Action { restored.commands.first(where: {$0.keyCode == code})!.action }
        try engine.apply(command(48), to: engine.capture())
        precondition(fixture.frames[fixture.a] == CGRect(x: 400, y: 255, width: 600, height: 450))
        fixture.second = true
        try engine.apply(command(48), to: engine.capture())
        precondition(fixture.frames[fixture.b] == CGRect(x: 2000, y: 200, width: 900, height: 600))
        for second in [false, true] {
            fixture.second = second
            try engine.apply(command(6), to: engine.capture())
        }
        precondition(fixture.frames == start)
        // The panel pins the original target while every adjustment reads a new live frame.
        let pinned = try engine.capture()
        try engine.apply(command(123), to: pinned)
        let previous = fixture.frames[fixture.b]
        try engine.apply(command(124), to: pinned)
        precondition(fixture.frames[fixture.b] != previous)
        try engine.apply(command(6), to: pinned)
        precondition(fixture.frames[fixture.b] == previous && previous != start[fixture.b])
        try engine.apply(command(15), to: pinned)
        precondition(fixture.frames[fixture.b] == CGRect(x: 1610, y: 140, width: 1050, height: 720))
        precondition(fixture.frames[fixture.a] == start[fixture.a])
        try restored.delete(id)
        precondition(!Preferences(defaults: defaults).commands.contains { $0.id == id || $0.keyCode == 15 })

        // Adjust Reading width and height percentages and verify centered placement on both displays.
        try restored.setReadingSize(width: 0.6, height: 0.8)
        let resized = Preferences(defaults: defaults)
        let readingAction = resized.commands.first { $0.id == "reading" }!.action
        fixture.second = false
        try engine.apply(readingAction, to: engine.capture())
        precondition(fixture.frames[fixture.a] == CGRect(x: 280, y: 120, width: 840, height: 720))
        fixture.second = true
        try engine.apply(readingAction, to: engine.capture())
        precondition(fixture.frames[fixture.b] == CGRect(x: 1820, y: 20, width: 1260, height: 960))
        print("PASS: two simulated displays, default Tab, custom Reading 60%x80%, Z restore, save/rename/bind/reload/apply/delete at (1610, 140) 1050x720")
    }
}
