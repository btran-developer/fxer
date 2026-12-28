import AppKit

/// Something with a line that can be dragged. Where a click would reach it, and nowhere else, `EdgeResizer` shows the arrows.
protocol Dividing: NSView {}

/// AppKit's split view with a wider grip, and without AppKit's pointer. Dragging, the smallest and largest widths, hiding a side and
/// VoiceOver's splitter stay AppKit's.
///
/// AppKit asks for the arrows by a cursor rectangle, and after a drag nobody took them away again: the pointer kept them over the
/// rows, where a press takes a file.
class GripSplitView: NSSplitView, Dividing {
    /// Somebody moved a divider. AppKit's notification can't tell that from a window that changed its size.
    var onDrag: (() -> Void)?
    /// A double click on a divider, where that puts back the usual width.
    var onFit: (() -> Void)?

    override func resetCursorRects() {}

    /// AppKit follows the mouse in there, until it is let go.
    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2, let onFit { return onFit() }
        let before = arrangedSubviews.map(\.frame.width)
        super.mouseDown(with: event)
        if arrangedSubviews.map(\.frame.width) != before { onDrag?() }
    }

    /// As soon as the arrows show, a press resizes, also in a window behind the one in use.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        guard hit === self, let superview else { return hit }
        // A scroll bar keeps all but what AppKit takes from it anyway.
        let place = convert(point, from: superview)
        guard !isOnLine(place, within: Theme.dividerGripOverScroller) else { return hit }
        let below = arrangedSubviews.lazy.compactMap { $0.isHidden ? nil : $0.hitTest(place) }.first
        return below is NSScroller ? below : hit
    }

    private func isOnLine(_ place: NSPoint, within reach: CGFloat) -> Bool {
        arrangedSubviews.dropLast().contains { place.x >= $0.frame.maxX - reach && place.x < $0.frame.maxX + dividerThickness + reach }
    }
}

/// Text that begins at a divider. It has a tracking area of its own, which would put the text pointer over the grip, so it stays clear
/// of it: its scroll view begins `clearance` further in, and the letters stay where they were.
class ClearingTextView: NSTextView {
    /// Even, because AppKit rounds where the text begins, and half of it is taken from each side.
    static let clearance = Theme.dividerGrip + 2

    /// - Parameter wanted: the room on each side, from the divider on.
    func setRoom(_ wanted: NSSize) {
        // What the scroll view lost is taken from both sides, because a text view knows only one number for them.
        let inset = NSSize(width: wanted.width - Self.clearance / 2, height: wanted.height)
        if textContainerInset != inset { textContainerInset = inset }
        isClearing = true
    }

    private var isClearing = false
    override var textContainerOrigin: NSPoint {
        let usual = super.textContainerOrigin
        return isClearing ? NSPoint(x: usual.x - Self.clearance / 2, y: usual.y) : usual
    }
}

/// Both use it as their own: a split view's controller is its delegate.
class GripSplitViewController: NSSplitViewController {
    init(_ view: GripSplitView = GripSplitView()) {
        super.init(nibName: nil, bundle: nil)
        splitView = view
        view.isVertical = true
        view.dividerStyle = .thin
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func splitView(_ splitView: NSSplitView, effectiveRect proposed: NSRect, forDrawnRect drawn: NSRect, ofDividerAt index: Int) -> NSRect {
        guard drawn.height > 0, !splitView.isSubviewCollapsed(splitView.arrangedSubviews[index]) else { return proposed }
        // Beside AppKit's own kind of sidebar the line has a place, but no width.
        return NSRect(x: drawn.minX, y: drawn.minY, width: max(drawn.width, splitView.dividerThickness), height: drawn.height).insetBy(dx: -Theme.dividerGrip, dy: 0)
    }
}
