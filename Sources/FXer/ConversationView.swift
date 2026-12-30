import AppKit
import FXCore

/// What a person and an agent said about a comment, one below the other. When that is a lot it scrolls, so that the code stays in view.
///
/// The person's words are plain text. An agent's can have code, lists and bold words, and nothing in them can be clicked or loaded: see `AnswerText`.
final class ConversationView: NSView {
    /// The newest exchange alone, and with all that was said before.
    static let most: (usual: CGFloat, open: CGFloat) = (220, 320)
    /// About two lines. For less than that nobody should have to scroll.
    static let slack: CGFloat = 40
    let scroll = QuietScrollView()
    private let messages = NSStackView()
    private var shown: (earlier: [ReviewComment.Message], newest: [ReviewComment.Message])?
    private var cap: NSLayoutConstraint!
    private var limit = ConversationView.most.usual
    /// The words of each message, for whoever listens to them, and for checks.
    private(set) var spoken: [String] = []
    /// All that is words and not code.
    var labels: [NSTextField] { messages.arrangedSubviews.compactMap { $0 as? NSTextField } }

    init() {
        super.init(frame: .zero)
        messages.orientation = .vertical
        messages.alignment = .leading
        messages.spacing = 6
        messages.setHuggingPriority(.init(490), for: .vertical)
        messages.translatesAutoresizingMaskIntoConstraints = false
        let page = FlippedView()
        page.onHeight = { [weak self] in self?.allow($0) }
        page.translatesAutoresizingMaskIntoConstraints = false
        page.addSubview(messages)
        scroll.drawsBackground = false
        scroll.fadesAtOnce = true
        scroll.automaticallyAdjustsContentInsets = false
        scroll.documentView = page
        scroll.translatesAutoresizingMaskIntoConstraints = false
        addSubview(scroll)
        cap = scroll.heightAnchor.constraint(lessThanOrEqualToConstant: Self.most.usual)
        // As high as what is in it. Anything else that needs the room is stronger, and the window most of all.
        let fits = scroll.heightAnchor.constraint(equalTo: page.heightAnchor)
        fits.priority = .init(480)
        NSLayoutConstraint.activate([
            cap, fits, scroll.topAnchor.constraint(equalTo: topAnchor), scroll.bottomAnchor.constraint(equalTo: bottomAnchor), scroll.leadingAnchor.constraint(equalTo: leadingAnchor), scroll.trailingAnchor.constraint(equalTo: trailingAnchor),
            page.topAnchor.constraint(equalTo: scroll.contentView.topAnchor), page.leadingAnchor.constraint(equalTo: scroll.contentView.leadingAnchor), page.trailingAnchor.constraint(equalTo: scroll.contentView.trailingAnchor),
            messages.topAnchor.constraint(equalTo: page.topAnchor), messages.bottomAnchor.constraint(equalTo: page.bottomAnchor), messages.leadingAnchor.constraint(equalTo: page.leadingAnchor), messages.trailingAnchor.constraint(equalTo: page.trailingAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// - Parameter earlier: none while they are folded.
    func show(_ earlier: [ReviewComment.Message], _ newest: [ReviewComment.Message]) {
        // News about the same words leaves them where somebody has scrolled to.
        if let shown, shown == (earlier, newest) { return }
        shown = (earlier, newest)
        for view in messages.arrangedSubviews { view.removeFromSuperview() }
        for message in earlier { add(message, isEarlier: true) }
        if !earlier.isEmpty {
            let line = LineView()
            fill(line)
            messages.setCustomSpacing(9, after: line)
        }
        for message in newest { add(message, isEarlier: false) }
        spoken = (earlier + newest).map { ($0.isMine ? "You: " : "Your agent: ") + $0.text }
        limit = earlier.isEmpty ? Self.most.usual : Self.most.open
        allow(scroll.documentView?.frame.height ?? 0)
        layoutSubtreeIfNeeded()
        // The newest is what somebody goes on from. By itself it is read from its beginning.
        let page = scroll.documentView?.frame.height ?? 0
        scroll.contentView.scroll(to: NSPoint(x: 0, y: earlier.isEmpty ? 0 : max(0, page - scroll.contentView.bounds.height)))
        scroll.reflectScrolledClipView(scroll.contentView)
    }

    /// How high the words are depends on the width, too.
    private func allow(_ height: CGFloat) {
        let new = height <= limit + Self.slack ? limit + Self.slack : limit
        if cap.constant != new { cap.constant = new }
    }

    private func fill(_ view: NSView) {
        messages.addArrangedSubview(view)
        view.widthAnchor.constraint(equalTo: messages.widthAnchor).isActive = true
    }

    private func add(_ message: ReviewComment.Message, isEarlier: Bool) {
        let colour = isEarlier ? Theme.secondary : Theme.text
        // Whose words these are must be plain: they are not what FXer found.
        let name = NSAttributedString(string: message.isMine ? "You:  " : "Your agent:  ", attributes: [.font: Theme.font(13, .semibold), .foregroundColor: isEarlier ? Theme.secondary : message.isMine ? Theme.text : Theme.accentLine])
        guard !message.isMine else {
            let whole = NSMutableAttributedString(attributedString: name)
            whole.append(NSAttributedString(string: message.text, attributes: [.font: Theme.font(13), .foregroundColor: colour]))
            return fill(label(whole))
        }
        var text = NSMutableAttributedString(attributedString: name), isFirst = true, hasGap = false
        // An empty line is lower than one with words.
        func newLine() {
            text.append(NSAttributedString(string: "\n", attributes: [.font: Theme.font(13)]))
            if hasGap { text.append(NSAttributedString(string: "\n", attributes: [.font: Theme.font(6)])) }
        }
        func close() {
            if text.length > 0 { fill(label(text)) }
            text = NSMutableAttributedString()
        }
        for block in AnswerText.blocks(message.text) {
            switch block {
            case .code(let code, let language):
                close()
                fill(CodeBox(code, language: isEarlier ? .plain : language, colour: colour))
            case .gap:
                hasGap = text.length > 0
                continue
            case .line(let pieces):
                if !isFirst, text.length > 0 { newLine() }
                text.append(Self.styled(pieces, colour))
            case .item(let depth, let marker, let pieces):
                if text.length > 0 { newLine() }
                let style = NSMutableParagraphStyle(), left = CGFloat(depth + 1) * 18
                style.tabStops = [NSTextTab(textAlignment: .right, location: left - 6), NSTextTab(textAlignment: .left, location: left)]
                style.headIndent = left
                let item = NSMutableAttributedString(string: "\t\(marker)\t", attributes: [.font: Theme.font(13), .foregroundColor: Theme.secondary])
                item.append(Self.styled(pieces, colour))
                item.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: item.length))
                text.append(item)
            }
            (isFirst, hasGap) = (false, false)
        }
        close()
    }

    private static func styled(_ pieces: [AnswerText.Piece], _ colour: NSColor) -> NSAttributedString {
        let whole = NSMutableAttributedString()
        for piece in pieces {
            var attributes: [NSAttributedString.Key: Any] = [.font: piece.style == .code ? Theme.code(11.5) : Theme.font(13, piece.style == .bold ? .semibold : .regular), .foregroundColor: colour]
            if piece.style == .code { attributes[.backgroundColor] = Theme.code }
            whole.append(NSAttributedString(string: piece.text, attributes: attributes))
        }
        return whole
    }

    private func label(_ text: NSAttributedString) -> NSTextField {
        let label = NSTextField(wrappingLabelWithString: "")
        label.attributedStringValue = text
        label.isSelectable = false
        // Never what makes the preview wider.
        label.setContentCompressionResistancePriority(.init(200), for: .horizontal)
        return label
    }

    /// Lines as they were written, on a quiet ground. Long ones scroll sideways.
    final class CodeBox: NSView {
        let scroll = QuietScrollView()
        static let corner: CGFloat = 6

        init(_ code: String, language: Language, colour: NSColor) {
            super.init(frame: .zero)
            let style = NSMutableParagraphStyle()
            style.lineBreakMode = .byClipping
            let text = NSMutableAttributedString(string: code, attributes: [.font: Theme.code(11.5), .foregroundColor: colour, .paragraphStyle: style])
            for span in Highlighter.spans(in: code, language: language) where span.range.upperBound <= text.length { text.addAttribute(.foregroundColor, value: Theme.colour(of: span.kind), range: NSRange(span.range)) }
            let label = NSTextField(labelWithAttributedString: text)
            label.maximumNumberOfLines = 0
            label.lineBreakMode = .byClipping
            label.setAccessibilityLabel("Code: " + code)
            let size = text.boundingRect(with: NSSize(width: 100_000, height: 100_000), options: .usesLineFragmentOrigin).size, page = FlippedView(frame: NSRect(x: 0, y: 0, width: ceil(size.width) + 26, height: ceil(size.height) + 14))
            label.frame = NSRect(x: 10, y: 7, width: ceil(size.width) + 6, height: ceil(size.height))
            page.addSubview(label)
            scroll.passesUp = true
            scroll.hasVerticalScroller = false
            scroll.hasHorizontalScroller = true
            scroll.verticalScrollElasticity = .none
            scroll.fadeColour = Theme.code
            scroll.corner = Self.corner
            scroll.drawsBackground = false
            scroll.automaticallyAdjustsContentInsets = false
            scroll.documentView = page
            scroll.translatesAutoresizingMaskIntoConstraints = false
            addSubview(scroll)
            NSLayoutConstraint.activate([
                scroll.heightAnchor.constraint(equalToConstant: page.frame.height), scroll.topAnchor.constraint(equalTo: topAnchor), scroll.bottomAnchor.constraint(equalTo: bottomAnchor),
                scroll.leadingAnchor.constraint(equalTo: leadingAnchor), scroll.trailingAnchor.constraint(equalTo: trailingAnchor),
            ])
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError() }

        override func draw(_ dirtyRect: NSRect) {
            Theme.code.setFill()
            NSBezierPath(roundedRect: bounds, xRadius: Self.corner, yRadius: Self.corner).fill()
        }
    }

    private final class FlippedView: NSView {
        var onHeight: ((CGFloat) -> Void)?
        override var isFlipped: Bool { true }

        override func setFrameSize(_ size: NSSize) {
            let isNew = size.height != frame.height
            super.setFrameSize(size)
            if isNew { onHeight?(size.height) }
        }
    }
}
