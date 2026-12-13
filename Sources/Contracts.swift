import CoreGraphics
import Foundation

// All rectangles are in logical points with an upper-left origin (AX coordinates).
struct Display: Equatable {
    let id: UInt32
    let frame: CGRect
    let usable: CGRect
    let primary: Bool
}

struct Target: Equatable {
    let id: UUID
    let frame: CGRect
    let display: Display
}

enum Action: Equatable {
    case left, right, top, bottom, topLeft, topRight, bottomLeft, bottomRight
    case firstThird, middleThird, lastThird, center, fill, restore
    case preset(CGRect) // relative to Display.usable
}

struct Notice: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

@MainActor protocol WindowAccess: AnyObject {
    var displays: [Display] { get }
    func focusedID() throws -> UUID
    func frame(of id: UUID) throws -> CGRect
    func setFrame(_ frame: CGRect, of id: UUID) throws
}
