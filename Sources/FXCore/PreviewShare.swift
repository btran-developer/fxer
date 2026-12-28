import Foundation

/// How wide the preview is. Whoever drags its edge chooses a share, because one width can't be right for half a screen and for all of it.
public enum PreviewShare {
    /// Beside the list. Small enough for both in half of a screen 1,440 points wide, with the gaps that macOS can leave around tiled windows.
    public static let least: CGFloat = 264, leastForList: CGFloat = 380

    public static func share(of width: CGFloat, in total: CGFloat) -> Double? { total > 0 && width > 0 ? Double(min(1, width / total)) : nil }

    /// - Parameter chosen: nil until somebody dragged the edge.
    public static func besideList(_ chosen: Double?, in total: CGFloat) -> CGFloat {
        guard let chosen else { return min(max(300, total * 0.38), 720) }
        return max(least, min(total * CGFloat(chosen), total - leastForList))
    }

    /// `ColumnLayout` then sees to it that the columns keep their room.
    public static func besideColumns(_ chosen: Double?, in total: CGFloat) -> CGFloat {
        chosen.map { max(ColumnLayout.previewLimit, total * CGFloat($0)) } ?? ColumnLayout.previewWidth(in: total)
    }
}
