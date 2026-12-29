import AppKit

/// A chosen file: the colour of deep sky, with light glancing off its end.
final class SelectedRowView: NSTableRowView {
    static let id = NSUserInterfaceItemIdentifier("row")
    /// The palette's text has the keyboard while its list is in use.
    var isAlwaysEmphasized = false

    // Tables keep rows and cells and show them again, maybe since another theme.
    override func viewDidMoveToSuperview() { super.viewDidMoveToSuperview(); if superview != nil { Repainting.returning(self) } }
    override func didAddSubview(_ subview: NSView) { super.didAddSubview(subview); Repainting.returning(subview) }

    override var isEmphasized: Bool {
        get { isAlwaysEmphasized || super.isEmphasized }
        set { super.isEmphasized = newValue }
    }

    /// Most rows are not chosen. Those have nothing to draw, which scrolling notices.
    override var wantsUpdateLayer: Bool { !isSelected && !isTargetForDropOperation }
    override func updateLayer() { layer?.contents = nil }
    /// When a row is used again, AppKit lays this colour over what it draws. The table paints the page itself.
    override var backgroundColor: NSColor {
        get { .clear }
        set { super.backgroundColor = .clear }
    }
    override var isSelected: Bool { didSet { if isSelected != oldValue { needsDisplay = true } } }
    override var isTargetForDropOperation: Bool { didSet { if isTargetForDropOperation != oldValue { needsDisplay = true } } }

    override func drawSelection(in dirtyRect: NSRect) {
        guard selectionHighlightStyle != .none else { return }
        // Columns can be wider than the list. The end of the row is where it can be seen.
        var area = bounds
        if let clip = enclosingScrollView?.contentView { area.size.width = min(area.width, convert(clip.bounds, from: clip).maxX) }
        area = area.insetBy(dx: Theme.rowInset, dy: 0)
        let radius = Theme.rowCorner
        // Rows chosen together form one block.
        let shape = NSBezierPath(roundedRect: area, xRadius: radius, yRadius: radius)
        if isPreviousRowSelected { NSRect(x: area.minX, y: area.minY, width: area.width, height: radius).fill(into: shape) }
        if isNextRowSelected { NSRect(x: area.minX, y: area.maxY - radius, width: area.width, height: radius).fill(into: shape) }
        shape.windingRule = .nonZero
        (isEmphasized ? Theme.accent : Theme.chosen).setFill()
        shape.fill()
        guard isEmphasized else { return }
        NSGraphicsContext.saveGraphicsState()
        shape.addClip()
        Theme.onAccent.withAlphaComponent(0.13).setFill()
        for (x, width) in [(area.maxX - 78, 14), (area.maxX - 54, 5)] as [(CGFloat, CGFloat)] {
            let glint = NSBezierPath()
            glint.move(to: NSPoint(x: x + 16, y: area.minY))
            glint.line(to: NSPoint(x: x + 16 + width, y: area.minY))
            glint.line(to: NSPoint(x: x + width, y: area.maxY))
            glint.line(to: NSPoint(x: x, y: area.maxY))
            glint.close()
            glint.fill()
        }
        NSGraphicsContext.restoreGraphicsState()
    }

    override var interiorBackgroundStyle: NSView.BackgroundStyle { isSelected && isEmphasized ? .emphasized : .normal }

    override var isPreviousRowSelected: Bool { didSet { if isPreviousRowSelected != oldValue { needsDisplay = true } } }
    override var isNextRowSelected: Bool { didSet { if isNextRowSelected != oldValue { needsDisplay = true } } }
}

private extension NSRect {
    func fill(into path: NSBezierPath) { path.appendRect(self) }
}

/// A chosen place, lit from behind.
final class PlaceRowView: NSTableRowView {
    override func drawSelection(in dirtyRect: NSRect) {
        Theme.onSkyPill.setFill()
        NSBezierPath(roundedRect: bounds.insetBy(dx: 9, dy: 0), xRadius: Theme.rowCorner, yRadius: Theme.rowCorner).fill()
    }

    override var interiorBackgroundStyle: NSView.BackgroundStyle { .normal }
}
