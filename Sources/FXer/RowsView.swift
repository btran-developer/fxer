import AppKit

/// One way to show the rows of a folder: a table, or the icons.
///
/// Rows, selection and actions belong to the `Pane`, whatever draws them. So a new way to show the same rows adopts this, and what works on the
/// selected files works there, too. Whoever scrolls, renames or marks rows asks for this and not for the kind of view.
protocol RowsView: NSView {
    var scroll: QuietScrollView { get }
    /// What has the keyboard when the files have it.
    var keyboardView: NSView { get }
    func rect(ofRow row: Int) -> NSRect
    /// The first one that is still seen when the view begins at `y`, or -1.
    func row(below y: CGFloat) -> Int
    /// Marks, sizes and what was cut may have changed.
    func refresh()
    func renaming(ofRow row: Int) -> (any Renaming)?
}

// MARK: Keeping the scroll position

extension RowsView {
    /// The rows from the top of the visible part down, and how far into the first one the view starts.
    func scrollAnchor(in rows: [ListRow]) -> (names: [String], inset: CGFloat)? {
        let top = scroll.contentView.bounds.minY
        // At the very top, stay there, so new files above the first row are seen.
        guard top > topOffset + 1 else { return nil }
        let first = row(below: max(0, top))
        guard first >= 0, first < rows.count else { return nil }
        return (rows[first...].prefix(200).map(\.key), top - rect(ofRow: first).minY)
    }

    func restore(_ anchor: (names: [String], inset: CGFloat)?, in rows: [ListRow]) {
        guard let anchor else { return }
        let wanted = Set(anchor.names)
        var positions: [String: Int] = [:]
        for (index, item) in rows.enumerated() where wanted.contains(item.key) { positions[item.key] = index }
        guard let row = anchor.names.lazy.compactMap({ positions[$0] }).first else { return }
        scrollTo(rect(ofRow: row).minY + anchor.inset)
    }

    /// Where the first row sits just below the toolbar and header, both of which cover the scroll view.
    var topOffset: CGFloat {
        let clip = scroll.contentView
        return clip.constrainBoundsRect(NSRect(origin: NSPoint(x: 0, y: -10_000), size: clip.bounds.size)).minY
    }

    func scrollTo(_ y: CGFloat) {
        let clip = scroll.contentView
        var bounds = clip.bounds
        bounds.origin.y = y
        clip.scroll(to: clip.constrainBoundsRect(bounds).origin)
        scroll.reflectScrolledClipView(clip)
    }
}
