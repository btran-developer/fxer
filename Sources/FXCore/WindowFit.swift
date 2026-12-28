import CoreGraphics

/// The size and place of a window that is as high as what is in it, on a screen that may have less room.
public enum WindowFit {
    /// Lower than this, a window is no use on any screen.
    public static let least: CGFloat = 240

    /// How high the content may be: all of it where it fits, and otherwise what the screen leaves below the title bar.
    public static func height(of content: CGFloat, below titleBar: CGFloat, in room: CGFloat) -> CGFloat {
        min(content, max(least, (room - titleBar).rounded(.down)))
    }

    /// Moved only as far as needed. As on the screen, y grows upwards. The title bar matters most: without it, the window can't be moved.
    public static func place(_ frame: CGRect, in room: CGRect) -> CGRect {
        var frame = frame
        frame.origin.y = min(max(frame.minY, room.minY), room.maxY - frame.height)
        return frame
    }
}
