import AppKit
import FXCore

/// Text in lines, with numbers beside it. For source code and for diffs.
final class CodeView: NSView {
    struct Line {
        var old: String?
        var number: String?
        var tint: NSColor?
        /// `+` or `−`, so that colour is not the only cue.
        var sign: String?
    }

    static let lineHeight: CGFloat = 18
    private static let inset: CGFloat = 8
    static let font = Theme.code(12)
    let text = CodeTextView(usingTextLayoutManager: false)
    let scroll = QuietScrollView()
    private let gutter = Gutter()
    private var gutterWidth: NSLayoutConstraint!
    /// Where each line begins in the text.
    private var starts: [Int] = []
    private(set) var wraps = false

    init() {
        super.init(frame: .zero)
        text.isEditable = false
        text.isRichText = false
        text.drawsBackground = true
        text.backgroundColor = Theme.page
        text.textContainerInset = NSSize(width: 6, height: Self.inset)
        text.isHorizontallyResizable = true
        text.isVerticallyResizable = true
        text.autoresizingMask = [.width]
        text.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        text.textContainer?.widthTracksTextView = false
        text.textContainer?.size = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        text.layoutManager?.allowsNonContiguousLayout = true
        text.setAccessibilityLabel("Preview")
        text.rows = { [weak self] in self?.rows(in: $0) ?? [] }
        scroll.documentView = text
        scroll.automaticallyAdjustsContentInsets = false
        gutter.code = self
        gutter.clipsToBounds = true
        for view in [scroll, gutter] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        gutterWidth = gutter.widthAnchor.constraint(equalToConstant: 40)
        NSLayoutConstraint.activate([
            gutterWidth,
            gutter.leadingAnchor.constraint(equalTo: leadingAnchor), gutter.topAnchor.constraint(equalTo: topAnchor), gutter.bottomAnchor.constraint(equalTo: bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: gutter.trailingAnchor), scroll.trailingAnchor.constraint(equalTo: trailingAnchor),
            scroll.topAnchor.constraint(equalTo: topAnchor), scroll.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        scroll.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(scrolled), name: NSView.boundsDidChangeNotification, object: scroll.contentView)
        // With lines that wrap, another width moves every line below.
        text.postsFrameChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(scrolled), name: NSView.frameDidChangeNotification, object: text)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// Another width wraps lines elsewhere. The line at the top stays there.
    override func layout() {
        let width = scroll.frame.width, top = scroll.contentView.bounds.minY
        let first = wraps && top > 0 ? rows(in: NSRect(x: 0, y: top, width: 1, height: 1)).first : nil
        super.layout()
        guard wraps, scroll.frame.width != width else { return }
        let line = first.flatMap { $0.y > 0 && starts.indices.contains($0.line) ? starts[$0.line] : nil } ?? 0
        guard line > 0, let manager = text.layoutManager, line < manager.numberOfGlyphs else { return scroll.contentView.scroll(to: .zero) }
        let place = manager.lineFragmentRect(forGlyphAt: manager.glyphIndexForCharacter(at: line), effectiveRange: nil).minY + Self.inset
        scroll.contentView.scroll(to: NSPoint(x: 0, y: max(0, place + top - (first?.y ?? top))))
    }

    @objc private func scrolled() { gutter.needsDisplay = true }

    private func setWrapping(_ wanted: Bool) {
        guard wanted != wraps || scroll.hasHorizontalScroller == wanted else { return }
        wraps = wanted
        scroll.hasHorizontalScroller = !wanted
        text.isHorizontallyResizable = !wanted
        text.textContainer?.widthTracksTextView = wanted
        let width = scroll.contentSize.width
        text.textContainer?.size = NSSize(width: wanted ? max(10, width - 2 * text.textContainerInset.width) : CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        text.setFrameSize(NSSize(width: width, height: text.frame.height))
    }

    /// The lines that show in a part of the text. One that wraps is several rows high.
    private func rows(in rect: NSRect) -> [(line: Int, y: CGFloat, height: CGFloat)] {
        let count = text.lines.count
        guard wraps, let manager = text.layoutManager, let container = text.textContainer, let length = text.textStorage?.length, length > 0 else {
            let first = max(0, Int((rect.minY - Self.inset) / Self.lineHeight)), last = min(count, Int((rect.maxY - Self.inset) / Self.lineHeight) + 1)
            return (first..<max(first, last)).map { ($0, Self.inset + CGFloat($0) * Self.lineHeight, Self.lineHeight) }
        }
        let glyphs = manager.glyphRange(forBoundingRect: rect.offsetBy(dx: 0, dy: -Self.inset), in: container)
        let first = manager.characterIndexForGlyph(at: glyphs.location)
        // The last line that begins at or before that letter.
        var low = 0, high = starts.count
        while low < high { let middle = (low + high) / 2; if starts[middle] <= first { low = middle + 1 } else { high = middle } }
        var found: [(Int, CGFloat, CGFloat)] = []
        func place(_ index: Int) -> NSRect {
            index < length ? manager.lineFragmentRect(forGlyphAt: manager.glyphIndexForCharacter(at: index), effectiveRange: nil) : manager.extraLineFragmentRect
        }
        for line in max(0, low - 1)..<min(count, starts.count) {
            let top = place(starts[line]).minY + Self.inset
            guard top <= rect.maxY else { break }
            let bottom = place(line + 1 < starts.count ? starts[line + 1] - 1 : max(starts[line], length - 1)).maxY + Self.inset
            found.append((line, top, max(bottom - top, Self.lineHeight)))
        }
        return found
    }

    /// - Parameter keepsPlace: for the same file with news, which should not jump to its top.
    func show(_ source: String, spans: [Highlighter.Span], lines: [Line], keepsPlace: Bool) {
        let style = NSMutableParagraphStyle()
        style.minimumLineHeight = Self.lineHeight
        style.maximumLineHeight = Self.lineHeight
        setWrapping(Settings.wrapsCode)
        style.lineBreakMode = wraps ? .byWordWrapping : .byClipping
        // What goes on below is set in a little.
        style.headIndent = wraps ? 16 : 0
        let styled = NSMutableAttributedString(string: source, attributes: [
            .font: Self.font, .foregroundColor: Theme.text, .paragraphStyle: style, .baselineOffset: 2,
        ])
        styled.beginEditing()
        for span in spans where span.range.upperBound <= styled.length {
            styled.addAttribute(.foregroundColor, value: Theme.colour(of: span.kind), range: NSRange(span.range))
        }
        styled.endEditing()
        text.lines = lines
        starts = [0]
        for (index, unit) in source.utf16.enumerated() where unit == 10 { starts.append(index + 1) }
        gutter.lines = lines
        text.textStorage?.setAttributedString(styled)
        let hasOld = lines.contains { $0.old != nil }
        let digits = max(2, lines.lazy.compactMap { $0.number?.count }.max() ?? 0)
        gutter.hasOld = hasOld
        gutter.column = CGFloat(digits) * 7 + 8
        gutterWidth.constant = gutter.column * (hasOld ? 2 : 1) + (hasOld ? 20 : 8)
        if !keepsPlace { scroll.contentView.scroll(to: .zero) }
        gutter.needsDisplay = true
        text.needsDisplay = true
    }

    private final class Gutter: NSView {
        weak var code: CodeView?
        var lines: [Line] = [], hasOld = false, column: CGFloat = 20
        override var isFlipped: Bool { true }

        override func draw(_ dirtyRect: NSRect) {
            Theme.page.setFill()
            bounds.fill()
            guard let code else { return }
            let offset = code.scroll.contentView.bounds.minY
            let attributes: [NSAttributedString.Key: Any] = [.font: Theme.digits(10.5), .foregroundColor: Theme.secondary]
            for row in code.rows(in: bounds.offsetBy(dx: 0, dy: offset)) where row.line < lines.count {
                let line = lines[row.line], y = row.y - offset
                if let tint = line.tint { tint.setFill(); NSRect(x: 0, y: y, width: bounds.width, height: row.height).fill() }
                func put(_ text: String?, endingAt x: CGFloat, _ attributes: [NSAttributedString.Key: Any]) {
                    guard let text else { return }
                    let size = text.size(withAttributes: attributes)
                    text.draw(at: NSPoint(x: x - size.width, y: y + (CodeView.lineHeight - size.height) / 2), withAttributes: attributes)
                }
                if hasOld { put(line.old, endingAt: column, attributes) }
                put(line.number, endingAt: hasOld ? column * 2 : column, attributes)
                put(line.sign, endingAt: bounds.width - 4, [.font: Theme.code(12, .bold), .foregroundColor: line.sign == "+" ? Theme.green : Theme.red])
            }
        }
    }
}

final class CodeTextView: ClearingTextView {
    var lines: [CodeView.Line] = []
    var rows: ((NSRect) -> [(line: Int, y: CGFloat, height: CGFloat)])?

    override func drawBackground(in rect: NSRect) {
        super.drawBackground(in: rect)
        guard lines.contains(where: { $0.tint != nil }), let rows else { return }
        for row in rows(rect) where row.line < lines.count {
            guard let tint = lines[row.line].tint else { continue }
            tint.setFill()
            NSRect(x: rect.minX, y: row.y, width: rect.width, height: row.height).intersection(rect).fill()
        }
    }

    /// So a click in the preview panel lets text be selected and copied.
    override var needsPanelToBecomeKey: Bool { true }
}
