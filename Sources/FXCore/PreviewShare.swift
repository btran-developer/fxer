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

    /// In the focused layout, where the code has all the rest: how wide the list of files is, and how narrow or wide somebody can drag it.
    /// Wide enough for “Not Committed 5” and “To Review” beside each other in the switch above it, with the × (`ChangesBar.placeNarrow`).
    public static let usualFocusedList: CGFloat = 264, focusedLists: ClosedRange<CGFloat> = 180...420
    /// What the code has before the list gets its full width.
    static let leastForCode: CGFloat = 440

    /// - Parameter chosen: a width somebody dragged it to.
    public static func focusedList(_ chosen: CGFloat?, in total: CGFloat) -> CGFloat {
        let wanted = min(max(chosen ?? usualFocusedList, focusedLists.lowerBound), focusedLists.upperBound)
        return max(focusedLists.lowerBound, min(wanted, total - leastForCode))
    }

    /// `ColumnLayout` then sees to it that the columns keep their room.
    public static func besideColumns(_ chosen: Double?, in total: CGFloat) -> CGFloat {
        chosen.map { max(ColumnLayout.previewLimit, total * CGFloat($0)) } ?? ColumnLayout.previewWidth(in: total)
    }
}
