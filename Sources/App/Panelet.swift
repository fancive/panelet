import SwiftUI
import ApplicationServices

@main
enum Panelet {
    @MainActor static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate {
    private let windows = AXWindows()
    private lazy var engine = WindowEngine(access: windows)
    private let preferences = Preferences()
    private let shortcut = GlobalShortcut()
    private lazy var panel = ControllerPanel()
    private var settings: NSWindow?
    private var menuTarget: Result<Target, Error>?
    private var statusItem: NSStatusItem!
    private var timer: Timer?
    private var registered: Bool { shortcut.registeredOK }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let bar = NSMenu()
        let app = NSMenu()
        app.addItem(withTitle: localized("menu.close"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        app.addItem(withTitle: localized("menu.quit"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        bar.addItem(withTitle: "Panelet", action: nil, keyEquivalent: "").submenu = app
        let edit = NSMenu(title: localized("menu.edit"))
        for (title, action, key) in [(localized("menu.cut"), #selector(NSText.cut(_:)), "x"), (localized("menu.copy"), #selector(NSText.copy(_:)), "c"),
                                     (localized("menu.paste"), #selector(NSText.paste(_:)), "v"), (localized("menu.selectAll"), #selector(NSText.selectAll(_:)), "a")] {
            edit.addItem(withTitle: title, action: action, keyEquivalent: key)
        }
        bar.addItem(withTitle: localized("menu.edit"), action: nil, keyEquivalent: "").submenu = edit
        NSApp.mainMenu = bar
        windows.onClosed = { [weak self] id in self?.engine.forget(id) }
        shortcut.onPress = { [weak self] in self?.togglePanel() }
        preferences.register = { [weak self] key in
            guard let self else { return }
            try self.shortcut.replace(key)
            self.updateIcon()
        }
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let menu = NSMenu()
        menu.delegate = self
        menu.autoenablesItems = false
        statusItem.menu = menu
        try? preferences.register?(preferences.shortcut)
        updateIcon()

        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, AXIsProcessTrusted() else { return }
                self.windows.pruneClosed()
            }
        }
        if !AXIsProcessTrusted() || !registered {
            showSettings()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        timer?.invalidate()
        shortcut.stop()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettings()
        return true
    }

    private func updateIcon() {
        let name = registered ? "rectangle.split.2x1" : "exclamationmark.rectangle"
        let image = NSImage(systemSymbolName: name, accessibilityDescription: "Panelet")
            ?? NSImage(systemSymbolName: "rectangle", accessibilityDescription: "Panelet")
        image?.isTemplate = true
        statusItem.button?.image = image
        statusItem.button?.toolTip = registered ? "Panelet" : localized("menu.shortcutWarning")
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let trusted = AXIsProcessTrusted()
        menuTarget = trusted ? Result { try engine.capture() } : nil
        let label = registered ? preferences.shortcut.label : localized("menu.unavailable")
        menu.addItem(.sectionHeader(title: "Panelet  ·  " + label))
        add(menu, localized("menu.open"), "rectangle.split.2x1", #selector(openController))
        add(menu, localized("menu.save"), "plus.square", #selector(savePreset))
        menu.addItem(.separator())
        add(menu, localized("menu.settings"), "slider.horizontal.3", #selector(showSettings))
        add(menu, trusted ? localized("access.granted") : localized("access.enable"), trusted ? "checkmark.circle" : "lock", #selector(accessibility))
        menu.addItem(.separator())
        add(menu, localized("menu.quit"), "power", #selector(quit))
    }

    private func add(_ menu: NSMenu, _ title: String, _ symbol: String, _ action: Selector) {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        menu.addItem(item)
    }

    @objc private func quit() { NSApp.terminate(nil) }

    @objc private func accessibility() {
        if AXIsProcessTrusted() {
            message(localized("access.granted"), localized("access.next"))
        } else {
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
        }
    }

    @objc private func showSettings() {
        panel.dismiss()
        if settings == nil {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 620, height: 660),
                                  styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.title = localized("settings.title")
            let hosting = NSHostingView(rootView: SettingsRoot(
                sizeLimit: settingsSizeLimit(for: window),
                preferences: preferences,
                shortcut: shortcut,
                authorize: { [weak self] in self?.accessibility() },
                onRecordingChange: { [weak self] recording in
                    guard let self else { return }
                    if recording {
                        self.shortcut.suspend()
                    } else {
                        self.shortcut.resume()
                        self.updateIcon()
                    }
                }
            ))
            window.contentView = hosting
            window.setContentSize(hosting.fittingSize)
            window.center()
            settings = window
            window.delegate = self
        }
        fitSettings()
        NSApp.activate()
        settings?.makeKeyAndOrderFront(nil)
    }

    func windowDidChangeScreen(_ notification: Notification) {
        fitSettings()
    }

    func applicationDidChangeScreenParameters(_ notification: Notification) {
        fitSettings()
    }

    private func settingsSizeLimit(for window: NSWindow) -> NSSize {
        guard let screen = window.screen ?? NSScreen.main else { return NSSize(width: 620, height: CGFloat.infinity) }
        return SettingsContent.sizeLimit(for: window, in: screen.visibleFrame)
    }

    private func fitSettings() {
        guard let window = settings, let hosting = window.contentView as? NSHostingView<SettingsRoot> else { return }
        let limit = settingsSizeLimit(for: window)
        if hosting.rootView.sizeLimit != limit {
            hosting.rootView.sizeLimit = limit
        }
        window.setContentSize(hosting.fittingSize)
        constrainSettings()
    }

    func windowDidResize(_ notification: Notification) {
        // A newly visible banner can grow the hosting view downwards past the Dock.
        constrainSettings()
    }

    private func constrainSettings() {
        guard let window = settings, let screen = window.screen ?? NSScreen.main else { return }
        let origin = SettingsContent.constrainedOrigin(of: window.frame, in: screen.visibleFrame)
        if origin != window.frame.origin { window.setFrameOrigin(origin) }
    }

    private func togglePanel() {
        if panel.isVisible { panel.dismiss(); return }
        guard NSApp.modalWindow == nil else { return }
        guard AXIsProcessTrusted() else { showSettings(); return }
        open(Result { try engine.capture() })
    }

    @objc private func openController() {
        let snapshot = menuTarget
        DispatchQueue.main.async { [weak self] in
            guard let snapshot else { self?.showSettings(); return }
            self?.open(snapshot)
        }
    }

    private func open(_ result: Result<Target, Error>) {
        do {
            let target = try result.get()
            let name = NSWorkspace.shared.frontmostApplication?.localizedName ?? localized("panel.current")
            panel.present(commands: preferences.commands, appName: name, target: target, engine: engine) { [weak self] in
                self?.showSettings()
            }
        } catch {
            message(localized("panel.unavailable"), error.localizedDescription)
        }
    }

    @objc private func savePreset() {
        guard let menuTarget else { showSettings(); return }
        do {
            let frame = try engine.relativeFrame(for: menuTarget.get())
            let prompt = NSAlert()
            prompt.messageText = localized("preset.save")
            prompt.informativeText = localized("preset.explanation")
            let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 270, height: 24))
            field.placeholderString = localized("preset.name")
            prompt.accessoryView = field
            prompt.addButton(withTitle: localized("button.save"))
            prompt.addButton(withTitle: localized("button.cancel"))
            prompt.window.initialFirstResponder = field
            NSApp.activate()
            while prompt.runModal() == .alertFirstButtonReturn {
                do {
                    try preferences.add(name: field.stringValue, relative: frame)
                    showSettings()
                    break
                } catch { prompt.informativeText = error.localizedDescription }
            }
        } catch { message(localized("preset.failed"), error.localizedDescription) }
    }

    private func message(_ title: String, _ detail: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = detail
        alert.addButton(withTitle: localized("button.gotIt"))
        NSApp.activate()
        alert.runModal()
    }
}

private struct SettingsRoot: View {
    var sizeLimit: NSSize
    @ObservedObject var preferences: Preferences
    @ObservedObject var shortcut: GlobalShortcut
    let authorize: () -> Void
    let onRecordingChange: (Bool) -> Void
    @State private var trusted = AXIsProcessTrusted()

    var body: some View {
        SettingsContent(
            sizeLimit: sizeLimit, trusted: trusted, registeredOK: shortcut.registeredOK,
            checkAccess: { trusted = AXIsProcessTrusted() }, authorize: authorize,
            settings: SettingsView(preferences: preferences, onRecordingChange: onRecordingChange)
        )
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            trusted = AXIsProcessTrusted()
        }
    }
}
