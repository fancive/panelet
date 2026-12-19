import AppKit
import Carbon

@main
struct AppTests {
    // Deliver synchronously to this process only, without posting a keyboard event.
    @MainActor private static func sendPress(_ id: UInt32) -> OSStatus {
        var event: EventRef?
        guard CreateEvent(nil, OSType(kEventClassKeyboard), UInt32(kEventHotKeyPressed),
                          GetCurrentEventTime(), 0, &event) == noErr, let event else {
            fatalError("Could not create hotkey event")
        }
        defer { ReleaseEvent(event) }
        var hotKey = EventHotKeyID(signature: 0x504E4C54, id: id)
        let result = SetEventParameter(event, EventParamName(kEventParamDirectObject),
            EventParamType(typeEventHotKeyID), MemoryLayout<EventHotKeyID>.size, &hotKey)
        precondition(result == noErr)
        return SendEventToEventTarget(event, GetApplicationEventTarget())
    }

    @MainActor private static func testDelivery(_ first: Shortcut, _ second: Shortcut) throws {
        let manager = GlobalShortcut()
        let competitor = GlobalShortcut()
        defer {
            manager.stop()
            competitor.stop()
        }
        var presses = 0
        manager.onPress = { presses += 1 }
        func checkPress(_ id: UInt32, handled: Bool, line: UInt = #line) {
            let before = presses
            let status = sendPress(id)
            precondition(presses - before == (handled ? 1 : 0), "Unexpected callback count", line: line)
            precondition(status == (handled ? noErr : OSStatus(eventNotHandledErr)), "Unexpected event status", line: line)
        }

        // Run first in this executable. Each Carbon registration attempt consumes an ID.
        let original: UInt32 = 1
        try manager.replace(first)
        checkPress(original, handled: true)

        manager.suspend()
        precondition(manager.registeredOK)
        checkPress(original, handled: false)
        try competitor.replace(first) // ID 2
        manager.resume() // Attempt 3 fails while the competitor holds the shortcut.
        precondition(!manager.registeredOK)
        checkPress(original, handled: false)

        competitor.stop()
        let retry: UInt32 = 4
        try manager.replace(first)
        precondition(manager.registeredOK)
        checkPress(original, handled: false)
        checkPress(retry, handled: true)

        try manager.replace(second)
        checkPress(retry, handled: false)
        checkPress(5, handled: true)
    }

    @MainActor static func main() throws {
        _ = NSApplication.shared
        let mods: NSEvent.ModifierFlags = [.command, .control, .option, .shift]
        let first = Shortcut(keyCode: UInt16(kVK_F7), modifiers: mods)
        let second = Shortcut(keyCode: UInt16(kVK_F8), modifiers: mods)
        try testDelivery(first, second)

        let manager = GlobalShortcut()
        let owner = GlobalShortcut()
        defer {
            manager.stop()
            owner.stop()
        }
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

        print("PASS: Carbon delivery, registration, idempotency, duplicate rejection, retention, suspend/resume, release and rebind")
    }
}
