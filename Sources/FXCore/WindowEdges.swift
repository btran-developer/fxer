import CoreGraphics

/// Where a window can be taken to resize it, and what its frame becomes. As on the screen, y grows upwards.
public struct WindowEdges: OptionSet, Sendable, Hashable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }

    public static let left = WindowEdges(rawValue: 1), right = WindowEdges(rawValue: 2), bottom = WindowEdges(rawValue: 4), top = WindowEdges(rawValue: 8)

    /// - Parameters:
    ///   - side: how far a side reaches inwards.
    ///   - corner: how far a corner reaches along both sides. The lower ones fill that square, as rounding cuts off its outer part.
    ///     The upper ones keep to the sides, because the toolbar's buttons are next to them.
    public static func at(_ point: CGPoint, in size: CGSize, side: CGFloat, corner: CGFloat) -> WindowEdges {
        guard point.x >= 0, point.y >= 0, point.x <= size.width, point.y <= size.height else { return [] }
        func near(_ reach: CGFloat) -> WindowEdges {
            var edges: WindowEdges = []
            if point.x < reach { edges.insert(.left) } else if point.x > size.width - reach { edges.insert(.right) }
            if point.y < reach { edges.insert(.bottom) } else if point.y > size.height - reach { edges.insert(.top) }
            return edges
        }
        let sides = near(side), corners = near(corner)
        guard corners.isCorner else { return sides }
        return corners.contains(.bottom) || !sides.isEmpty ? corners : []
    }

    public var isCorner: Bool { !isDisjoint(with: [.left, .right]) && !isDisjoint(with: [.bottom, .top]) }

    /// The frame after the pointer went that far. The opposite sides stay where they are, unless `fromCentre`.
    /// - Parameter ceiling: the top may not go above it, so that the title bar never ends up below the menu bar.
    public func resize(_ start: CGRect, by moved: CGVector, min least: CGSize, max most: CGSize, ceiling: CGFloat, fromCentre: Bool = false) -> CGRect {
        let times: CGFloat = fromCentre ? 2 : 1
        var width = start.width + times * (contains(.right) ? moved.dx : contains(.left) ? -moved.dx : 0)
        var height = start.height + times * (contains(.top) ? moved.dy : contains(.bottom) ? -moved.dy : 0)
        width = Swift.max(least.width, Swift.min(most.width, width)).rounded()
        height = Swift.max(least.height, Swift.min(most.height, height)).rounded()
        var frame = CGRect(x: start.minX, y: start.minY, width: width, height: height)
        if fromCentre, !isDisjoint(with: [.left, .right]) { frame.origin.x = (start.midX - width / 2).rounded() } else if contains(.left) { frame.origin.x = start.maxX - width }
        if fromCentre, !isDisjoint(with: [.bottom, .top]) { frame.origin.y = (start.midY - height / 2).rounded() } else if contains(.bottom) { frame.origin.y = start.maxY - height }
        if height > start.height, frame.maxY > ceiling, start.maxY <= ceiling { frame.size.height = Swift.max(least.height, ceiling - frame.minY) }
        return frame
    }

    /// Out to the edge of the screen on these sides, as a double click does.
    public func stretch(_ frame: CGRect, to area: CGRect) -> CGRect {
        let left = contains(.left) ? Swift.min(frame.minX, area.minX) : frame.minX, right = contains(.right) ? Swift.max(frame.maxX, area.maxX) : frame.maxX
        let bottom = contains(.bottom) ? Swift.min(frame.minY, area.minY) : frame.minY, top = contains(.top) ? Swift.max(frame.maxY, area.maxY) : frame.maxY
        return CGRect(x: left, y: bottom, width: right - left, height: top - bottom)
    }
}
