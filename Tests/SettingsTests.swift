import AppKit
import SwiftUI

@main
struct SettingsTests {
    @MainActor static func main() throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.finishLaunching()

        let suite = "Panelet.SettingsTests.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let preferences = Preferences(defaults: defaults)
        let global = GlobalShortcut()
        let competitor = GlobalShortcut()
        defer {
            global.stop()
            competitor.stop()
        }

        preferences.register = { shortcut in
            try global.replace(shortcut)
        }
        let initial = Shortcut(keyCode: 35, modifiers: [.command, .control, .option, .shift]) // ⌃⌥⇧⌘P
        let second = Shortcut(keyCode: 34, modifiers: [.command, .control, .option, .shift])  // ⌃⌥⇧⌘I
        try preferences.setShortcut(initial)

        let recorder = SettingsRecorder()
        var surfaceError: String?
        let toggleSuspension: (Bool) -> Void = { active in
            if active { global.suspend() } else { global.resume() }
        }

        // 1. Entering global shortcut recording synchronously releases the Carbon hotkey so pressing it won't self-trigger.
        recorder.start(.globalShortcut, preferences: preferences, onRecordingChange: toggleSuspension) { surfaceError = $0 }
        precondition(recorder.isRecording)
        try competitor.replace(initial) // proves Carbon released initial during recording
        competitor.stop()

        // 2. Invalid combos (no modifier, reserved Cmd+Q/Cmd+M) keep recording alive and report inline error.
        recorder.handleKey(keyCode: 0, modifiers: [], preferences: preferences) { surfaceError = $0 }
        precondition(recorder.isRecording && recorder.error != nil)
        recorder.handleKey(keyCode: 12, modifiers: [.command], preferences: preferences) { surfaceError = $0 }
        precondition(recorder.isRecording && recorder.error?.contains("保留") == true)
        recorder.handleKey(keyCode: 46, modifiers: [.command], preferences: preferences) { surfaceError = $0 }
        precondition(recorder.isRecording && recorder.error?.contains("保留") == true)

        // 3. Valid combo updates Preferences, re-registers Carbon hotkey, and exits recording cleanly.
        recorder.handleKey(keyCode: second.keyCode, modifiers: second.modifiers, preferences: preferences) { surfaceError = $0 }
        precondition(!recorder.isRecording && recorder.error == nil && preferences.shortcut == second)
        do {
            try competitor.replace(second)
            preconditionFailure("Expected newly recorded shortcut to be actively registered in Carbon")
        } catch is Notice { }

        // 4. Esc cancellation restores the previous Carbon hotkey synchronously (no runloop flush needed).
        recorder.start(.globalShortcut, preferences: preferences, onRecordingChange: toggleSuspension) { surfaceError = $0 }
        recorder.handleKey(keyCode: 53, modifiers: [], preferences: preferences) { surfaceError = $0 }
        precondition(!recorder.isRecording)
        do {
            try competitor.replace(second)
            preconditionFailure("Expected Esc cancellation to synchronously restore Carbon hotkey")
        } catch is Notice { }

        // 5. Menu tracking and closing the real Settings NSWindow both stop recording and restore Carbon synchronously.
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 560),
                              styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: SettingsView(
            preferences: preferences, recorder: recorder, onRecordingChange: toggleSuspension
        ))
        window.makeKeyAndOrderFront(nil)
        RunLoop.current.run(until: Date().addingTimeInterval(0.05))

        recorder.start(.globalShortcut, preferences: preferences, onRecordingChange: toggleSuspension) { surfaceError = $0 }
        try competitor.replace(second)
        competitor.stop()
        NotificationCenter.default.post(name: NSMenu.didBeginTrackingNotification, object: NSMenu())
        precondition(!recorder.isRecording)
        do {
            try competitor.replace(second)
            preconditionFailure("Expected menu tracking to synchronously restore Carbon hotkey")
        } catch is Notice { }

        recorder.start(.globalShortcut, preferences: preferences, onRecordingChange: toggleSuspension) { surfaceError = $0 }
        try competitor.replace(second)
        competitor.stop()
        window.close()
        // Assert immediately with zero RunLoop spin (would fail if SwiftUI .onChange were used).
        precondition(!recorder.isRecording)
        do {
            try competitor.replace(second)
            preconditionFailure("Expected window.close() to synchronously restore Carbon hotkey")
        } catch is Notice { }
        precondition(surfaceError == nil)

        // 6. Command single-key recording: rejects modifiers & unsupported keys, detects conflict for swap, and binds free keys.
        recorder.start(.command("reading"), preferences: preferences, onRecordingChange: toggleSuspension) { surfaceError = $0 }
        recorder.handleKey(keyCode: 0, modifiers: [.command], preferences: preferences) { surfaceError = $0 }
        precondition(recorder.isRecording && recorder.error != nil)
        recorder.handleKey(keyCode: 200, modifiers: [], preferences: preferences) { surfaceError = $0 }
        precondition(recorder.isRecording && recorder.error != nil)
        recorder.handleKey(keyCode: 123, modifiers: [], preferences: preferences) { surfaceError = $0 } // bound to left
        precondition(!recorder.isRecording && recorder.pendingSwap?.conflict.id == "left")
        if let swap = recorder.pendingSwap {
            try preferences.bind(swap.keyCode, to: swap.target.id, swapOnConflict: true)
            recorder.pendingSwap = nil
        }
        precondition(preferences.commands.first { $0.id == "reading" }?.keyCode == 123)
        precondition(preferences.commands.first { $0.id == "left" }?.keyCode == 48)
        // Confirm Carbon hotkey is active again after command recording completed.
        do {
            try competitor.replace(second)
            preconditionFailure("Expected Carbon hotkey to be restored after command recording")
        } catch is Notice { }

        // 7. Rebinding back to default prunes redundant binding override cleanly.
        try preferences.bind(48, to: "reading", swapOnConflict: true)
        precondition(preferences.commands.first { $0.id == "reading" }?.keyCode == 48)
        precondition(preferences.commands.first { $0.id == "left" }?.keyCode == 123)

        // 8. Interactive ReadingPreview geometry: hit-testing, symmetric 5%/1% snapping, clamping & AppKit Y-flip.
        let screen = ReadingResize.screenRect(in: CGSize(width: 240, height: 150))
        let defaultFrame = ReadingResize.windowFrame(for: Preferences.defaultReadingFrame, in: screen)
        precondition(ReadingResize.hitTest(CGPoint(x: defaultFrame.minX, y: defaultFrame.minY), frame: defaultFrame) == .topLeft)
        precondition(ReadingResize.hitTest(CGPoint(x: defaultFrame.maxX, y: defaultFrame.minY), frame: defaultFrame) == .topRight)
        precondition(ReadingResize.hitTest(CGPoint(x: defaultFrame.minX, y: defaultFrame.maxY), frame: defaultFrame) == .bottomLeft)
        precondition(ReadingResize.hitTest(CGPoint(x: defaultFrame.maxX, y: defaultFrame.maxY), frame: defaultFrame) == .bottomRight)
        precondition(ReadingResize.hitTest(CGPoint(x: defaultFrame.minX, y: defaultFrame.midY), frame: defaultFrame) == .left)
        precondition(ReadingResize.hitTest(CGPoint(x: defaultFrame.maxX, y: defaultFrame.midY), frame: defaultFrame) == .right)
        precondition(ReadingResize.hitTest(CGPoint(x: defaultFrame.midX, y: defaultFrame.minY), frame: defaultFrame) == .top)
        precondition(ReadingResize.hitTest(CGPoint(x: defaultFrame.midX, y: defaultFrame.maxY), frame: defaultFrame) == .bottom)
        precondition(ReadingResize.hitTest(CGPoint(x: defaultFrame.midX, y: defaultFrame.midY), frame: defaultFrame) == nil)

        // Right-edge drag snaps to 5% by default, switches to 1% with Option (fine), and preserves height.
        let right63 = CGPoint(x: screen.midX + screen.width * 0.63 / 2, y: screen.midY)
        let snappedWidth = ReadingResize.resized(from: Preferences.defaultReadingFrame, handle: .right, point: right63, in: screen, fine: false)
        precondition(abs(snappedWidth.width - 0.65) < 1e-9 && abs(snappedWidth.height - 0.5) < 1e-9)
        let fineWidth = ReadingResize.resized(from: Preferences.defaultReadingFrame, handle: .right, point: right63, in: screen, fine: true)
        precondition(abs(fineWidth.width - 0.63) < 1e-9 && abs(fineWidth.height - 0.5) < 1e-9)

        // Dragging past center must clamp to 20% instead of inverting width.
        let pastCenter = CGPoint(x: screen.midX - 40, y: screen.midY)
        let clampedRight = ReadingResize.resized(from: Preferences.defaultReadingFrame, handle: .right, point: pastCenter, in: screen, fine: false)
        precondition(abs(clampedRight.width - 0.2) < 1e-9)

        // Top-edge drag changes height only while preserving exact 3/7 default width.
        let top82 = CGPoint(x: screen.midX, y: screen.midY - screen.height * 0.82 / 2)
        let snappedHeight = ReadingResize.resized(from: Preferences.defaultReadingFrame, handle: .top, point: top82, in: screen, fine: false)
        precondition(abs(snappedHeight.width - (3.0 / 7.0)) < 1e-9 && abs(snappedHeight.height - 0.8) < 1e-9)

        // Corner drag adjusts both dimensions simultaneously and clamps at 100%.
        let cornerOut = CGPoint(x: screen.maxX + 30, y: screen.maxY + 30)
        let full = ReadingResize.resized(from: Preferences.defaultReadingFrame, handle: .bottomRight, point: cornerOut, in: screen, fine: false)
        precondition(abs(full.width - 1.0) < 1e-9 && abs(full.height - 1.0) < 1e-9)

        // AppKit screenFrame conversion flips upper-left normalized Y into AppKit bottom-left visibleFrame.
        let visible = NSRect(x: 0, y: 40, width: 1440, height: 860)
        let topLeftQuarter = ReadingResize.screenFrame(for: CGRect(x: 0, y: 0, width: 0.5, height: 0.5), in: visible)
        precondition(topLeftQuarter == NSRect(x: 0, y: 470, width: 720, height: 430))
        let centered60x80 = ReadingResize.screenFrame(for: Preferences.centeredFrame(width: 0.6, height: 0.8), in: visible)
        precondition(centered60x80 == NSRect(x: 288, y: 126, width: 864, height: 688))

        // Overlay lifecycle smoke check.
        let overlay = ReadingOverlayController()
        overlay.show(relative: Preferences.centeredFrame(width: 0.65, height: 0.8), in: window)
        overlay.pulse(relative: Preferences.defaultReadingFrame, in: window)
        overlay.hide()

        print("PASS Settings: live recorder suspension/restoration, reserved Cmd guards, Esc sync restore, command swap, Reading drag geometry & overlay")
    }
}
