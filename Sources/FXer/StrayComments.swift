import AppKit
import FXCore

/// Above the changes of a branch or an MR: comments whose lines aren't on show, because its author changed them since. One at a time, so that there is always code to see.
final class StrayComments: NSView {
    let heading = NSTextField(labelWithString: ""), quote = NSTextField(labelWithString: ""), words = NSTextField(wrappingLabelWithString: "")
    let edit = BarButton(), next = BarButton()
    private var folded: NSLayoutConstraint!
    private var strays: [ShownLines.Stray] = []
    private var root: String?
    /// The one on show stays when others come or go.
    private var chosen: UUID?

    init() {
        super.init(frame: .zero)
        clipsToBounds = true
        heading.font = Theme.font(11.5, .medium)
        heading.textColor = Theme.orange
        heading.lineBreakMode = .byTruncatingTail
        quote.font = Theme.code(11.5)
        quote.textColor = Theme.secondary
        quote.lineBreakMode = .byTruncatingTail
        words.font = Theme.font(13)
        words.textColor = Theme.text
        words.maximumNumberOfLines = 3
        words.isSelectable = false
        words.cell?.truncatesLastVisibleLine = true
        // Below the 260 with which the preview keeps its width.
        for label in [heading, quote, words] { label.setContentCompressionResistancePriority(.init(200), for: .horizontal) }
        for button in [edit, next] { button.setContentCompressionResistancePriority(.init(250), for: .horizontal) }
        edit.set("Edit…")
        edit.toolTip = "Change this comment, or delete it"
        edit.onClick = { [weak self] in self?.change() }
        next.imagePosition = .imageTrailing
        next.toolTip = "Show the next comment that isn’t beside its lines"
        next.onClick = { [weak self] in self?.goOn() }
        let gap = NSView()
        gap.setContentHuggingPriority(.init(1), for: .horizontal)
        let head = NSStackView(views: [heading, gap, edit, next]), all = NSStackView(views: [head, quote, words]), line = LineView()
        head.spacing = 4
        all.orientation = .vertical
        all.alignment = .leading
        all.spacing = 4
        // Or a strip of nothing could stay below the words.
        all.setHuggingPriority(.init(600), for: .vertical)
        for view in [all, line] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        folded = heightAnchor.constraint(equalToConstant: 0)
        let end = all.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10), bottom = bottomAnchor.constraint(equalTo: all.bottomAnchor, constant: 10)
        // Neither may hold on to its place while there is none, or while the preview is folded away.
        for constraint in [end, bottom] { constraint.priority = .init(900) }
        for view in [head, quote, words] { view.widthAnchor.constraint(equalTo: all.widthAnchor).isActive = true }
        NSLayoutConstraint.activate([
            folded, all.topAnchor.constraint(equalTo: topAnchor, constant: 7), all.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14), end, bottom,
            line.leadingAnchor.constraint(equalTo: leadingAnchor), line.trailingAnchor.constraint(equalTo: trailingAnchor), line.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        isHidden = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// - Parameter root: what the comments are kept under.
    func show(_ new: [ShownLines.Stray], in root: String?) {
        (strays, self.root) = (new, root)
        let wasHidden = isHidden
        isHidden = new.isEmpty
        folded.isActive = new.isEmpty
        update()
        if isHidden != wasHidden { window?.recalculateKeyViewLoop() }
    }

    private var place: Int { strays.firstIndex { $0.comment.id == chosen } ?? 0 }

    private func update() {
        guard !strays.isEmpty else { return }
        let stray = strays[place], comment = stray.comment
        chosen = comment.id
        heading.stringValue = stray.title
        // Its end is cut off in a narrow preview.
        heading.toolTip = stray.title + ". " + stray.story
        quote.stringValue = SmallFile.displayable((comment.quote.first { !$0.allSatisfy(\.isWhitespace) } ?? "").trimmingCharacters(in: .whitespaces), limit: 300)
        quote.toolTip = (comment.quote.prefix(20).map { SmallFile.displayable($0, limit: 300) } + (comment.quote.count > 20 ? ["…"] : [])).joined(separator: "\n")
        quote.isHidden = quote.stringValue.isEmpty
        words.stringValue = "“\(comment.text)”"
        words.toolTip = comment.text
        next.isHidden = strays.count < 2
        next.set("\(place + 1) of \(strays.count)", symbol: Theme.Icon.forward, colour: Theme.secondary)
        next.setAccessibilityLabel("Next comment, \(place + 1) of \(strays.count) is on show")
    }

    private func goOn() {
        guard !strays.isEmpty else { return }
        chosen = strays[(place + 1) % strays.count].comment.id
        update()
    }

    private func change() {
        guard let root, !strays.isEmpty else { return }
        let comment = strays[place].comment
        CommentEditor.show(comment, about: comment.placeName.prefix(1).uppercased() + comment.placeName.dropFirst(), isAway: true, at: edit.bounds, of: edit) { text, isQuestion in
            Comments.shared.change(root) { $0.change(comment.id, to: text, isQuestion: isQuestion) }
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        Theme.panel.setFill()
        bounds.fill()
    }
}

private extension ShownLines.Stray {
    private var isOne: Bool { comment.first == comment.last }

    var title: String {
        guard isThere, let line else { return "On \(comment.placeName) of an earlier version" }
        return comment.isAboutRemoved ? "On \(comment.placeName), not shown here" : "On \(isOne ? "line \(line)" : "lines \(line)–\(line + comment.last - comment.first)"), not shown here"
    }

    var story: String {
        isThere ? "\(isOne ? "This line is" : "These lines are") in the file, but not in the part that is shown."
            : "\(isOne ? "This line" : "These lines") changed since you wrote this, or can’t be told apart from others any more."
    }
}
