import AppKit
import FXCore

/// Review Changes: what is new since somebody last looked, to keep or to discard, file by file. The window's part of it; see `Looking` for the rest.
extension BrowserWindowController: ReviewActions {
    @objc func toggleLooked(_ sender: Any?) {
        if model.changes?.scope == .sinceLooked { model.endChanges() } else { model.showChanges(.sinceLooked) }
        window?.makeFirstResponder(list.keyboardView)
    }

    @objc func keepTrack(_ sender: Any?) {
        let root = model.lookedRoot
        Task { if let problem = await Looking.shared.keep(root) { report("FXer can’t track changes in “\(PathTools.name(of: root))”.", detail: problem) } }
        if model.changes?.scope != .sinceLooked { model.showChanges(.sinceLooked) }
    }

    @objc func stopKeepingTrack(_ sender: Any?) {
        guard let folder = model.kept, let window else { return }
        Task { await Looking.shared.stop(folder, in: window) }
    }

    /// Before an agent starts in a project, so that nobody has to think of it. Returns whether that began just now.
    /// Whatever stands in the way, such as a folder that is too large, is no reason to keep the agent from starting.
    func trackForAgent(in folder: String) async -> Bool {
        guard Settings.tracksAgents, let project = try? await ProjectInfo.find(at: folder) else { return false }
        // One that is kept already covers everything in it, except other worktrees.
        guard Looking.shared.folder(around: project.root, in: project) == nil else { return false }
        return await Looking.shared.keepSoon(project.root)
    }

    /// The selected files that differ from what was last kept. In an ordinary list, too: a file can be discarded wherever somebody finds it.
    /// Empty when only some of them do.
    private var selectedForReview: [ChangedFile] {
        let selected = list.selectedItems
        // What changed besides can go back to how it was when the comments were copied.
        if model.changes?.scope == .answers {
            let changes = selected.compactMap(\.change)
            return changes.contains { $0.answer != nil } ? [] : changes
        }
        if model.changes?.scope == .sinceLooked { return selected.compactMap(\.change) }
        guard !selected.isEmpty, let kept = model.kept, let look = kept.look else { return [] }
        let paths = Set(selected.map { PathFormats.relative($0.path, to: kept.root) ?? "" })
        let found = look.changes.filter { paths.contains($0.path) }
        return found.count == paths.count ? found : []
    }

    func reviewObstacle(to action: Selector) -> String? {
        if action == #selector(markAllSeen) {
            return model.changes?.scope != .sinceLooked ? "Only in the list To Review (⌥⌘G)" : model.items.isEmpty ? "Nothing to review" : nil
        }
        guard !list.selectedItems.isEmpty else { return "Nothing selected" }
        guard let root = model.kept?.root else { return "FXer doesn’t track this folder" }
        let isAnswers = model.changes?.scope == .answers
        if isAnswers, action != #selector(putBack) { return "Only in the list To Review (⌥⌘G)" }
        if isAnswers, list.selectedItems.contains(where: { $0.change?.answer != nil }) { return "Not from a comment: find the file in To Review (⌥⌘G)" }
        let changes = selectedForReview
        if changes.isEmpty { return "Nothing to review here" }
        return action == #selector(putBack) && changes.contains { KeptItem($0, in: root) == nil } ? "FXer has no earlier copy of this" : nil
    }

    @objc func markSeen(_ sender: Any?) { mark(selectedForReview) }

    /// What is on show. A file that changed just now stays in the list.
    @objc func markAllSeen(_ sender: Any?) { mark(model.changes?.scope == .sinceLooked ? model.items.compactMap(\.change) : []) }

    private func mark(_ changes: [ChangedFile]) {
        guard let kept = model.kept, !changes.isEmpty else { return }
        let isReview = model.changes?.scope == .sinceLooked
        if isReview { model.selectNext(after: Set(list.selectedItems.map(\.key))) }
        Task {
            guard let count = await kept.markSeen(changes) else { return report("FXer could not note what you kept.", detail: "There may not be enough space on the disk. Everything is still listed.") }
            if count < changes.count {
                model.selectNext(after: [])
                list.pathBar.flash("\(changes.count - count) changed again, and still to review")
            } else if !isReview {
                list.pathBar.flash(count == 1 ? "Change kept" : "\(count) changes kept", isGood: true)
            }
        }
    }

    @objc func takeBackSeen(_ sender: Any?) {
        guard let kept = model.kept else { return }
        Task { if !(await kept.takeBackMark()) { NSSound.beep() } }
    }

    @objc func putBack(_ sender: Any?) {
        guard let kept = model.kept else { return }
        let items = selectedForReview.compactMap { KeptItem($0, in: kept.root) }
        guard !items.isEmpty else { return }
        if model.changes?.scope.isKept == true { model.selectNext(after: Set(list.selectedItems.map(\.key))) }
        run(.putBack(items)) { [weak self] outcome in
            kept.refresh()
            if !outcome.failures.isEmpty || outcome.wasCancelled { self?.model.selectNext(after: []) }
            if outcome.failures.isEmpty, !outcome.wasCancelled { self?.list.pathBar.flash(items.count == 1 ? "Change discarded. ⌘Z brings it back" : "\(items.count) changes discarded. ⌘Z brings them back", isGood: true) }
        }
    }

    // MARK: Only some lines

    @objc func discardLines(_ sender: Any?) { commentingPreview.discardSelected() }

    /// From an arrow or a bubble in one of the previews.
    func discard(_ wish: LineDiscard.Wish, from preview: PreviewView) {
        let kept = model.kept, leaving = Set(list.selectedItems.map(\.key))
        Task { [self] in
            switch await Looking.inBackground({ LineDiscard.make(wish) }) {
            case .failure(let problem): preview.couldNotDiscard(wish, problem == .changed ? "The file changed just now. Nothing was discarded" : "FXer can’t discard single lines of this file")
            case .success(let lines):
                // Without any change the file leaves the list, and the next one takes its turn.
                if wish.isAll, model.changes != nil { model.selectNext(after: leaving) }
                run(.discardLines(lines)) { [weak self] outcome in
                    kept?.refresh()
                    guard outcome.failures.isEmpty, !outcome.wasCancelled else {
                        self?.model.selectNext(after: [])
                        return preview.couldNotDiscard(wish, nil)
                    }
                    let center = OperationCenter.shared
                    preview.didDiscard(wish, isLast: { center.ledger.undo.last == outcome.record }, onUndo: { center.undo(in: self?.window) })
                }
            }
        }
    }

    // MARK: Comments for an agent

    /// On the lines in the preview, or else on the whole file. So one shortcut does for both.
    @objc func commentOnLines(_ sender: Any?) {
        if commentingPreview.canComment { commentingPreview.comment() } else { commentOnFile(sender) }
    }

    /// One message for any agent. It isn't sent anywhere: a person pastes it where they want it.
    @objc func copyComments(_ sender: Any?) {
        NotificationCenter.default.post(name: Comments.finishWriting, object: nil)
        if model.away != nil { return copyAwayComments() }
        let root = model.lookedRoot
        guard let (comments, prompt, isNew) = Comments.shared.handOver(root) else { return }
        FileClipboard.shared.put(text: prompt)
        list.pathBar.flash("\(comments.count == 1 ? "1 comment" : "\(comments.count) comments") copied. Paste into your agent, then check the answers with ⌃⌘G", isGood: true)
        guard isNew else { return }
        Task {
            if await Looking.shared.beginRound(comments, in: root, model.project) == false { list.pathBar.flash("Copied, but FXer could not note how the files are now") }
        }
    }

    @objc func commentsDidChange(_ note: Notification) {
        if note.userInfo?["root"] as? String == model.lookedRoot, let count = note.userInfo?["read"] as? Int {
            list.pathBar.flash("Your agent got \(count == 1 ? "your comment" : "your \(count) comments"). When it is done, check the answers with ⌃⌘G", isGood: true)
        }
        if note.userInfo?["root"] as? String == model.lookedRoot, let count = note.userInfo?["said"] as? Int {
            list.pathBar.flash("Your agent answered \(count == 1 ? "your comment" : "all \(count) comments"). Check the answers with ⌃⌘G", isGood: true)
        }
        model.commentsDidChange()
        list.updateBars()
    }
}
