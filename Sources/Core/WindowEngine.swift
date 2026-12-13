import CoreGraphics
import Foundation

@MainActor
final class WindowEngine {
    private struct Record {
        let window: Target
        let displays: [Display]

        func frameForRestore(on display: Display, among current: [Display]) throws -> CGRect {
            // A window can straddle displays. Every previously usable portion must remain available.
            guard window.display.id == display.id, displays.allSatisfy({ old in
                let portion = old.usable.intersection(window.frame)
                return portion.isEmpty || current.contains { $0.id == old.id && $0.usable.contains(portion) }
            }) else {
                throw Notice(localized("restore.display"))
            }
            return window.frame
        }
    }

    private let access: WindowAccess
    private var history: [UUID: Record] = [:]

    init(access: WindowAccess) {
        self.access = access
    }

    nonisolated static func iconRegion(for action: Action) -> CGRect? {
        Geometry.relativeRegion(for: action)
    }

    func capture() throws -> Target {
        try current().window
    }

    func relativeFrame(for target: Target) throws -> CGRect {
        try Geometry.relativeFrame(of: current(matching: target).window)
    }

    func forget(_ id: UUID) {
        history[id] = nil
    }

    private func current(matching target: Target? = nil) throws -> Record {
        let id = try access.focusedID()
        if let target, id != target.id {
            throw Notice(localized("window.changed"))
        }
        let frame = try access.frame(of: id)
        let displays = access.displays
        guard let display = Geometry.display(for: frame, in: displays) else {
            throw Notice(localized("display.missing"))
        }
        if let target, display.id != target.display.id {
            throw Notice(localized("display.changed"))
        }
        return Record(window: Target(id: id, frame: frame, display: display), displays: displays)
    }

    @discardableResult
    func apply(_ action: Action, to target: Target) throws -> Action? {
        let before = try current(matching: target)
        let window = before.window
        let destination: CGRect
        if action == .restore {
            guard let record = history[target.id] else { throw Notice(localized("restore.empty")) }
            destination = try record.frameForRestore(on: window.display, among: before.displays)
        } else {
            destination = try Geometry.destination(for: action, from: window)
        }
        guard Geometry.display(for: destination, in: before.displays)?.id == window.display.id else {
            throw Notice(localized("display.outside"))
        }
        let actual = destination == window.frame ? window.frame : try writeAndVerify(destination, for: window)
        if actual != window.frame {
            history[target.id] = action == .restore ? nil : before
        }
        return action == .restore ? Geometry.directionalAction(for: actual, in: window) : action
    }

    private func writeAndVerify(_ destination: CGRect, for window: Target) throws -> CGRect {
        // AX may change one attribute even when writing the other throws.
        var failure: Error?
        do {
            try access.setFrame(destination, of: window.id)
        } catch {
            failure = error
        }
        let measured: CGRect?
        do {
            measured = try access.frame(of: window.id)
        } catch {
            failure = failure ?? error
            measured = nil
        }
        if failure == nil, let measured, measured.matchesWindowFrame(destination) {
            return measured
        }

        let reason = failure?.localizedDescription
            ?? localized("window.rejected")
        guard measured != window.frame else { throw Notice(reason) }

        // Attempt rollback exactly once. The readback decides whether it worked.
        try? access.setFrame(window.frame, of: window.id)
        guard let actual = try? access.frame(of: window.id), actual.validWindowFrame else {
            throw Notice(localized("restore.unknown", reason))
        }
        if actual.matchesWindowFrame(window.frame) {
            throw Notice(localized("restore.success", reason))
        }
        let status = localized("restore.frame", actual.minX, actual.minY, actual.width, actual.height)
        throw Notice(localized("restore.failed", reason, status))
    }
}
