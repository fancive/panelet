import AppKit

@main
struct PreferencesTests {
    static func rejected(_ expected: String, _ operation: () throws -> Void) {
        do {
            try operation()
            preconditionFailure("Expected error matching \(expected)")
        } catch {
            precondition(error.localizedDescription.contains(expected), error.localizedDescription)
        }
    }

    @MainActor static func main() throws {
        let arguments = CommandLine.arguments
        if arguments.count == 5, arguments[1] == "--check-reset" {
            let loaded = Preferences(defaults: UserDefaults(suiteName: arguments[2])!)
            precondition(!loaded.hasCustomShortcuts)
            precondition(loaded.command(boundTo: 23)?.id == arguments[3])
            precondition(loaded.command(boundTo: 21)?.id == arguments[4])
            return
        }
        if arguments.count == 3, arguments[1] == "--check-persistence" {
            let loaded = Preferences(defaults: UserDefaults(suiteName: arguments[2])!)
            precondition(loaded.shortcut == Shortcut(keyCode: 11, modifiers: [.option, .command]))
            precondition(loaded.commands.first { $0.keyCode == 15 }?.title == "精读")
            precondition(abs(loaded.readingFrame.width - 0.62) < 1e-9 && abs(loaded.readingFrame.height - 0.84) < 1e-9)
            precondition(abs(loaded.readingFrame.minX - 0.19) < 1e-9 && abs(loaded.readingFrame.minY - 0.08) < 1e-9)
            let custom = loaded.commands.first { $0.keyCode == 48 }
            precondition(custom?.title == "校对")
            precondition(custom?.action == .preset(CGRect(x: 0.125, y: 0.333, width: 0.477, height: 0.56)))
            return
        }

        let suite = "Panelet.preferences.tests.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let preferences = Preferences(defaults: defaults)
        let initial = preferences.commands
        let original = Shortcut(keyCode: 46, modifiers: [.control, .shift])
        precondition(preferences.shortcut == original && original.label == "⌃⇧M")
        let reading = initial.first { $0.keyLabel == "Tab" }!
        precondition(reading.title == "阅读")
        precondition(reading.action == .preset(CGRect(x: 2.0/7, y: 0.25, width: 3.0/7, height: 0.5)))
        let expected: [(UInt16, Action)] = [
            (123, .left), (124, .right), (126, .top), (125, .bottom),
            (12, .topLeft), (14, .topRight), (0, .bottomLeft), (2, .bottomRight),
            (18, .firstThird), (19, .middleThird), (20, .lastThird),
            (8, .center), (6, .restore), (36, .fill), (48, reading.action),
        ]
        precondition(initial.count == expected.count)
        for (code, action) in expected {
            precondition(initial.first { $0.keyCode == code }?.action == action)
        }
        precondition(Set(initial.map(\.id)).count == initial.count)
        rejected("内置") { try preferences.delete(reading.id) }
        rejected("Esc") { try preferences.bind(53, to: reading.id) }
        rejected("居中") { try preferences.bind(8, to: reading.id) }
        precondition(initial == Preferences(defaults: defaults).commands)

        let replacement = Shortcut(keyCode: 11, modifiers: [.option, .command])
        var registrations = [Shortcut]()
        preferences.register = { shortcut in
            registrations.append(shortcut)
            throw Notice("已被占用")
        }
        rejected("修饰键") { try preferences.setShortcut(Shortcut(keyCode: 11, modifiers: [])) }
        rejected("保留") { try preferences.setShortcut(Shortcut(keyCode: 12, modifiers: [.command])) }
        rejected("保留") { try preferences.setShortcut(Shortcut(keyCode: 13, modifiers: [.command])) }
        rejected("保留") { try preferences.setShortcut(Shortcut(keyCode: 46, modifiers: [.command])) }
        rejected("保留") { try preferences.setShortcut(Shortcut(keyCode: 4, modifiers: [.command])) }
        rejected("已被占用") { try preferences.setShortcut(replacement) }
        precondition(registrations == [replacement])
        precondition(preferences.shortcut == original && Preferences(defaults: defaults).shortcut == original)
        preferences.register = { shortcut in
            precondition(Preferences(defaults: defaults).shortcut == original)
            registrations.append(shortcut)
        }
        try preferences.setShortcut(replacement)
        precondition(registrations == [replacement, replacement])
        precondition(Preferences(defaults: defaults).shortcut == replacement)
        preferences.register = { registrations.append($0) }
        try preferences.setShortcut(replacement)
        precondition(registrations == [replacement, replacement, replacement])

        let frame = CGRect(x: 0.125, y: 0.333, width: 0.477, height: 0.56)
        rejected("名称") { try preferences.add(name: "  ", relative: frame) }
        rejected("名称") { try preferences.add(name: " 阅读 ", relative: frame) }
        rejected("尺寸") { try preferences.add(name: "草稿", relative: .zero) }
        try preferences.add(name: "  草稿  ", relative: frame)
        let draft = preferences.commands.first { $0.title == "草稿" }!
        try preferences.add(name: "写作", relative: frame)
        rejected("名称") { try preferences.rename(draft.id, to: "写作") }
        try preferences.rename(draft.id, to: "校对")
        try preferences.rename(reading.id, to: "精读")
        try preferences.bind(15, to: reading.id)
        try preferences.bind(48, to: draft.id)
        rejected("20%") { try preferences.setReadingSize(width: 0.19, height: 0.5) }
        rejected("20%") { try preferences.setReadingSize(width: 0.5, height: 1.01) }
        rejected("20%") { try preferences.setReadingSize(width: .nan, height: 0.5) }
        try preferences.setReadingSize(width: 0.2, height: 1.0)
        precondition(abs(preferences.readingFrame.minX - 0.4) < 1e-9 && abs(preferences.readingFrame.minY) < 1e-9)
        try preferences.setReadingSize(width: 0.62, height: 0.84)
        precondition(!preferences.isReadingDefault)

        // Verify a fresh process can read the isolated suite without sharing a defaults cache.
        func checkInNewProcess(_ mode: String, ids: [String] = []) throws {
            precondition(defaults.synchronize())
            let reader = Process()
            reader.executableURL = URL(fileURLWithPath: arguments[0])
            reader.arguments = [mode, suite] + ids
            try reader.run()
            reader.waitUntilExit()
            precondition(reader.terminationStatus == 0)
        }
        try checkInNewProcess("--check-persistence")

        let restarted = Preferences(defaults: defaults)
        precondition(restarted.shortcut == replacement && restarted.commands == preferences.commands)
        precondition(restarted.commands.first { $0.id == reading.id }?.keyLabel == "R")
        let saved = restarted.commands.first { $0.keyCode == 48 }!
        precondition(saved.id == draft.id && saved.title == "校对" && saved.action == .preset(frame))
        try restarted.delete(saved.id)
        rejected("不存在") { try restarted.bind(48, to: saved.id) }
        let afterDelete = Preferences(defaults: defaults)
        precondition(afterDelete.commands.count == initial.count + 1)
        precondition(!afterDelete.commands.contains { $0.keyCode == 48 || $0.id == saved.id })
        try afterDelete.bind(48, to: reading.id)
        precondition(Preferences(defaults: defaults).commands.first { $0.keyCode == 48 }?.title == "精读")
        try afterDelete.resetReadingSize()
        precondition(afterDelete.isReadingDefault && afterDelete.readingFrame == Preferences.defaultReadingFrame)

        // Verify key swap on conflict and F-key support.
        try afterDelete.bind(124, to: "left", swapOnConflict: true)
        precondition(afterDelete.commands.first { $0.id == "left" }?.keyCode == 124)
        precondition(afterDelete.commands.first { $0.id == "right" }?.keyCode == 123)
        try afterDelete.bind(122, to: "reading")
        precondition(afterDelete.commands.first { $0.id == "reading" }?.keyLabel == "F1")
        let customPreset = afterDelete.commands.first { $0.title == "写作" }!
        try afterDelete.bind(48, to: customPreset.id) // custom preset takes Reading's default Tab key
        try afterDelete.add(name: "后续", relative: frame)
        let later = afterDelete.commands.last!
        precondition(later.keyCode == 21) // 4 is the first candidate for a displaced preset.
        try afterDelete.setReadingSize(width: 0.62, height: 0.84)
        precondition(afterDelete.hasCustomShortcuts)
        let beforeReset = afterDelete.commands
        let storageKey = "Panelet.configuration.v1"
        let savedData = defaults.data(forKey: storageKey)!
        afterDelete.register = { shortcut in
            precondition(shortcut == Preferences.defaultShortcut)
            throw Notice("已被占用")
        }
        rejected("已被占用") { try afterDelete.resetShortcuts() }
        precondition(afterDelete.shortcut == replacement && afterDelete.commands == beforeReset)
        precondition(defaults.data(forKey: storageKey) == savedData)

        var resetRegistered: Shortcut?
        afterDelete.register = { resetRegistered = $0 }
        try afterDelete.resetShortcuts()
        precondition(resetRegistered == Preferences.defaultShortcut)
        precondition(afterDelete.shortcut == Preferences.defaultShortcut && !afterDelete.hasCustomShortcuts)
        precondition(afterDelete.commands.first { $0.id == "reading" }?.keyCode == 48)
        precondition(afterDelete.commands.first { $0.id == "left" }?.keyCode == 123)
        precondition(afterDelete.commands.first { $0.id == "right" }?.keyCode == 124)
        precondition(afterDelete.command(boundTo: later.keyCode) == later)
        precondition(afterDelete.command(boundTo: 23) == customPreset)
        precondition(afterDelete.command(boundTo: 48)?.title == "精读")
        precondition(afterDelete.readingFrame == Preferences.centeredFrame(width: 0.62, height: 0.84))
        let resetCommands = afterDelete.commands
        try checkInNewProcess("--check-reset", ids: [customPreset.id, later.id])
        let reloaded = Preferences(defaults: defaults)
        precondition(reloaded.shortcut == original && reloaded.commands == resetCommands)
        try afterDelete.setShortcut(Shortcut(keyCode: 122, modifiers: [.option])) // ⌥F1 valid
        precondition(afterDelete.shortcut.label == "⌥F1")
        try afterDelete.resetShortcuts()
        precondition(!afterDelete.hasCustomShortcuts && afterDelete.commands == resetCommands)

        let fill = initial.first { $0.action == .fill }!
        try afterDelete.bind(3, to: fill.id)
        let remapped = Preferences(defaults: defaults)
        precondition(remapped.commands.first { $0.action == .fill }?.keyLabel == "F")
        try remapped.bind(fill.keyCode, to: fill.id)
        let capacity = Keycaps.codes.count
        for index in remapped.commands.count..<capacity {
            try remapped.add(name: "预设 \(index)", relative: frame)
        }
        let full = remapped.commands
        precondition(Set(full.map(\.keyLabel)).count == capacity && !full.contains { $0.keyLabel == "?" })
        rejected("空闲按键") { try remapped.add(name: "超出上限", relative: frame) }
        precondition(Preferences(defaults: defaults).commands == full)
        let removed = full.last!
        // Only 5 and Space can be reassigned when the defaults return at capacity.
        precondition(removed.keyCode == 49)
        try remapped.bind(123, to: customPreset.id, swapOnConflict: true)
        try remapped.bind(48, to: removed.id, swapOnConflict: true)
        remapped.register = { _ in }
        try remapped.resetShortcuts()
        precondition(remapped.commands == full && Preferences(defaults: defaults).commands == full)
        try remapped.delete(removed.id)
        try remapped.add(name: "回收按键", relative: frame)
        precondition(remapped.commands.last?.keyCode == removed.keyCode)
        print("PASS Preferences: 15 defaults, hotkey rollback/retry, reset ordering and rollback, cross-process persistence, deletion, \(capacity) keys exhausted/reset/reused")
    }
}
