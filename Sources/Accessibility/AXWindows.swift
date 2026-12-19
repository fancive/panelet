import AppKit
import ApplicationServices

@MainActor final class AXWindows: WindowAccess {
    private struct Entry {
        let id = UUID()
        let element: AXUIElement
        var revision = 0
    }

    private let client: AXClient
    private var windows: [Entry] = []
    private var nextProbe = 0
    private(set) var isProbing = false
    var onClosed: ((UUID) -> Void)?

    convenience init() { self.init(client: SystemAX()) }
    init(client: AXClient) { self.client = client }

    // All NSScreen frames use the lower left of the first screen as origin.
    // Use its height even when converting the visible area of another screen.
    static func axRect(_ rect: CGRect, primaryHeight: CGFloat) -> CGRect {
        CGRect(x: rect.minX, y: primaryHeight - rect.maxY, width: rect.width, height: rect.height)
    }

    var displays: [Display] {
        let screens = NSScreen.screens
        guard let primary = screens.first else { return [] }
        let height = primary.frame.height
        return screens.compactMap { screen in
            guard let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
                return nil
            }
            return Display(id: id.uint32Value, frame: Self.axRect(screen.frame, primaryHeight: height),
                           usable: Self.axRect(screen.visibleFrame, primaryHeight: height), primary: screen === primary)
        }
    }

    func focusedID() throws -> UUID {
        try requireAccess()
        let focused = try client.focusedWindow()
        try validate(focused)
        // Distinct AX handles can describe the same window. Titles, positions
        // and application PIDs alone cannot distinguish two document windows.
        if let index = windows.firstIndex(where: { CFEqual($0.element, focused) }) {
            windows[index].revision &+= 1
            return windows[index].id
        }
        let entry = Entry(element: focused)
        windows.append(entry)
        return entry.id
    }

    func pruneClosed() {
        guard !isProbing, !windows.isEmpty, client.trusted else { return }
        isProbing = true
        // One probe per tick. Walk backwards so removals and new captures at
        // the tail cannot skip or starve the rest of this pass.
        if nextProbe == 0 { nextProbe = windows.count }
        nextProbe -= 1
        let index = nextProbe
        let id = windows[index].id
        let revision = windows[index].revision
        let probe = client.makeCloseProbe(for: windows[index].element)
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let status = probe()
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                defer { self.isProbing = false }
                // Only appends and foreground use can occur during a probe.
                // A newer observation of this window supersedes the result.
                guard status == .invalidUIElement, self.client.trusted,
                      self.windows[index].id == id, self.windows[index].revision == revision else { return }
                self.windows.remove(at: index)
                self.onClosed?(id)
            }
        }
    }

    private func requireAccess() throws {
        guard client.trusted else { throw axPermissionNotice }
    }

    private func window(_ id: UUID) throws -> AXUIElement {
        try requireAccess()
        guard let index = windows.firstIndex(where: { $0.id == id }) else { throw axClosedNotice }
        windows[index].revision &+= 1
        return windows[index].element
    }

    private func validate(_ window: AXUIElement) throws {
        guard try client.read(kAXRoleAttribute, from: window) as? String == kAXWindowRole,
              try client.read(kAXSubroleAttribute, from: window) as? String == kAXStandardWindowSubrole else {
            throw Notice(localized("window.standard"))
        }
        guard let minimized = try client.read(kAXMinimizedAttribute, from: window) as? Bool,
              let fullScreen = try client.read("AXFullScreen", from: window) as? Bool else {
            throw Notice(localized("window.unknown"))
        }
        if minimized { throw Notice(localized("window.minimized")) }
        if fullScreen { throw Notice(localized("window.fullScreen")) }
    }

    func frame(of id: UUID) throws -> CGRect {
        let element = try window(id)
        try validate(element)
        return try readFrame(element)
    }

    private func readFrame(_ element: AXUIElement) throws -> CGRect {
        var rect = CGRect.zero
        let position = try client.read(kAXPositionAttribute, from: element)
        let size = try client.read(kAXSizeAttribute, from: element)
        guard CFGetTypeID(position) == AXValueGetTypeID(), CFGetTypeID(size) == AXValueGetTypeID(),
              AXValueGetValue(position as! AXValue, .cgPoint, &rect.origin),
              AXValueGetValue(size as! AXValue, .cgSize, &rect.size), valid(rect) else {
            throw Notice(localized("window.unreadable"))
        }
        return rect
    }

    private func valid(_ rect: CGRect) -> Bool {
        rect.origin.x.isFinite && rect.origin.y.isFinite && rect.size.width.isFinite &&
        rect.size.height.isFinite && rect.size.width > 0 && rect.size.height > 0
    }

    func setFrame(_ frame: CGRect, of id: UUID) throws {
        guard valid(frame) else { throw Notice(localized("window.invalid")) }
        let element = try window(id)
        try validate(element)
        let current = try readFrame(element)
        let move = current.origin != frame.origin
        let resize = current.size != frame.size

        // Preflight both requested changes before making either one. A window
        // with a fixed size can still be centered.
        if move, try !client.writable(kAXPositionAttribute, on: element) {
            throw Notice(localized("window.immovable"))
        }
        if resize, try !client.writable(kAXSizeAttribute, on: element) {
            throw Notice(localized("window.fixed"))
        }

        func write(_ value: AXValue?, _ key: String) throws {
            guard let value else { throw Notice(localized("window.conversion")) }
            guard CFEqual(try client.focusedWindow(), element) else { throw axFocusNotice }
            // Even in a focus race the write is addressed to the captured handle.
            try client.write(value, for: key, on: element)
        }

        // Move before growing so the old origin does not constrain the new size.
        // Shrink before moving so a smaller window can reach the far edge.
        var target = frame
        let moveFirst = move && frame.width >= current.width && frame.height >= current.height
        if moveFirst { try write(AXValueCreate(.cgPoint, &target.origin), kAXPositionAttribute) }
        if resize { try write(AXValueCreate(.cgSize, &target.size), kAXSizeAttribute) }
        if move && !moveFirst { try write(AXValueCreate(.cgPoint, &target.origin), kAXPositionAttribute) }
    }
}
