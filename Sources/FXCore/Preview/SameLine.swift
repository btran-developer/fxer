/// Finds a line of a text again after the text has changed, so that whoever reads it keeps it in front of them.
public enum SameLine {
    /// How many lines on each side say which of several equal lines is meant, such as a brace.
    static let around = 12
    /// How many of the lines below may stand in for one that is gone.
    static let below = 20

    /// - Parameter line: counted from 0.
    /// - Returns: where that line is now. When it is gone, where the first one below it says that it would be. Else the same number, which can be more than there are.
    public static func find(_ line: Int, of old: String, in new: String) -> Int {
        let old = lines(old), new = lines(new)
        guard old.indices.contains(line) else { return line }
        for step in 0...below where line + step < old.count {
            if let found = nearest(line + step, old, new) { return max(0, found - step) }
        }
        return line
    }

    private static func lines(_ text: String) -> [ArraySlice<UInt8>] { Array(text.utf8).split(separator: 10, omittingEmptySubsequences: false) }

    /// The equal line with the most equal lines around it, and of those the one that moved the least.
    private static func nearest(_ line: Int, _ old: [ArraySlice<UInt8>], _ new: [ArraySlice<UInt8>]) -> Int? {
        var best: (row: Int, score: Int)?
        for row in new.indices where new[row] == old[line] {
            var score = 0
            for way in [-1, 1] {
                var step = way
                while abs(step) <= around, old.indices.contains(line + step), new.indices.contains(row + step), old[line + step] == new[row + step] { step += way }
                score += abs(step) - 1
            }
            if best.map({ score > $0.score || score == $0.score && abs(row - line) < abs($0.row - line) }) != false { best = (row, score) }
        }
        return best?.row
    }
}
