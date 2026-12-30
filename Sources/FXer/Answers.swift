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
        if action == #selector(settleAllAnswered) { return model.changes?.scope != .answers ? "Only in Check the Answers (⌃⌘G)" : model.answered.count < 2 ? "Fewer than two are answered" : nil }
        if count == 0 || count != list.selectedItems.count { return "Select a comment in Check the Answers (⌃⌘G)" }
        return action == #selector(reply) && count > 1 ? "Select one comment" : nil
    }

    /// Only a person says so. FXer can tell that something changed, but not that it is right.
    @objc func settleComments(_ sender: Any?) {
        let ids = Set(selectedAnswers.map(\.comment.id)), root = model.lookedRoot
        guard !ids.isEmpty else { return }
        model.selectNext(after: Set(list.selectedItems.map(\.key)))
        Task { await Comments.shared.settle(ids, in: root) }
    }

    /// Those that somebody can be done with: with an answer, or with other lines. It asks once, because what was said is gone then.
    @objc func settleAllAnswered(_ sender: Any?) {
        let ids = model.answered, root = model.lookedRoot
        guard let window, answerObstacle(to: #selector(settleAllAnswered)) == nil else { return }
        let alert = NSAlert()
        alert.messageText = "Settle \(ids.count.formatted()) comments?"
        alert.informativeText = "They leave the list, and what you and your agent said about them is deleted. Your files stay as they are.\n\nComments without an answer or a change stay, and so do those with a reply that waits."
        alert.addButton(withTitle: "Settle All")
        alert.addButton(withTitle: "Cancel")
        Task {
            let isWanted = if let scripted = Looking.shared.scriptedAnswer { scripted() } else { await alert.beginSheetModal(for: window) == .alertFirstButtonReturn }
            guard isWanted else { return }
            // What got a reply or left while the question stood there is not among them.
            await Comments.shared.settle(ids.intersection(model.answered), in: root)
        }
    }

    /// In the card if it is on show, and otherwise in a bubble at the row.
    @objc func reply(_ sender: Any?) {
        guard let comment = selectedAnswers.first?.comment else { return }
        let card = commentingPreview.answerCard, (place, view) = selectedRow
        if card.shows(comment.id) { card.write() } else { CommentEditor.reply(to: comment, in: model.lookedRoot, at: place, of: view) }
    }

    @objc func commentOnFile(_ sender: Any?) {
        guard let item = list.selectedItems.first, let path = model.away == nil ? PathFormats.relative(item.path, to: model.lookedRoot) : item.change?.path else { return }
        let (place, view) = selectedRow
        Comments.shared.edit(file: path, in: model.commentsRoot, at: place, of: view)
    }

    /// What somebody does in a preview, which knows no window's name.
    func connect(_ view: PreviewView) {
        view.onDiscard = { [weak self, weak view] in if let view { self?.discard($0, from: view) } }
        view.answerCard.onLeave = { [weak self] in self?.takeKeyboardBack() }
    }

    /// From a reply, which can be in the panel that Space opened.
    func takeKeyboardBack() {
        if previewPanel.isKeyWindow { window?.makeKey() }
        window?.makeFirstResponder(list.keyboardView)
    }

    private var selectedRow: (NSRect, NSView) {
        let table = list.table
        guard !list.showsIcons, table.selectedRow >= 0 else { return (NSRect(x: list.view.bounds.midX, y: list.view.bounds.midY, width: 1, height: 1), list.view) }
        return (table.rect(ofRow: table.selectedRow).intersection(table.visibleRect), table)
    }
}
