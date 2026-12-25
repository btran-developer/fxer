import CoreGraphics

/// Where the tiles of the icon view go: as many as fit side by side, with the room that is left shared out between them.
public struct IconLayout: Sendable, Equatable {
    /// What the size can be, from small to large.
    public static let sizes: ClosedRange<Double> = 48...256
    public static let usual = 80.0
    static let steps: [Double] = [48, 64, 80, 104, 136, 176, 216, 256]

    /// The next size up or down, or nil at the end.
    public static func size(after size: Double, larger: Bool) -> Double? {
        larger ? steps.first { $0 > size + 0.5 } : steps.last { $0 < size - 0.5 }
    }

    public let count: Int
    public let perRow: Int
    public let tile: CGSize
    private let left: CGFloat, step: CGFloat, top: CGFloat, rowGap: CGFloat

    public init(count: Int, tile: CGSize, width: CGFloat, margin: CGFloat = 12, gap: CGFloat = 6, rowGap: CGFloat = 8) {
        self.count = count
        self.tile = tile
        self.rowGap = rowGap
        top = margin
        let room = max(tile.width, width - 2 * margin)
        perRow = max(1, Int((room + gap) / (tile.width + gap)))
        // Folders with a few files keep them together on the left, as others do.
        let spare = max(0, room - CGFloat(perRow) * tile.width)
        step = tile.width + spare / CGFloat(perRow)
        left = margin + spare / CGFloat(perRow) / 2
    }

    public var rowCount: Int { (count + perRow - 1) / perRow }
    public var height: CGFloat { count == 0 ? 0 : 2 * top + CGFloat(rowCount) * (tile.height + rowGap) - rowGap }

    public func frame(_ index: Int) -> CGRect {
        CGRect(origin: CGPoint(x: (left + CGFloat(index % perRow) * step).rounded(), y: top + CGFloat(index / perRow) * (tile.height + rowGap)), size: tile)
    }

    /// Everything that touches `area`, and whatever else is in those rows.
    public func indexes(in area: CGRect) -> Range<Int> {
        guard count > 0, area.maxY > 0 else { return 0..<0 }
        let height = tile.height + rowGap
        let first = max(0, Int((area.minY - top) / height)), last = max(0, Int((area.maxY - top) / height))
        let start = min(count, first * perRow)
        return start..<max(start, min(count, (last + 1) * perRow))
    }
}
