import AppKit

/// Which letter begins the row at the top, and how far that row is scrolled out.
struct TextPlace: Equatable { let letter: Int, inside: CGFloat }

extension NSTextView {
    /// Nil at the very top, and while nobody sees it.
    var place: TextPlace? {
        guard !isHiddenOrHasHiddenAncestor, let top = enclosingScrollView?.contentView.bounds.minY, top > 0, let layoutManager, let textContainer, layoutManager.numberOfGlyphs > 0 else { return nil }
        let origin = textContainerOrigin.y, glyph = layoutManager.glyphIndex(for: NSPoint(x: 0, y: top - origin), in: textContainer)
        var row = NSRange()
        let frame = layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: &row)
        return TextPlace(letter: layoutManager.characterIndexForGlyph(at: row.location), inside: (top - origin - frame.minY).rounded())
    }

    func go(to place: TextPlace) {
        guard let layoutManager, let scroll = enclosingScrollView, place.letter < textStorage?.length ?? 0 else { return }
        let row = layoutManager.lineFragmentRect(forGlyphAt: layoutManager.glyphIndexForCharacter(at: place.letter), effectiveRange: nil)
        scroll.contentView.scroll(to: NSPoint(x: scroll.contentView.bounds.minX, y: max(0, row.minY + textContainerOrigin.y + place.inside)))
        scroll.reflectScrolledClipView(scroll.contentView)
    }
}
