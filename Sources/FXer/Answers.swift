import AppKit
import FXCore

/// Check the Answers: what became of each comment that an agent was given, and what else changed since. The window's part of it.
extension BrowserWindowController {
    @objc func toggleAnswers(_ sender: Any?) {
        if model.changes?.scope == .answers { model.endChanges() } else { model.showChanges(.answers) }
        window?.makeFirstResponder(list.keyboardView)
    }

    /// How everything is at this moment, so that what comes after can be told apart.
    func beginRound(_ comments: [ReviewComment], in root: String) async {
        // As when an agent starts from here: a project is tracked from the first time that it matters.
        if model.kept == nil, Settings.tracksAgents, model.project?.root == root { _ = await Looking.shared.keep(root) }
        guard let kept = Looking.shared.folder(around: root), kept.root == root else { return }
        // It leaves the list when copying fails or is stopped.
        while case .copying = kept.phase, Looking.shared.folders.contains(where: { $0 === kept }) { try? await Task.sleep(for: .milliseconds(100)) }
        if !(await kept.beginRound(comments)) { list.pathBar.flash("Copied, but FXer could not note how the files are now") }
    }

    private var selectedAnswers: [Answer] { list.selectedItems.compactMap { $0.change?.answer } }

    func answerObstacle(to action: Selector) -> String? {
        if action == #selector(commentOnFile) {
            guard list.selectedItems.count == 1, let item = list.selectedItems.first else { return list.selectedItems.isEmpty ? "Nothing selected" : "Select one file" }
            guard model.project != nil || model.kept != nil else { return "Not in a project" }
            return item.isFolder ? "Only on files" : PathFormats.relative(item.path, to: model.lookedRoot) == nil ? "Not in this project" : TrashPlace.contains(model.path) ? "Not in the Trash" : nil
        }
        let count = selectedAnswers.count
        if count == 0 || count != list.selectedItems.count { return "Select a comment in Check the Answers (⌥⇧⌘G)" }
        return action == #selector(askAgain) && count > 1 ? "Select one comment" : nil
    }

    /// Only a person says so. FXer can tell that something changed, but not that it is right.
    @objc func settleComments(_ sender: Any?) {
        let answers = selectedAnswers, ids = Set(answers.map(\.comment.id)), root = model.lookedRoot, kept = model.kept
        guard !ids.isEmpty else { return }
        model.selectNext(after: Set(list.selectedItems.map(\.key)))
        Task {
            // First, or for a moment the file would be among those that changed without a comment.
            await kept?.settle(Set(answers.filter(\.state.isChange).map(\.comment.path)))
            Comments.shared.change(root) { $0.settle(ids) }
        }
    }

    /// With the lines as they are now, and the words to change.
    @objc func askAgain(_ sender: Any?) {
        guard let comment = selectedAnswers.first?.comment else { return }
        let root = model.lookedRoot, asked = model.kept?.look?.asked[comment.id], (place, view) = selectedRow
        Task {
            let lines = await Looking.inBackground { Answer.linesNow(comment, asked, in: root) }
            CommentEditor.show(comment, about: "Ask again", at: place, of: view) { text, isQuestion in
                Comments.shared.change(root) { comments in
                    guard !text.isEmpty else { return comments.settle([comment.id]) }
                    comments.change(comment.id, to: text, isQuestion: isQuestion, instead: ReviewComment(path: comment.path, lines: lines, text: text))
                    comments.askAgain(comment.id)
                }
            }
        }
    }

    @objc func commentOnFile(_ sender: Any?) {
        guard let item = list.selectedItems.first, let path = PathFormats.relative(item.path, to: model.lookedRoot) else { return }
        let (place, view) = selectedRow
        Comments.shared.edit(file: path, in: model.lookedRoot, at: place, of: view)
    }

    private var selectedRow: (NSRect, NSView) {
        let table = list.table
        guard !list.showsIcons, table.selectedRow >= 0 else { return (NSRect(x: list.view.bounds.midX, y: list.view.bounds.midY, width: 1, height: 1), list.view) }
        return (table.rect(ofRow: table.selectedRow).intersection(table.visibleRect), table)
    }
}

/// Words for what became of a comment. None of them says that it is right.
extension Answer {
    var word: String {
        switch state {
        case .same: comment.isQuestion ? "Question" : "Not changed"
        case .changed: "Changed"
        case .nearby: "Changed nearby"
        case .deleted: "Deleted"
        case .back: "Back"
        case .unknown, .unclear: "Can’t tell"
        }
    }

    var colour: NSColor {
        switch state {
        case .same: comment.isQuestion ? Theme.secondary : Theme.orange
        case .unknown, .unclear: Theme.secondary
        default: comment.isQuestion ? Theme.orange : Theme.green
        }
    }

    /// In a sentence.
    var story: String {
        if state == .unknown { return "FXer has no copy from when you copied this comment, so it can’t compare." }
        if state == .unclear { return "The file changed since you copied your comments, but FXer can’t tell whether \(comment.first == comment.last ? "this line" : "these lines") did." }
        let what = comment.isAboutFile ? "This file" : comment.first == comment.last ? "This line" : "These lines"
        let fact = switch state {
        case .same: comment.isAboutRemoved ? "\(what) did not come back" : "\(what) did not change"
        case .changed: "\(what) changed"
        case .nearby: "\(what) did not change, but something right beside did"
        case .deleted: "The file was deleted"
        case .back: comment.isAboutRemoved ? "\(what) came back" : "The file is there again"
        case .unknown, .unclear: ""
        }
        return fact + " since you copied your comments." + (comment.isQuestion ? state == .same ? " Your agent’s answer is where you asked it." : " You only asked a question." : "")
    }
}

/// Above the file: what somebody wrote, what became of it, and the two ways to go on.
final class AnswerCard: NSView {
    let words = NSTextField(wrappingLabelWithString: ""), story = NSTextField(wrappingLabelWithString: "")
    let settled = BarButton(), again = BarButton()
    private var folded: NSLayoutConstraint!

    init() {
        super.init(frame: .zero)
        clipsToBounds = true
        words.font = Theme.font(13)
        words.textColor = Theme.text
        words.maximumNumberOfLines = 5
        story.font = Theme.font(11.5)
        story.textColor = Theme.secondary
        story.maximumNumberOfLines = 3
        for label in [words, story] {
            label.isSelectable = false
            label.cell?.truncatesLastVisibleLine = true
            label.setContentCompressionResistancePriority(.init(200), for: .horizontal)
        }
        settled.surface = .filled
        settled.set("Settled")
        settled.toolTip = "Fine now. The comment leaves the list (⌃⌘M)"
        settled.onClick = { NSApp.sendAction(#selector(BrowserWindowController.settleComments), to: nil, from: nil) }
        again.surface = .outlined
        again.set("Ask Again…")
        again.toolTip = "Not right yet. The comment waits to be copied once more (⌃⇧⌘A)"
        again.onClick = { NSApp.sendAction(#selector(BrowserWindowController.askAgain), to: nil, from: nil) }
        for button in [settled, again] { button.setContentCompressionResistancePriority(.init(250), for: .horizontal) }
        let buttons = NSStackView(views: [settled, again]), all = NSStackView(views: [words, story, buttons]), line = LineView()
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
        words.stringValue = "“\(answer.comment.text)”"
        words.toolTip = answer.comment.text
        story.stringValue = answer.story
    }

    override func draw(_ dirtyRect: NSRect) {
        Theme.page.setFill()
        bounds.fill()
    }
}
