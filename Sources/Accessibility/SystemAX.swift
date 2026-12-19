import AppKit
import ApplicationServices

let axPermissionNotice = Notice(localized("access.instructions"))
let axClosedNotice = Notice(localized("window.closed"))
let axFocusNotice = Notice(localized("window.changed"))

@MainActor protocol AXClient: AnyObject {
    var trusted: Bool { get }
    func focusedWindow() throws -> AXUIElement
    func read(_ key: String, from element: AXUIElement) throws -> CFTypeRef
    func writable(_ key: String, on element: AXUIElement) throws -> Bool
    func write(_ value: AXValue, for key: String, on element: AXUIElement) throws
    func makeCloseProbe(for element: AXUIElement) -> @Sendable () -> AXError
}

// AXUIElement lacks a Sendable annotation. Share only this read-only probe,
// with the handle's existing 250 ms timeout. No AXClient or UI state crosses queues.
private final class CloseProbe: @unchecked Sendable {
    let element: AXUIElement
    init(_ element: AXUIElement) { self.element = element }

    func status() -> AXError {
        guard AXIsProcessTrusted() else { return .apiDisabled }
        var pid: pid_t = 0
        let status = AXUIElementGetPid(element, &pid)
        guard status == .success else { return status }
        guard NSRunningApplication(processIdentifier: pid)?.isTerminated == false else {
            return .invalidUIElement
        }
        var role: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &role)
    }
}

@MainActor final class SystemAX: AXClient {
    private let timeout: Float = 0.25
    private weak var activeProbe: CloseProbe?
    var trusted: Bool { AXIsProcessTrusted() }

    func focusedWindow() throws -> AXUIElement {
        guard let app = NSWorkspace.shared.frontmostApplication, !app.isTerminated,
              app.processIdentifier != ProcessInfo.processInfo.processIdentifier else {
            throw Notice(localized("window.select"))
        }
        let pid = app.processIdentifier
        let application = AXUIElementCreateApplication(pid)
        try check(AXUIElementSetMessagingTimeout(application, timeout))
        let value = try read(kAXFocusedWindowAttribute, from: application)
        guard CFGetTypeID(value) == AXUIElementGetTypeID() else {
            throw Notice(localized("window.missing"))
        }
        let window = value as! AXUIElement
        var owner: pid_t = 0
        try check(AXUIElementGetPid(window, &owner))
        guard owner == pid, NSWorkspace.shared.frontmostApplication == app,
              try read(kAXFrontmostAttribute, from: application) as? Bool == true else {
            throw axFocusNotice
        }
        // The exact same object already has this timeout if it is being probed.
        if activeProbe?.element !== window {
            try check(AXUIElementSetMessagingTimeout(window, timeout))
        }
        return window
    }

    func read(_ key: String, from element: AXUIElement) throws -> CFTypeRef {
        var value: CFTypeRef?
        try check(AXUIElementCopyAttributeValue(element, key as CFString, &value))
        guard let value else { throw Notice(localized("window.notFound")) }
        return value
    }

    func writable(_ key: String, on element: AXUIElement) throws -> Bool {
        var result = DarwinBoolean(false)
        try check(AXUIElementIsAttributeSettable(element, key as CFString, &result))
        return result.boolValue
    }

    func write(_ value: AXValue, for key: String, on element: AXUIElement) throws {
        try check(AXUIElementSetAttributeValue(element, key as CFString, value))
    }

    func makeCloseProbe(for element: AXUIElement) -> @Sendable () -> AXError {
        let probe = CloseProbe(element)
        activeProbe = probe
        return { probe.status() }
    }

    private func check(_ result: AXError) throws {
        switch result {
        case .success: return
        case .apiDisabled: throw axPermissionNotice
        case .invalidUIElement: throw axClosedNotice
        case .cannotComplete: throw Notice(localized("window.timeout"))
        case .noValue: throw Notice(localized("window.noInfo"))
        case .attributeUnsupported, .notImplemented:
            throw Notice(localized("window.unsupported"))
        default: throw Notice(localized("window.refused"))
        }
    }
}
