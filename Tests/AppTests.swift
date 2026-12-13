import AppKit
import Carbon

@main
struct AppTests {
    @MainActor static func main() throws {
        _ = NSApplication.shared
        let manager = GlobalShortcut()
        let mods: NSEvent.ModifierFlags = [.command, .control, .option, .shift]
        let first = Shortcut(keyCode: 35, modifiers: mods)
        let second = Shortcut(keyCode: 34, modifiers: mods)
        let owner = GlobalShortcut()
        try manager.replace(first)
        try manager.replace(first)
        try owner.replace(second)
        do {
            try manager.replace(second)
            fatalError("duplicate passed")
        } catch is Notice { }
        do {
            try owner.replace(first)
            fatalError("lost original shortcut")
        } catch is Notice { }
        owner.stop()
        try manager.replace(second)
        try owner.replace(first)
        owner.stop()
        manager.stop()
        print("PASS: Carbon registration, idempotency, duplicate rejection, retention, release and rebind")
    }
}
