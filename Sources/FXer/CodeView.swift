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
    /// Letters that are laid out in about 20 ms: some 2,000 lines.
    private static let quick = 60_000
    static let font = Theme.code(12)
    let text = CodeTextView(usingTextLayoutManager: false)
    let scroll = QuietScrollView()
    private let gutter = Gutter()
    private var gutterWidth: NSLayoutConstraint!
    /// Lines that were chosen by their numbers, and where they are in `numbers`. Without it a click there does nothing.
    var onLines: ((ClosedRange<Int>, NSRect) -> Void)? { didSet { gutter.updateHint() } }
    /// Said beside the numbers when they take no comments although it is text.
    var whyNotOnLines: String? { didSet { gutter.updateHint() } }
    /// Lines somebody commented on.
    var marked: Set<Int> = [] { didSet { gutter.needsDisplay = true } }
    /// Those whose comment an agent has already.
    var asked: Set<Int> = [] { didSet { gutter.needsDisplay = true } }
    var numbers: NSView { gutter }
    let arrows = DiscardArrows()
    /// Lines that changed together, each with an arrow while they can be discarded.
    private var changes: [ClosedRange<Int>] = []
    private(set) var onDiscard: ((ClosedRange<Int>) -> Void)?
    /// Where each line begins in the text.
    private var starts: [Int] = []
    private(set) var wraps = false
    private var settling: Task<Void, Never>?
    /// The place is being set, and not by somebody who scrolls.
    private var isPlacing = false
    /// The place that belongs at the top after another width, until all is laid out. What is there meanwhile moves with every guess.
    private var meant: TextPlace?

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
        // So a long file opens at once. `layOut` then replaces the guesses.
        text.layoutManager?.allowsNonContiguousLayout = true
        text.setAccessibilityLabel("Preview")
        text.rows = { [weak self] in self?.rows(in: $0) ?? [] }
        scroll.documentView = text
        scroll.automaticallyAdjustsContentInsets = false
        gutter.code = self
        gutter.clipsToBounds = true
        arrows.onPoint = { [weak self] in self?.gutter.pointed = $0 }
        arrows.onPick = { [weak self] in self?.onDiscard?($0) }
        for view in [scroll, gutter, arrows] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        scroll.addSubview(arrows.ground, positioned: .above, relativeTo: scroll.contentView)
        gutterWidth = gutter.widthAnchor.constraint(equalToConstant: 40)
        NSLayoutConstraint.activate([
            gutterWidth,
            gutter.leadingAnchor.constraint(equalTo: leadingAnchor), gutter.topAnchor.constraint(equalTo: topAnchor), gutter.bottomAnchor.constraint(equalTo: bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: gutter.trailingAnchor), scroll.trailingAnchor.constraint(equalTo: trailingAnchor),
            scroll.topAnchor.constraint(equalTo: topAnchor), scroll.bottomAnchor.constraint(equalTo: bottomAnchor),
            arrows.leadingAnchor.constraint(equalTo: scroll.leadingAnchor), arrows.trailingAnchor.constraint(equalTo: trailingAnchor),
            arrows.topAnchor.constraint(equalTo: topAnchor), arrows.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        scroll.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(scrolled(_:)), name: NSView.boundsDidChangeNotification, object: scroll.contentView)
        // With lines that wrap, another width moves every line below.
        text.postsFrameChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(scrolled(_:)), name: NSView.frameDidChangeNotification, object: text)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// Another width wraps lines elsewhere. The line at the top stays there.
    override func layout() {
        let width = scroll.frame.width, isDown = wraps && scroll.contentView.bounds.minY > 0
        let place = isDown ? meant ?? text.place : nil
        isPlacing = true
        super.layout()
        defer {
            isPlacing = false
            placeArrows()
            if !text.isLaidOut { layOutSoon() }
        }
        guard wraps, scroll.frame.width != width else { return }
        guard let place, let manager = text.layoutManager, place.letter < manager.numberOfGlyphs else { return scroll.contentView.scroll(to: .zero) }
        // Usually exactly there at once. In a long text about there, and exactly when all is laid out, or dragging the divider would stutter.
        if text.textStorage?.length ?? 0 <= Self.quick {
            text.layOut()
            return text.go(to: place)
        }
        let row = manager.lineFragmentRect(forGlyphAt: manager.glyphIndexForCharacter(at: place.letter), effectiveRange: nil)
        scroll.contentView.scroll(to: NSPoint(x: 0, y: max(0, row.minY + Self.inset + place.inside)))
        meant = place
    }

    @objc private func scrolled(_ news: Notification) {
        // Another width has its turn once it stays, or dragging the divider would lay out a long file at every step.
        if !isPlacing {
            // The text gets another height by itself, too. Only scrolling means another place.
            if news.name == NSView.boundsDidChangeNotification { meant = nil }
            if scroll.contentView.bounds.minY > 0 { layOut() }
        }
        gutter.needsDisplay = true
        placeArrows()
    }

    /// macOS guesses how high the lines are that nobody has seen yet. In a long file that never comes right by itself: the numbers are beside
    /// other lines than their own, and what is on show moves when the text is written again. So all of it is laid out as soon as somebody scrolls,
    /// or stays for a moment. That takes 20 ms for 2,000 lines.
    private func layOut() {
        settling?.cancel()
        settling = nil
        let place = meant ?? (text.isLaidOut ? nil : text.place)
        meant = nil
        guard place != nil || !text.isLaidOut else { return }
        isPlacing = true
        text.layOut()
        if let place { text.go(to: place) }
        isPlacing = false
        gutter.needsDisplay = true
        placeArrows()
    }

    private func layOutSoon() {
        settling?.cancel()
        settling = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(150))
            if !Task.isCancelled { self?.layOut() }
        }
    }

    private func placeArrows() {
        // Wrapped lines end before the arrows.
        arrows.ground.isHidden = wraps
        if arrows.ground.frame != scroll.contentView.frame { arrows.ground.frame = scroll.contentView.frame }
        guard onDiscard != nil, !changes.isEmpty else { return arrows.show([]) }
        let area = scroll.contentView.bounds, rows = rows(in: area)
        guard let first = rows.first, let last = rows.last else { return arrows.show([]) }
        arrows.show(changes.filter { $0.overlaps(first.line...last.line) }.compactMap { lines in
            let own = rows[max(0, lines.lowerBound - first.line)...min(rows.count - 1, lines.upperBound - first.line)]
            return own.isEmpty ? nil : .init(lines: lines, rows: own.map { .init(top: $0.y - area.minY, bottom: $0.y + $0.height - area.minY, tint: text.lines[$0.line].tint ?? Theme.page) })
        })
    }

    /// What somebody reads. For a moment after another width, a long text shows only a guess of that.
    var place: TextPlace? { meant ?? text.place }

    #if DEBUG || FXER_TOOLS
    /// As it is written beside the line at the top.
    var numberAtTop: String? { rows(in: NSRect(x: 0, y: scroll.contentView.bounds.minY, width: 1, height: 1)).first.flatMap { text.lines.indices.contains($0.line) ? text.lines[$0.line].number : nil } }
    #endif

    /// While one is under way, what is on show is about to be another difference.
    func holdArrows(_ isHeld: Bool) { arrows.isHidden = isHeld }

    /// The lines with selected text. Nil when nothing is selected.
    var selectedLines: ClosedRange<Int>? {
        let range = text.selectedRange()
        guard range.length > 0, !starts.isEmpty else { return nil }
        func line(_ index: Int) -> Int { max(0, (starts.firstIndex { $0 > index } ?? starts.count) - 1) }
        return line(range.location)...line(range.upperBound - 1)
    }

    /// Scrolls there and says where that is in `numbers`.
    func reveal(_ line: Int) -> NSRect {
        if starts.indices.contains(line) { text.scrollRangeToVisible(NSRange(location: starts[line], length: 0)) }
        layoutSubtreeIfNeeded()
        return gutter.place(of: line...line)
    }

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
        // Else macOS guesses, also far off, wherever a new width left the lines to be laid out anew.
        let area = rect.offsetBy(dx: 0, dy: -Self.inset)
        manager.ensureLayout(forBoundingRect: area, in: container)
        let glyphs = manager.glyphRange(forBoundingRect: area, in: container)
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

    /// What somebody read before the file was gone, and where its removed lines were put instead.
    private var beforeGone: (text: String, place: TextPlace, instead: TextPlace?)?

    /// - Parameters:
    ///   - keepsPlace: for the same file with news, which should not jump to its top.
    ///   - isGone: nothing is left of the file, maybe only until another one is in its place. The line that somebody read can be missing in what it shows,
    ///     so when the file is back it counts from before that, unless somebody scrolled.
    ///   - changes: lines that stand together, for `onDiscard`, which gets those whose arrow was clicked.
    func show(_ source: String, spans: [Highlighter.Span], lines: [Line], keepsPlace: Bool, isGone: Bool = false, changes: [ClosedRange<Int>] = [], onDiscard: ((ClosedRange<Int>) -> Void)? = nil) {
        if keepsPlace, meant != nil { layOut() }
        meant = nil
        isPlacing = true
        let old = !keepsPlace ? nil : beforeGone.flatMap { $0.instead == text.place ? ($0.text, $0.place) : nil } ?? text.place.map { (text.ownText, $0) }
        beforeGone = nil
        if let old {
            fill(source, spans, lines, changes, onDiscard)
            text.go(to: old.1, of: old.0)
            if isGone { beforeGone = (old.0, old.1, text.place) }
        } else if keepsPlace { fill(source, spans, lines, changes, onDiscard) } else {
            fill(source, spans, lines, changes, onDiscard)
            scroll.contentView.scroll(to: .zero)
        }
        isPlacing = false
        layOutSoon()
        gutter.needsDisplay = true
        text.needsDisplay = true
        holdArrows(false)
        // From the start, or one of another file that had the same lines would stay where it was.
        arrows.show([])
        placeArrows()
    }

    private func fill(_ source: String, _ spans: [Highlighter.Span], _ lines: [Line], _ changes: [ClosedRange<Int>], _ onDiscard: ((ClosedRange<Int>) -> Void)?) {
        (self.changes, self.onDiscard) = (changes, onDiscard)
        gutter.pointed = nil
        let style = NSMutableParagraphStyle()
        style.minimumLineHeight = Self.lineHeight
        style.maximumLineHeight = Self.lineHeight
        setWrapping(Settings.wrapsCode)
        style.lineBreakMode = wraps ? .byWordWrapping : .byClipping
        // What goes on below is set in a little.
        style.headIndent = wraps ? 16 : 0
        style.tailIndent = wraps && onDiscard != nil ? -Theme.arrowRoom : 0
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
        gutterWidth.constant = gutter.column * (hasOld ? 2 : 1) + (hasOld || lines.contains { $0.sign != nil } ? 20 : 8)
    }

    private final class Gutter: NSView {
        private typealias Bubbles = (comment: NSImage?, add: NSImage?, asked: NSImage?)
        /// Made once for each theme, because nothing says that a symbol asks for its colours again.
        private static var made: [WindowTheme: Bubbles] = [:]
        private static var bubbles: Bubbles {
            let theme = Look.shared.theme
            if let known = made[theme] { return known }
            func symbol(_ name: String, _ colour: NSColor) -> NSImage? { Pictures.symbol(name, size: 11, [colour]) }
            let new = (symbol(Theme.Icon.comment, Theme.accentLine), symbol(Theme.Icon.addComment, Theme.accentLine), symbol(Theme.Icon.askedComment, Theme.secondary))
            made[theme] = new
            return new
        }
        weak var code: CodeView?
        var lines: [Line] = [], hasOld = false, column: CGFloat = 20
        override var isFlipped: Bool { true }
        // In the preview panel, the background moves the window.
        override var mouseDownCanMoveWindow: Bool { false }
        private var hovered: Int? { didSet { if hovered != oldValue { needsDisplay = true } } }
        private var chosen: ClosedRange<Int>? { didSet { needsDisplay = true } }
        private var pressed: Int?
        /// The change whose arrow the pointer is on.
        var pointed: ClosedRange<Int>? { didSet { if pointed != oldValue { needsDisplay = true } } }

        func updateHint() { toolTip = code?.onLines == nil ? code?.whyNotOnLines : "Click a line number to comment for your agent, or drag over several" }

        init() {
            super.init(frame: .zero)
            addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self))
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError() }

        /// Only lines with a number: there are none between two parts of a difference.
        private func line(at event: NSEvent) -> Int? {
            guard let code, code.onLines != nil else { return nil }
            let y = min(max(convert(event.locationInWindow, from: nil).y, 0), bounds.height - 1) + code.scroll.contentView.bounds.minY
            // Asked for this one place, macOS guesses how high the lines above it are, and may answer with another line than the number that is drawn there.
            return code.rows(in: bounds.offsetBy(dx: 0, dy: code.scroll.contentView.bounds.minY)).first { $0.y <= y && y < $0.y + $0.height && lines.indices.contains($0.line) && (lines[$0.line].number ?? lines[$0.line].old) != nil }?.line
        }

        override func mouseMoved(with event: NSEvent) { hovered = line(at: event) }
        override func mouseExited(with event: NSEvent) { hovered = nil }

        override func mouseDown(with event: NSEvent) {
            pressed = line(at: event)
            chosen = pressed.map { $0...$0 }
        }

        override func mouseDragged(with event: NSEvent) {
            if let pressed, let now = line(at: event) { chosen = min(pressed, now)...max(pressed, now) }
        }

        override func mouseUp(with event: NSEvent) {
            defer { pressed = nil; chosen = nil; hovered = nil }
            if let chosen { code?.onLines?(chosen, place(of: chosen)) }
        }

        func place(of lines: ClosedRange<Int>) -> NSRect {
            guard let code else { return bounds }
            let offset = code.scroll.contentView.bounds.minY, rows = code.rows(in: bounds.offsetBy(dx: 0, dy: offset)).filter { lines.contains($0.line) }
            guard let first = rows.first, let last = rows.last else { return NSRect(x: 0, y: bounds.midY, width: bounds.width, height: 1) }
            return NSRect(x: 0, y: first.y - offset, width: bounds.width, height: last.y + last.height - first.y).intersection(bounds)
        }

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
                // A bubble where there is a comment, and where a click would make one. It takes the place of the first number, which would stick out beside it.
                let isMarked = code.marked.contains(row.line), isAsked = code.asked.contains(row.line)
                let bubble = isMarked ? Self.bubbles.comment : isAsked ? Self.bubbles.asked : row.line == hovered ? Self.bubbles.add : nil
                if hasOld, bubble == nil { put(line.old, endingAt: column, attributes) }
                if hasOld || bubble == nil { put(line.number, endingAt: hasOld ? column * 2 : column, attributes) }
                if chosen?.contains(row.line) == true { Theme.accentLine.withAlphaComponent(0.25).setFill(); NSRect(x: 0, y: y, width: bounds.width, height: row.height).fill(using: .sourceOver) }
                if pointed?.contains(row.line) == true { Theme.accentLine.setFill(); NSRect(x: 0, y: y, width: 3, height: row.height).fill() }
                if let bubble {
                    let place = NSRect(x: 3, y: y + (CodeView.lineHeight - bubble.size.height) / 2, width: bubble.size.width, height: bubble.size.height)
                    bubble.draw(in: place, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
                }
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
