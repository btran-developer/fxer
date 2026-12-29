import AppKit
import FXCore

/// Words for what became of a comment. None of them says that it is right.
extension Answer {
    var word: String {
        switch state {
        case .same: comment.isQuestion ? comment.said == nil ? "Question" : "Answered" : "Not changed"
        case .changed: "Changed"
        case .nearby: "Changed nearby"
        case .deleted: "Deleted"
        case .back: "Back"
        case .unknown, .unclear: "Can’t tell"
        }
    }

    var colour: NSColor {
        switch state {
        case .same: comment.isQuestion ? comment.said == nil ? Theme.secondary : Theme.green : Theme.orange
        case .unknown, .unclear: Theme.secondary
        default: comment.isQuestion ? Theme.orange : Theme.green
        }
    }

    /// As the agent has it, and says it in its answer.
    var number: String { comment.given.map { "\($0.number). " } ?? "" }

    /// In a sentence.
    var story: String {
        if state == .unknown { return "FXer has no copy from when your agent got this comment, so it can’t compare." }
        if state == .unclear { return "The file changed since your agent got your comments, but FXer can’t tell whether \(comment.first == comment.last ? "this line" : "these lines") did." }
        let what = comment.isAboutFile ? "This file" : comment.first == comment.last ? "This line" : "These lines"
        let fact = switch state {
        case .same: comment.isAboutRemoved ? "\(what) did not come back" : "\(what) did not change"
        case .changed: "\(what) changed"
        case .nearby: "\(what) did not change, but something right beside did"
        case .deleted: "The file was deleted"
        case .back: comment.isAboutRemoved ? "\(what) came back" : "The file is there again"
        case .unknown, .unclear: ""
        }
        let since = fact + " since your agent got your comments."
        guard comment.isQuestion else { return since }
        return since + (state != .same ? " You only asked a question." : comment.said == nil ? " Your agent’s answer is where you asked it." : "")
    }
}

/// Above the file: what somebody wrote, what the agent says about it, what became of it by the files alone, and the two ways to go on.
final class AnswerCard: NSView {
    let words = NSTextField(wrappingLabelWithString: ""), said = NSTextField(wrappingLabelWithString: ""), story = NSTextField(wrappingLabelWithString: "")
    let settled = BarButton(), again = BarButton()
    private var folded: NSLayoutConstraint!

    init() {
        super.init(frame: .zero)
        clipsToBounds = true
        words.font = Theme.font(13)
        words.textColor = Theme.text
        words.maximumNumberOfLines = 5
        said.maximumNumberOfLines = 7
        story.font = Theme.font(11.5)
        story.textColor = Theme.secondary
        story.maximumNumberOfLines = 3
        for label in [words, said, story] {
            label.isSelectable = false
            label.cell?.truncatesLastVisibleLine = true
            label.setContentCompressionResistancePriority(.init(200), for: .horizontal)
        }
        settled.surface = .filled
        settled.set("Settled")
        settled.toolTip = "Fine now. The comment leaves the list (⌃⌘M)"
        settled.onClick = { NSApp.sendAction(#selector(ReviewActions.settleComments), to: nil, from: nil) }
        again.surface = .outlined
        again.set("Ask Again…")
        again.toolTip = "Not right yet. The comment waits for your agent once more (⌃⌘R)"
        again.onClick = { NSApp.sendAction(#selector(ReviewActions.askAgain), to: nil, from: nil) }
        for button in [settled, again] { button.setContentCompressionResistancePriority(.init(250), for: .horizontal) }
        let buttons = NSStackView(views: [settled, again]), all = NSStackView(views: [words, said, story, buttons]), line = LineView()
        buttons.spacing = 8
        all.orientation = .vertical
        all.alignment = .leading
        all.spacing = 6
        for view in [all, line] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        folded = heightAnchor.constraint(equalToConstant: 0)
        let end = all.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14), bottom = bottomAnchor.constraint(equalTo: all.bottomAnchor, constant: 11)
        // Neither may hold on to its place while there is no card, or while the preview is folded away.
        for constraint in [end, bottom] { constraint.priority = .init(900) }
        NSLayoutConstraint.activate([
            folded, all.topAnchor.constraint(equalTo: topAnchor, constant: 11), all.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14), end, bottom,
            line.leadingAnchor.constraint(equalTo: leadingAnchor), line.trailingAnchor.constraint(equalTo: trailingAnchor), line.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        isHidden = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func show(_ answer: Answer?) {
        isHidden = answer == nil
        folded.isActive = answer == nil
        guard let answer else { return }
        words.stringValue = answer.number + "“\(answer.comment.text)”"
        words.toolTip = answer.comment.text
        said.isHidden = answer.comment.said == nil
        if let text = answer.comment.said {
            // Whose words these are must be plain: they are not what FXer found.
            let whole = NSMutableAttributedString(string: "Your agent:  ", attributes: [.font: Theme.font(13, .semibold), .foregroundColor: Theme.accentLine])
            whole.append(NSAttributedString(string: text, attributes: [.font: Theme.font(13), .foregroundColor: Theme.text]))
            said.attributedStringValue = whole
            said.toolTip = text
        }
        story.stringValue = answer.story
    }

    override func draw(_ dirtyRect: NSRect) {
        Theme.page.setFill()
        bounds.fill()
    }
}
