import CoreGraphics
import Foundation

extension CGRect {
    var validWindowFrame: Bool {
        origin.x.isFinite && origin.y.isFinite && size.width > 0 && size.height > 0
            && maxX.isFinite && maxY.isFinite && !isInfinite
    }

    func matchesWindowFrame(_ other: CGRect) -> Bool {
        abs(origin.x - other.origin.x) <= 1 && abs(origin.y - other.origin.y) <= 1
            && abs(width - other.width) <= 1 && abs(height - other.height) <= 1
    }
}

enum Geometry {
    static func display(for frame: CGRect, in displays: [Display]) -> Display? {
        guard frame.validWindowFrame else { return nil }
        let center = CGPoint(x: frame.midX, y: frame.midY)
        let candidates = displays.compactMap { display -> (display: Display, area: CGFloat)? in
            let visible = display.frame.intersection(frame)
            guard !visible.isEmpty, display.usable.validWindowFrame else { return nil }
            return (display, visible.width * visible.height)
        }
        return candidates.max { lhs, rhs in
            if lhs.area != rhs.area { return lhs.area < rhs.area }
            let a = lhs.display, b = rhs.display
            if a.frame.contains(center) != b.frame.contains(center) {
                return b.frame.contains(center)
            }
            if a.primary != b.primary { return b.primary }
            return a.id > b.id
        }?.display
    }

    static func relativeFrame(of window: Target) -> CGRect {
        let area = window.display.usable
        return CGRect(x: (window.frame.minX - area.minX) / area.width,
                      y: (window.frame.minY - area.minY) / area.height,
                      width: window.frame.width / area.width, height: window.frame.height / area.height)
    }

    static func relativeRegion(for action: Action) -> CGRect? {
        switch action {
        case .left:        return CGRect(x: 0, y: 0, width: 0.5, height: 1)
        case .right:       return CGRect(x: 0.5, y: 0, width: 0.5, height: 1)
        case .top:         return CGRect(x: 0, y: 0, width: 1, height: 0.5)
        case .bottom:      return CGRect(x: 0, y: 0.5, width: 1, height: 0.5)
        case .topLeft:     return CGRect(x: 0, y: 0, width: 0.5, height: 0.5)
        case .topRight:    return CGRect(x: 0.5, y: 0, width: 0.5, height: 0.5)
        case .bottomLeft:  return CGRect(x: 0, y: 0.5, width: 0.5, height: 0.5)
        case .bottomRight: return CGRect(x: 0.5, y: 0.5, width: 0.5, height: 0.5)
        case .firstThird:  return CGRect(x: 0, y: 0, width: 1.0 / 3, height: 1)
        case .middleThird: return CGRect(x: 1.0 / 3, y: 0, width: 1.0 / 3, height: 1)
        case .lastThird:   return CGRect(x: 2.0 / 3, y: 0, width: 1.0 / 3, height: 1)
        case .preset(let rect): return rect
        case .fill: return CGRect(x: 0, y: 0, width: 1, height: 1)
        case .center, .restore: return nil
        }
    }

    static func directionalAction(for frame: CGRect, in window: Target) -> Action? {
        let directions: [Action] = [.left, .right, .top, .bottom, .topLeft, .topRight, .bottomLeft, .bottomRight]
        return directions.first { action in
            guard let region = try? destination(for: action, from: window) else { return false }
            return frame.matchesWindowFrame(region)
        }
    }

    static func destination(for action: Action, from window: Target) throws -> CGRect {
        let area = window.display.usable
        if action == .center {
            return CGRect(x: area.minX + ((area.width - window.frame.width) / 2).rounded(),
                          y: area.minY + ((area.height - window.frame.height) / 2).rounded(),
                          width: window.frame.width, height: window.frame.height)
        }
        guard let ratio = relativeRegion(for: action), ratio.validWindowFrame else {
            throw Notice(localized("preset.invalid"))
        }
        // Round shared edges once, so neighboring regions meet even on odd-sized screens.
        let left = (ratio.minX * area.width).rounded()
        let top = (ratio.minY * area.height).rounded()
        return CGRect(x: area.minX + left, y: area.minY + top,
                      width: (ratio.maxX * area.width).rounded() - left,
                      height: (ratio.maxY * area.height).rounded() - top)
    }
}
