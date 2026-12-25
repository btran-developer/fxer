import AppKit

/// Something with a line that can be dragged. Where a click would reach it, and nowhere else, `EdgeResizer` shows the arrows.
protocol Dividing: NSView {}

/// AppKit's split view with a wider grip, and without AppKit's pointer. Dragging, the smallest and largest widths, hiding a side and
/// VoiceOver's splitter stay AppKit's.
///
/// AppKit asks for the arrows by a cursor rectangle, and after a drag nobody took them away again: the pointer kept them over the
/// rows, where a press takes a file.
class GripSplitView: NSSplitView, Dividing {
    override func resetCursorRects() {}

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
        drawn.isEmpty ? proposed : drawn.insetBy(dx: -Theme.dividerGrip, dy: 0)
    }
}
