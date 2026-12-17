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

        // Verify suspend releases the Carbon hotkey during recording and resume restores it.
        manager.suspend()
        precondition(manager.registeredOK)
        owner.stop()
        try owner.replace(second)
        owner.stop()
        manager.resume()
        precondition(manager.registeredOK)
        do {
            try owner.replace(second)
            fatalError("resume did not restore hotkey")
        } catch is Notice { }

        // Verify replace while suspended registers the new shortcut cleanly and clears suspended state.
        manager.suspend()
        try manager.replace(first)
        manager.resume() // no-op since replace already re-registered
        do {
            try owner.replace(first)
            fatalError("replace while suspended did not register new hotkey")
        } catch is Notice { }

        // Verify failed replace while suspended preserves previous shortcut for resume.
        try owner.replace(second)
        manager.suspend()
        do {
            try manager.replace(second)
            fatalError("taken shortcut passed while suspended")
        } catch is Notice { }
        manager.resume()
        do {
            try owner.replace(first)
            fatalError("resume did not restore previous shortcut after failed replace")
        } catch is Notice { }

        owner.stop()
        manager.stop()
        print("PASS: Carbon registration, idempotency, duplicate rejection, retention, suspend/resume, release and rebind")
    }
}
