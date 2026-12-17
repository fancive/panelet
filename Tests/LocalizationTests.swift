import AppKit

@main
struct LocalizationTests {
    @MainActor static func main() throws {
        let chinese = CommandLine.arguments.last == "(zh-Hans)"
        let suite = "Panelet.LocalizationTests.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let prefs = Preferences(defaults: defaults)
        let expected = chinese ? "阅读" : "Reading"
        precondition(prefs.commands.first { $0.id == "reading" }?.title == expected)
        precondition(prefs.commands.first { $0.id == "left" }?.title == (chinese ? "左半屏" : "Left half"))
        precondition(Keycaps.labels[49] == (chinese ? "空格" : "Space"))
        let frame = CGRect(x: 0, y: 0, width: 0.5, height: 1)
        try prefs.bind(15, to: "reading")
        try prefs.add(name: "Work 50% · 写作", relative: frame)

        // Before localization the default name was stored as Chinese text.
        // A custom preset could also have the same name as a translated action.
        let key = "Panelet.configuration.v1"
        var data = try JSONSerialization.jsonObject(with: defaults.data(forKey: key)!) as! [String: Any]
        var presets = data["presets"] as! [[String: Any]]
        presets[0]["name"] = "阅读"
        presets[1]["name"] = "Left half"
        data["presets"] = presets
        defaults.set(try JSONSerialization.data(withJSONObject: data), forKey: key)
        let old = Preferences(defaults: defaults)
        precondition(old.commands.first { $0.id == "reading" && $0.keyCode == 15 }?.title == expected)
        precondition(old.commands.last?.title == "Left half")
        try old.rename("reading", to: "Work 50% · 写作")
        let restored = Preferences(defaults: defaults)
        precondition(restored.commands.first { $0.id == "reading" }?.title == "Work 50% · 写作")
        do {
            try restored.bind(8, to: "reading")
            preconditionFailure("Expected a key conflict")
        } catch {
            precondition(error.localizedDescription.contains(chinese ? "居中" : "Center"))
            precondition(error.localizedDescription.contains("Work 50% · 写作"))
        }
        try restored.rename("reading", to: "阅读")
        let renamed = Preferences(defaults: defaults)
        precondition(renamed.commands.first { $0.id == "reading" }?.title == "阅读")
        precondition(Keycaps.labels[122] == "F1" && Keycaps.labels[111] == "F12")
        let newKeys = [
            "key.clickToRecord", "key.function", "key.noModifiers", "key.recording",
            "key.swapConfirm", "key.swapTitle", "key.unsupported", "preset.readingRange",
            "reading.dragHint", "reading.height", "reading.resetSize", "reading.width", "settings.recordHint",
            "settings.resetConfirmButton", "settings.resetConfirmMessage", "settings.resetConfirmTitle",
            "settings.resetShortcuts", "shortcut.cancelHint", "shortcut.recording", "shortcut.system",
        ]
        for key in newKeys {
            precondition(localized(key) != key, "Missing localization for \(key)")
        }
        print("PASS Localization: \(expected), legacy presets, custom names, shortcuts and errors")
    }
}
