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
    static let font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
    let text = CodeTextView(usingTextLayoutManager: false)
    private let scroll = NSScrollView()
    private let gutter = Gutter()
    private var gutterWidth: NSLayoutConstraint!

    init() {
        super.init(frame: .zero)
        text.isEditable = false
        text.isRichText = false
        text.drawsBackground = true
        text.backgroundColor = .textBackgroundColor
        text.textContainerInset = NSSize(width: 6, height: Self.inset)
        text.isHorizontallyResizable = true
        text.isVerticallyResizable = true
        text.autoresizingMask = [.width]
        text.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        text.textContainer?.widthTracksTextView = false
        text.textContainer?.size = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        text.layoutManager?.allowsNonContiguousLayout = true
        text.setAccessibilityLabel("Preview")
        scroll.documentView = text
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.autohidesScrollers = true
        scroll.automaticallyAdjustsContentInsets = false
        gutter.code = self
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
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    @objc private func scrolled() { gutter.needsDisplay = true }

    /// - Parameter keepsPlace: for the same file with news, which should not jump to its top.
    func show(_ source: String, spans: [Highlighter.Span], lines: [Line], keepsPlace: Bool) {
        let style = NSMutableParagraphStyle()
        style.minimumLineHeight = Self.lineHeight
        style.maximumLineHeight = Self.lineHeight
        style.lineBreakMode = .byClipping
        let styled = NSMutableAttributedString(string: source, attributes: [
            .font: Self.font, .foregroundColor: NSColor.labelColor, .paragraphStyle: style, .baselineOffset: 2,
        ])
        styled.beginEditing()
        for span in spans where span.range.upperBound <= styled.length {
            styled.addAttribute(.foregroundColor, value: Self.colour(of: span.kind), range: NSRange(span.range))
        }
        styled.endEditing()
        text.lines = lines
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

    static func colour(of kind: Highlighter.Kind) -> NSColor {
        switch kind {
        case .comment: .secondaryLabelColor
        case .string: ProjectStyle.green
        case .keyword: ProjectStyle.pink
        case .number: ProjectStyle.orange
        case .type: ProjectStyle.teal
        case .key: ProjectStyle.blue
        case .sign: ProjectStyle.purple
        }
    }

    fileprivate static func rows(in rect: NSRect, count: Int) -> Range<Int> {
        let first = max(0, Int((rect.minY - inset) / lineHeight)), last = min(count, Int((rect.maxY - inset) / lineHeight) + 1)
        return first..<max(first, last)
    }

    fileprivate static func top(of row: Int) -> CGFloat { inset + CGFloat(row) * lineHeight }

    private final class Gutter: NSView {
        weak var code: CodeView?
        var lines: [Line] = [], hasOld = false, column: CGFloat = 20
        override var isFlipped: Bool { true }

        override func draw(_ dirtyRect: NSRect) {
            NSColor.textBackgroundColor.setFill()
            bounds.fill()
            guard let code else { return }
            let offset = code.scroll.contentView.bounds.minY
            let attributes: [NSAttributedString.Key: Any] = [.font: NSFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .regular), .foregroundColor: NSColor.secondaryLabelColor]
            for row in CodeView.rows(in: bounds.offsetBy(dx: 0, dy: offset), count: lines.count) {
                let line = lines[row], y = CodeView.top(of: row) - offset
                if let tint = line.tint { tint.setFill(); NSRect(x: 0, y: y, width: bounds.width, height: CodeView.lineHeight).fill() }
                func put(_ text: String?, endingAt x: CGFloat, _ attributes: [NSAttributedString.Key: Any]) {
                    guard let text else { return }
                    let size = text.size(withAttributes: attributes)
                    text.draw(at: NSPoint(x: x - size.width, y: y + (CodeView.lineHeight - size.height) / 2), withAttributes: attributes)
                }
                if hasOld { put(line.old, endingAt: column, attributes) }
                put(line.number, endingAt: hasOld ? column * 2 : column, attributes)
                put(line.sign, endingAt: bounds.width - 4, [.font: NSFont.monospacedSystemFont(ofSize: 12, weight: .bold), .foregroundColor: line.sign == "+" ? ProjectStyle.green : ProjectStyle.red])
            }
        }
    }
}

final class CodeTextView: NSTextView {
    var lines: [CodeView.Line] = []

    override func drawBackground(in rect: NSRect) {
        super.drawBackground(in: rect)
        for row in CodeView.rows(in: rect, count: lines.count) {
            guard let tint = lines[row].tint else { continue }
            tint.setFill()
            NSRect(x: rect.minX, y: CodeView.top(of: row), width: rect.width, height: CodeView.lineHeight).intersection(rect).fill()
        }
    }

    /// So a click in the preview panel lets text be selected and copied.
    override var needsPanelToBecomeKey: Bool { true }
}
