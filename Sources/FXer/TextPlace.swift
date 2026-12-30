import AppKit
import FXCore

/// Which letter begins the row at the top, and how far that row is scrolled out.
struct TextPlace: Equatable { let letter: Int, inside: CGFloat }

extension NSTextView {
    /// Nil at the very top, and while nobody sees it.
    var place: TextPlace? {
        guard !isHiddenOrHasHiddenAncestor, let top = enclosingScrollView?.contentView.bounds.minY, top > 0, let layoutManager, let textContainer, layoutManager.numberOfGlyphs > 0 else { return nil }
        // Else macOS guesses, as in `CodeView.rows`.
        let origin = textContainerOrigin.y
        layoutManager.ensureLayout(forBoundingRect: NSRect(x: 0, y: top - origin, width: bounds.width, height: 1), in: textContainer)
        let glyph = layoutManager.glyphIndex(for: NSPoint(x: 0, y: top - origin), in: textContainer)
        var row = NSRange()
        let frame = layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: &row)
        return TextPlace(letter: layoutManager.characterIndexForGlyph(at: row.location), inside: (top - origin - frame.minY).rounded())
    }

    /// The text as it is now. `string` can be the storage's own, which changes with it: read after new text came, it is a mixture of both.
    var ownText: String {
        var text = string
        text.makeContiguousUTF8()
        return text
    }

    var isLaidOut: Bool { (layoutManager?.firstUnlaidCharacterIndex() ?? 0) >= textStorage?.length ?? 0 }

    /// All of it at once. Asked for a part of a long text, macOS measures everything again after each line, which can take half a minute.
    func layOut() {
        guard !isLaidOut, let layoutManager, let textContainer else { return }
        layoutManager.ensureLayout(for: textContainer)
        sizeToFit()
    }

    /// For new text in place of the old: the same line stays at the top, also when there is more or less above it now, or the last one if there are fewer.
    /// By itself AppKit keeps only the height, which means another line as long as the lines above are a guess, or less when the text is shorter for a moment.
    func keepPlace(_ change: () -> Void) {
        guard let old = place else { return change() }
        let text = ownText
        change()
        go(to: old, of: text)
    }

    /// To the line that was at `old` in `text`, wherever that is now.
    func go(to old: TextPlace, of text: String) {
        let before = (text as NSString).substring(to: old.letter).utf16
        let line = before.lazy.filter { $0 == 10 }.count, letter = before.reversed().prefix { $0 != 10 }.count
        let new = string as NSString
        var start = 0
        for _ in 0..<SameLine.find(line, of: text, in: string) {
            let next = NSMaxRange(new.lineRange(for: NSRange(location: start, length: 0)))
            if next >= new.length { break }
            start = next
        }
        let length = new.lineRange(for: NSRange(location: start, length: 0)).length
        go(to: TextPlace(letter: start + min(letter, max(0, length - 1)), inside: old.inside))
    }

    func go(to place: TextPlace) {
        guard let layoutManager, let scroll = enclosingScrollView, place.letter < textStorage?.length ?? 0 else { return }
        // Until everything above is laid out, its height is a guess, and what is on show moves when macOS finds out. And below, or the text may
        // still be too short for this place, and AppKit takes it back.
        layOut()
        let row = layoutManager.lineFragmentRect(forGlyphAt: layoutManager.glyphIndexForCharacter(at: place.letter), effectiveRange: nil), clip = scroll.contentView
        let y = min(max(0, row.minY + textContainerOrigin.y + place.inside), max(0, frame.height - clip.bounds.height))
        clip.scroll(to: NSPoint(x: clip.bounds.minX, y: y))
        scroll.reflectScrolledClipView(scroll.contentView)
    }
}
