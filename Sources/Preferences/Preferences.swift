import AppKit
import Combine

// The controller matches physical macOS key codes. Display their ANSI keycaps
// consistently, including when a Chinese input source is active.
enum Keycaps {
    static let groups: [[UInt16]] = [
        [48, 36, 49, 123, 124, 126, 125],
        [18, 19, 20, 21, 23, 22, 26, 28, 25, 29],
        [0, 11, 8, 2, 14, 3, 5, 4, 34, 38, 40, 37, 46, 45, 31, 35, 12, 15, 1, 17, 32, 9, 13, 7, 16, 6],
        [50, 27, 24, 33, 30, 42, 41, 39, 43, 47, 44],
        [122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111],
    ]
    static let codes = groups.flatMap { $0 }
    static let labels = Dictionary(uniqueKeysWithValues: zip(
        codes, ["Tab", "Return", localized("key.space"), "←", "→", "↑", "↓"] +
        "1234567890ABCDEFGHIJKLMNOPQRSTUVWXYZ`-=[]\\;',./".map(String.init) +
        (1...12).map { "F\($0)" }
    ))
    static let modifiers: [(NSEvent.ModifierFlags, String)] = [
        (.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘"),
    ]
    static let supportedModifiers: NSEvent.ModifierFlags = [.control, .option, .shift, .command]
    static let modifierKeyCodes: Set<UInt16> = [54, 55, 56, 57, 58, 59, 60, 61, 62, 63]

    static func modifierSymbols(for flags: NSEvent.ModifierFlags) -> String {
        modifiers.filter { flags.contains($0.0) }.map(\.1).joined()
    }
}

struct Shortcut: Codable, Equatable {
    var keyCode: UInt16
    private var flags: UInt
    var modifiers: NSEvent.ModifierFlags {
        get { NSEvent.ModifierFlags(rawValue: flags) }
        set { flags = newValue.rawValue }
    }

    init(keyCode: UInt16, modifiers: NSEvent.ModifierFlags) {
        self.keyCode = keyCode
        self.flags = modifiers.rawValue
    }

    var label: String {
        Keycaps.modifierSymbols(for: modifiers) + (Keycaps.labels[keyCode] ?? "?")
    }

    func validate() throws {
        guard Keycaps.labels[keyCode] != nil,
              modifiers.isSubset(of: Keycaps.supportedModifiers),
              !modifiers.isDisjoint(with: [.control, .option, .command]) else {
            throw Notice(localized("shortcut.modifier"))
        }
        if modifiers == .command, [4, 12, 13, 46].contains(keyCode) {
            throw Notice(localized("shortcut.system"))
        }
    }
}

struct CommandItem: Identifiable, Equatable {
    let id: String
    let title: String
    let action: Action
    var keyCode: UInt16
    var keyLabel: String { Keycaps.labels[keyCode] ?? "?" }
    var isPreset: Bool {
        if case .preset = action { return true }
        return false
    }
    var canDelete: Bool { isPreset && id != "reading" }
}

private struct Preset: Codable {
    let id: String
    var name: String
    var relative: CGRect
    var renamed: Bool?

    // Version 1.0.3 stored the original Chinese default as a literal.
    var title: String {
        if id == "reading", renamed != true, name == "阅读" { return localized("action.reading") }
        return name
    }
}

private struct Configuration: Codable {
    static let defaultShortcut = Shortcut(keyCode: 46, modifiers: [.control, .shift])
    static let defaultReadingFrame = CGRect(x: 2.0 / 7, y: 0.25, width: 3.0 / 7, height: 0.5)
    static let readingDefaultKeyCode: UInt16 = 48

    var shortcut = defaultShortcut
    var bindings: [String: UInt16] = [:]
    var presets = [Preset(id: "reading", name: "阅读", relative: defaultReadingFrame)]

    static let builtIns: [CommandItem] = [
        .init(id: "left", title: localized("action.left"), action: .left, keyCode: 123),
        .init(id: "right", title: localized("action.right"), action: .right, keyCode: 124),
        .init(id: "top", title: localized("action.top"), action: .top, keyCode: 126),
        .init(id: "bottom", title: localized("action.bottom"), action: .bottom, keyCode: 125),
        .init(id: "topLeft", title: localized("action.topLeft"), action: .topLeft, keyCode: 12),
        .init(id: "topRight", title: localized("action.topRight"), action: .topRight, keyCode: 14),
        .init(id: "bottomLeft", title: localized("action.bottomLeft"), action: .bottomLeft, keyCode: 0),
        .init(id: "bottomRight", title: localized("action.bottomRight"), action: .bottomRight, keyCode: 2),
        .init(id: "firstThird", title: localized("action.firstThird"), action: .firstThird, keyCode: 18),
        .init(id: "middleThird", title: localized("action.middleThird"), action: .middleThird, keyCode: 19),
        .init(id: "lastThird", title: localized("action.lastThird"), action: .lastThird, keyCode: 20),
        .init(id: "center", title: localized("action.center"), action: .center, keyCode: 8),
        .init(id: "fill", title: localized("action.fill"), action: .fill, keyCode: 36),
        .init(id: "restore", title: localized("action.restore"), action: .restore, keyCode: 6),
    ]

    static func defaultKeyCode(for id: String) -> UInt16? {
        if id == "reading" { return readingDefaultKeyCode }
        return builtIns.first { $0.id == id }?.keyCode
    }

    static func nextFreeKey(excluding used: Set<UInt16>) -> UInt16? {
        Keycaps.groups.dropFirst().joined().first { !used.contains($0) }
            ?? Keycaps.codes.first { !used.contains($0) }
    }

    var commands: [CommandItem] {
        let items = Self.builtIns + presets.map {
            CommandItem(id: $0.id, title: $0.title, action: .preset($0.relative), keyCode: Self.readingDefaultKeyCode)
        }
        return items.map { item in
            var item = item
            item.keyCode = bindings[item.id] ?? item.keyCode
            return item
        }
    }

    func validate() throws {
        try shortcut.validate()
        guard presets.first?.id == "reading" else { throw Notice(localized("preset.missing")) }
        var keys = [UInt16: String]()
        for item in commands {
            guard !item.title.isEmpty else {
                throw Notice(localized("preset.duplicate"))
            }
            if case .preset(let frame) = item.action {
                guard !frame.isEmpty, frame.origin.x.isFinite, frame.origin.y.isFinite,
                      frame.width.isFinite, frame.height.isFinite else {
                    throw Notice(localized("preset.frame"))
                }
            }
            guard Keycaps.labels[item.keyCode] != nil else {
                throw Notice(localized("key.reserved"))
            }
            if let previous = keys[item.keyCode] {
                throw Notice(localized("key.conflict", item.keyLabel, previous, item.title))
            }
            keys[item.keyCode] = item.title
        }
    }
}

@MainActor
final class Preferences: ObservableObject {
    static let defaultShortcut = Configuration.defaultShortcut
    static let defaultReadingFrame = Configuration.defaultReadingFrame
    static let readingSizeRange: ClosedRange<Double> = 0.2...1.0

    private static let storageKey = "Panelet.configuration.v1"
    private let defaults: UserDefaults
    @Published private var config: Configuration
    var register: ((Shortcut) throws -> Void)?
    var shortcut: Shortcut { config.shortcut }
    var commands: [CommandItem] { config.commands }
    var readingFrame: CGRect { config.presets.first { $0.id == "reading" }?.relative ?? Self.defaultReadingFrame }
    var isReadingDefault: Bool { readingFrame == Self.defaultReadingFrame }

    var hasCustomShortcuts: Bool {
        if config.shortcut != Self.defaultShortcut { return true }
        return config.commands.contains { item in
            guard let defaultKey = Configuration.defaultKeyCode(for: item.id) else { return false }
            return item.keyCode != defaultKey
        }
    }

    static func centeredFrame(width: Double, height: Double) -> CGRect {
        CGRect(x: (1 - width) / 2, y: (1 - height) / 2, width: width, height: height)
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.storageKey),
           let saved = try? JSONDecoder().decode(Configuration.self, from: data),
           (try? saved.validate()) != nil {
            config = saved
        } else {
            config = Configuration()
        }
    }

    func command(boundTo keyCode: UInt16) -> CommandItem? {
        commands.first { $0.keyCode == keyCode }
    }

    private func update(registerShortcut: Bool = false, _ edit: (inout Configuration) throws -> Void) throws {
        var next = config
        try edit(&next)
        try next.validate()
        let data = try JSONEncoder().encode(next)
        if registerShortcut {
            guard let register else { throw Notice(localized("shortcut.failed")) }
            try register(next.shortcut)
        }
        defaults.set(data, forKey: Self.storageKey)
        config = next
    }

    func setShortcut(_ shortcut: Shortcut) throws {
        // Retrying the same shortcut is useful if another app held it at launch.
        try update(registerShortcut: true) { $0.shortcut = shortcut }
    }

    func bind(_ keyCode: UInt16, to id: String, swapOnConflict: Bool = false) throws {
        guard let target = commands.first(where: { $0.id == id }) else { throw Notice(localized("action.missing")) }
        try update { next in
            if swapOnConflict,
               let other = next.commands.first(where: { $0.keyCode == keyCode && $0.id != id }) {
                next.bindings[other.id] = target.keyCode == Configuration.defaultKeyCode(for: other.id) ? nil : target.keyCode
            }
            next.bindings[id] = keyCode == Configuration.defaultKeyCode(for: id) ? nil : keyCode
        }
    }

    func resetShortcuts() throws {
        try update(registerShortcut: true) { next in
            next.shortcut = Self.defaultShortcut
            var preserved = [String: UInt16]()
            var used = Set<UInt16>([Configuration.readingDefaultKeyCode])
            for item in Configuration.builtIns { used.insert(item.keyCode) }
            // Reserve every nonconflicting binding before a displaced preset can take it.
            let customPresets = next.presets.filter { $0.id != "reading" }
            for preset in customPresets {
                if let existing = next.bindings[preset.id], Keycaps.labels[existing] != nil,
                   used.insert(existing).inserted {
                    preserved[preset.id] = existing
                }
            }
            for preset in customPresets where preserved[preset.id] == nil {
                guard let free = Configuration.nextFreeKey(excluding: used) else {
                    throw Notice(localized("key.exhausted"))
                }
                preserved[preset.id] = free
                used.insert(free)
            }
            next.bindings = preserved
        }
    }

    func setReadingSize(width: Double, height: Double) throws {
        guard width.isFinite, height.isFinite,
              Self.readingSizeRange.contains(width), Self.readingSizeRange.contains(height) else {
            throw Notice(localized("preset.readingRange"))
        }
        guard let index = config.presets.firstIndex(where: { $0.id == "reading" }) else {
            throw Notice(localized("preset.missing"))
        }
        try update {
            $0.presets[index].relative = Self.centeredFrame(width: width, height: height)
        }
    }

    func resetReadingSize() throws {
        guard let index = config.presets.firstIndex(where: { $0.id == "reading" }) else {
            throw Notice(localized("preset.missing"))
        }
        try update {
            $0.presets[index].relative = Self.defaultReadingFrame
        }
    }

    // Validate new names at edit time. A language change can make an existing
    // name match a translated label and must never invalidate saved settings.
    private func checkedName(_ input: String, excluding id: String? = nil) throws -> String {
        let name = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !commands.contains(where: { $0.id != id && $0.title == name }) else {
            throw Notice(localized("preset.duplicate"))
        }
        return name
    }

    func add(name: String, relative: CGRect) throws {
        let used = Set(commands.map(\.keyCode))
        guard let key = Configuration.nextFreeKey(excluding: used) else {
            throw Notice(localized("key.exhausted"))
        }
        let preset = Preset(id: UUID().uuidString, name: try checkedName(name),
                            relative: relative)
        try update {
            $0.presets.append(preset)
            $0.bindings[preset.id] = key
        }
    }

    func rename(_ id: String, to name: String) throws {
        guard let index = config.presets.firstIndex(where: { $0.id == id }) else {
            throw Notice(localized("preset.notFound"))
        }
        let title = try checkedName(name, excluding: id)
        try update {
            $0.presets[index].name = title
            if id == "reading" { $0.presets[index].renamed = true }
        }
    }

    func delete(_ id: String) throws {
        guard commands.contains(where: { $0.id == id && $0.canDelete }) else {
            throw Notice(localized("preset.protected"))
        }
        try update {
            $0.presets.removeAll { $0.id == id }
            $0.bindings[id] = nil
        }
    }
}
