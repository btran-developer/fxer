import Foundation

/// Fits columns and the preview into one width, so that nothing ever scrolls sideways.
///
/// The column in use, the one after it and the preview matter most. Those before give way, the farthest first:
/// they get narrower, then become slim strips, and when even those don't fit, the farthest strips go.
public struct ColumnLayout: Equatable, Sendable {
    public static let strip: CGFloat = 30
    /// Narrower than this, names can't be read, and a strip says more.
    public static let narrowest: CGFloat = 110
    /// A column that somebody came through gives up here already, because next to its signs a few letters are left of each name.
    static let readable: CGFloat = 150
    /// What the column in use keeps for as long as possible.
    public static let comfortable: CGFloat = 180
    public static let previewLimit: CGFloat = 240

    /// 0 is left out, `strip` is a strip.
    public var columns: [CGFloat]
    public var preview: CGFloat

    /// What the preview gets until somebody drags its edge.
    public static func previewWidth(in total: CGFloat) -> CGFloat { min(max(total * 0.42, 300), 620) }

    /// - Parameters:
    ///   - wanted: how wide each column would like to be.
    ///   - active: the column in use.
    ///   - preview: how wide the preview should be at least, or nil for none.
    public init(_ wanted: [CGFloat], active: Int, preview: CGFloat?, total: CGFloat) {
        var widths = wanted
        let panel = preview.map { min(max($0, Self.previewLimit), max(Self.previewLimit, total - 160)) } ?? 0
        var excess = widths.reduce(0, +) + panel - total
        let first = min(max(active, 0), max(0, widths.count - 1))
        for index in 0..<first where excess > 0 {
            let spare = widths[index] - Self.readable
            if excess <= spare { widths[index] -= excess; excess = 0 } else { excess -= widths[index] - Self.strip; widths[index] = Self.strip }
        }
        func shrink(_ index: Int, to least: CGFloat) {
            guard excess > 0, widths.indices.contains(index), widths[index] > least else { return }
            let cut = min(excess, widths[index] - least)
            widths[index] -= cut
            excess -= cut
        }
        shrink(first + 1, to: Self.comfortable)
        shrink(first, to: Self.comfortable)
        // One strip stays as the way back.
        for index in 0..<max(0, first - 1) where excess > 0 { excess -= widths[index]; widths[index] = 0 }
        shrink(first + 1, to: Self.narrowest)
        shrink(first, to: Self.narrowest)
        columns = widths
        // Whatever is left over is for reading, and what is missing it has to do without.
        self.preview = preview == nil ? 0 : max(0, total - widths.reduce(0, +))
    }
}
