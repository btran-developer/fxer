import AppKit

/// In the toolbar, as wide as it takes for Back and Forward to begin where the sheet does. AppKit's own item for this draws a line on the sky
/// as soon as there are tabs, and in full screen, and nothing turns that off.
///
/// Where it crosses the sidebar's divider it can be dragged, like the divider below it.
final class PlacesGap: NSView, Dividing {
    private weak var splitView: NSSplitView?
    private var width: CGFloat = 1

    init(_ splitView: NSSplitView) {
        self.splitView = splitView
        super.init(frame: NSRect(x: 0, y: 0, width: 1, height: 36))
        setContentHuggingPriority(.required, for: .horizontal)
        setContentCompressionResistancePriority(.required, for: .horizontal)
        setAccessibilityElement(false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: NSSize { NSSize(width: width, height: 36) }

    /// Where the divider is in the window, or nil while the sidebar is hidden.
    private var divider: CGFloat? {
        guard let splitView, let side = splitView.arrangedSubviews.first, !splitView.isSubviewCollapsed(side) else { return nil }
        return splitView.convert(NSPoint(x: side.frame.maxX, y: 0), to: nil).x + splitView.dividerThickness / 2
    }

    /// What is on the left of it doesn't depend on its width. In full screen the toolbar is another window, which begins at the same left edge.
    func follow() {
        guard window != nil, let place = superview else { return }
        // AppKit leaves some room at both sides of what an item shows.
        let sides = max(0, place.bounds.width - frame.width), start = place.convert(place.bounds, to: nil).minX
        let wanted = max(1, (divider ?? 0) + Theme.dividerGrip + 0.5 - start - (sides > 0 && sides < 20 ? sides : 8))
        guard abs(width - wanted) > 0.25 else { return }
        width = wanted
        // Not at once: this is often heard of during layout, and AppKit then goes on with the old width.
        RunLoop.main.perform(inModes: [.common]) { MainActor.assumeIsolated { self.invalidateIntrinsicContentSize() } }
    }

    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); follow() }
    override func layout() { super.layout(); follow() }

    /// Only the grip. The rest moves the window, as everywhere on the sky. A little of the grip is beside this view, still in its item.
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let superview, let divider else { return nil }
        let x = superview.convert(point, to: nil).x
        return x >= divider - Theme.dividerGrip - 0.5 && x < divider + Theme.dividerGrip + 0.5 ? self : nil
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    override func mouseDown(with event: NSEvent) { splitView?.mouseDown(with: event) }
}
