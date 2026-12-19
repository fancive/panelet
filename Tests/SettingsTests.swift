import AppKit
import SwiftUI

private extension NSView {
    var descendants: [NSView] { subviews.flatMap { [$0] + $0.descendants } }
}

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
        try checkLayout(preferences)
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
        precondition(recorder.isRecording && recorder.error == localized("shortcut.system"))
        recorder.handleKey(keyCode: 46, modifiers: [.command], preferences: preferences) { surfaceError = $0 }
        precondition(recorder.isRecording && recorder.error == localized("shortcut.system"))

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
        try checkEditing(in: window, preferences: preferences, recorder: recorder, toggle: toggleSuspension)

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

        print("PASS Settings: hosted banner layouts, size editing, live recorder suspension/restoration, reserved Cmd guards, Esc sync restore, command swap, Reading drag geometry & overlay")
    }

    @MainActor private static func checkEditing(in window: NSWindow, preferences: Preferences,
                                                recorder: SettingsRecorder, toggle: @escaping (Bool) -> Void) throws {
        let views = window.contentView!.descendants
        let fields = views.compactMap { $0 as? NSTextField }.filter(\.isEditable)
        let width = fields.first { $0.stringValue == "43" }!
        let height = fields.first { $0.stringValue == "50" }!
        func settle() {
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
            window.layoutIfNeeded()
        }
        func edit(_ field: NSTextField, _ text: String) {
            precondition(window.makeFirstResponder(field))
            let editor = field.currentEditor() as! NSTextView
            editor.string = text
            editor.didChangeText()
        }
        func key(_ code: UInt16, _ text: String, _ flags: NSEvent.ModifierFlags = []) {
            let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags,
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, characters: text, charactersIgnoringModifiers: text, isARepeat: false, keyCode: code)!
            window.sendEvent(event)
        }

        // Native Tab can transfer focus inside textDidEndEditing, unlike makeFirstResponder.
        for waitForLayout in [false, true] {
            edit(width, "68")
            key(48, "\t")
            if waitForLayout { settle() }
            precondition(height.currentEditor() != nil)
            key(26, "7")
            key(25, "9")
            settle()
            precondition(height.currentEditor()?.string == "79")
            key(36, "\r")
            settle()
            precondition(preferences.readingFrame.size == CGSize(width: 0.68, height: 0.79))
            try preferences.resetReadingSize()
            settle()
        }
        edit(height, "79")
        key(48, "\u{19}", .shift)
        settle()
        precondition(width.currentEditor() != nil)
        key(22, "6")
        key(28, "8")
        window.makeFirstResponder(nil)
        settle()
        precondition(preferences.readingFrame.size == CGSize(width: 0.68, height: 0.79))

        // Focus the sibling before SwiftUI receives an external size change.
        try preferences.resetReadingSize()
        settle()
        edit(width, "88")
        try preferences.setReadingSize(width: 0.65, height: 0.74)
        precondition(window.makeFirstResponder(height))
        precondition(height.currentEditor()?.string == "74")
        settle()
        window.makeFirstResponder(nil)
        precondition(preferences.readingFrame.size == CGSize(width: 0.65, height: 0.74))
        try preferences.setReadingSize(width: 0.66, height: 0.79)
        settle()
        edit(width, "88")
        try preferences.resetReadingSize()
        precondition(window.makeFirstResponder(height))
        precondition(height.currentEditor()?.string == "50")
        settle()
        window.makeFirstResponder(nil)
        precondition(preferences.isReadingDefault)

        // A real edit back to the old displayed percentage must still apply immediately.
        try preferences.setReadingSize(width: 0.65, height: 0.74)
        edit(height, "50")
        window.makeFirstResponder(nil)
        precondition(preferences.readingFrame.size == CGSize(width: 0.65, height: 0.5))
        try preferences.resetReadingSize()
        settle()

        // Simulate the model writes of a drag and a reset with the actual field editor active.
        precondition(window.makeFirstResponder(width))
        try preferences.setReadingSize(width: 0.8, height: 0.75)
        settle()
        precondition(width.stringValue == "80" && height.stringValue == "75")
        window.makeFirstResponder(nil)
        settle()
        precondition(preferences.readingFrame.size == CGSize(width: 0.8, height: 0.75))
        edit(width, "70")
        try preferences.resetReadingSize()
        window.makeFirstResponder(nil) // blur before the next SwiftUI update
        settle()
        precondition(preferences.isReadingDefault && width.stringValue == "43")

        edit(height, "99")
        recorder.start(.command("reading"), preferences: preferences, onRecordingChange: toggle) { _ in }
        settle()
        precondition(recorder.isRecording && height.currentEditor() == nil && height.stringValue == "50")
        precondition(window.makeFirstResponder(height))
        precondition(!recorder.isRecording && preferences.isReadingDefault)
        edit(height, "110")
        (height.currentEditor() as! NSTextView).doCommand(by: #selector(NSResponder.insertNewline(_:)))
        settle()
        precondition(preferences.readingFrame.width == 3.0 / 7 && preferences.readingFrame.height == 1)
        edit(width, "5")
        precondition(window.makeFirstResponder(height))
        settle()
        precondition(preferences.readingFrame.width == 0.2 && height.currentEditor() != nil)
        edit(height, "invalid")
        window.makeFirstResponder(nil)
        settle()
        precondition(height.stringValue == "100")

        try preferences.resetReadingSize()
        settle()
        edit(width, "70")
        let stepper = views.compactMap { $0 as? NSStepper }.first!
        stepper.integerValue += 1
        precondition(stepper.sendAction(stepper.action, to: stepper.target))
        settle()
        window.makeFirstResponder(nil)
        settle()
        precondition(preferences.readingFrame.width == 0.44 && width.stringValue == "44")

        // Starting recording in the same turn as a focus transition must win.
        precondition(window.makeFirstResponder(width))
        recorder.start(.globalShortcut, preferences: preferences, onRecordingChange: toggle) { _ in }
        settle()
        precondition(recorder.isRecording && width.currentEditor() == nil)
        recorder.stop()
        try preferences.resetReadingSize()
    }

    @MainActor private static func checkLayout(_ preferences: Preferences) throws {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 620, height: 660),
                              styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.alphaValue = 0
        for (trusted, registered) in [(true, true), (false, true), (true, false), (false, false)] {
            func content(_ visible: NSRect) -> SettingsContent {
                return SettingsContent(sizeLimit: SettingsContent.sizeLimit(for: window, in: visible),
                                       trusted: trusted, registeredOK: registered, checkAccess: {}, authorize: {},
                                       settings: SettingsView(preferences: preferences))
            }
            var visible = NSRect(x: -1200, y: 32, width: 1200, height: 900)
            let host = NSHostingView(rootView: content(visible))
            window.contentView = host
            window.orderFront(nil)
            let ideal = host.fittingSize
            // Reuse this same hosting view through a shrink and subsequent enlargement.
            let sizes: [(CGFloat, CGFloat)] = [(1200, 900), (1200, 545), (600, 545), (1200, 645), (1200, 705), (1200, 900)]
            for (width, height) in sizes {
                visible.size = NSSize(width: width, height: height)
                host.rootView = content(visible)
                window.setContentSize(host.fittingSize)
                RunLoop.current.run(until: Date().addingTimeInterval(0.04))
                window.layoutIfNeeded()
                let scroll = host.descendants.compactMap { $0 as? NSScrollView }.first!
                let viewport = scroll.convert(scroll.bounds, to: host)
                let limit = window.contentRect(forFrameRect: visible).height
                precondition(ideal.width == 620 && ideal.height >= 660)
                precondition(window.frame.width == min(620, width))
                precondition(abs(host.fittingSize.height - min(ideal.height, limit)) < 1)
                precondition(window.frame.height <= height && host.bounds.size == host.fittingSize)
                let shifted = NSRect(origin: NSPoint(x: 0, y: 15), size: window.frame.size)
                let origin = SettingsContent.constrainedOrigin(of: shifted, in: visible)
                precondition(visible.contains(NSRect(origin: origin, size: shifted.size)))
                // The middle must scroll while leaving room for the banners, header and footer.
                let banners = ideal.height - 660
                precondition(viewport.minY >= banners + 50 && host.bounds.maxY - viewport.maxY >= 40)
                if height == 545 {
                    precondition(viewport.height > 200 && scroll.documentView!.bounds.height > viewport.height)
                }
            }
        }
    }
}
