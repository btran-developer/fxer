import AppKit
import FXCore

/// Check the Answers: what became of each comment that an agent was given, and what else changed since. The window's part of it.
extension BrowserWindowController {
    @objc func toggleAnswers(_ sender: Any?) {
        if model.changes?.scope == .answers { model.endChanges() } else { model.showChanges(.answers) }
        window?.makeFirstResponder(list.keyboardView)
    }

    private var selectedAnswers: [Answer] { list.selectedItems.compactMap { $0.change?.answer } }

    func answerObstacle(to action: Selector) -> String? {
        if action == #selector(commentOnFile) {
            guard list.selectedItems.count == 1, let item = list.selectedItems.first else { return list.selectedItems.isEmpty ? "Nothing selected" : "Select one file" }
            guard model.project != nil || model.kept != nil else { return "Not in a project" }
            return item.isFolder ? "Only on files" : PathFormats.relative(item.path, to: model.lookedRoot) == nil ? "Not in this project" : TrashPlace.contains(model.path) ? "Not in the Trash" : nil
        }
        let count = selectedAnswers.count
        if count == 0 || count != list.selectedItems.count { return "Select a comment in Check the Answers (⌃⌘G)" }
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
