import Foundation

/// Puts buttons side by side, and on another line where there is no more room. None is ever squeezed, unless it is wider than the whole line.
public enum ButtonLines {
    /// - Returns: a place for each, counted from the top left.
    public static func place(_ widths: [CGFloat], height: CGFloat, gap: CGFloat, in total: CGFloat) -> [CGRect] {
        var x: CGFloat = 0, y: CGFloat = 0
        return widths.map { wanted in
            let width = min(wanted, max(total, 0))
            // A hundredth to spare: sums that fit exactly can miss by the last digit.
            if x > 0, x + width > total + 0.01 { (x, y) = (0, y + height + gap) }
            defer { x += width + gap }
            return CGRect(x: x, y: y, width: width, height: height)
        }
    }
}
