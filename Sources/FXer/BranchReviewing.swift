import AppKit
import FXCore

/// Looking at what a branch would change in its target. The window's part of it; see `BranchLook` for the rest.
extension BrowserWindowController {
    /// The list of changes for the branch, with the panel to choose another.
    @objc func chooseBranch(_ sender: Any?) {
        if branchList.isVisible { return branchList.close() }
        if model.changes?.scope != .branch { model.showBranch(nil) }
        showBranches(.branch)
    }

    @objc func chooseTarget(_ sender: Any?) {
        if branchList.isVisible { return branchList.close() }
        showBranches(.target)
    }

    private func showBranches(_ purpose: BranchList.Purpose) {
        guard let window, let project = model.project else { return }
        branchList.onPick = { [weak self] choice in
            guard let self else { return }
            switch choice {
            // The usual one needs no remembering, so that it follows the remote.
            case .branch(let branch): if purpose == .branch { model.showBranch(branch.reference) } else { model.setTarget(branch.reference, usual: usualTarget) }
            case .request(let request): model.showRequest(request)
            case .fetch(let wish): model.fetch(wish)
            }
            window.makeFirstResponder(list.keyboardView)
        }
        branchList.show(purpose, over: window)
        fillBranches(project)
    }

    private func fillBranches(_ project: ProjectInfo) {
        let root = project.root, folders = project.gitFolders, place = BranchLook.place(of: project), store = BranchLook.store
        Task {
            let (branches, fetched, remotes, requests) = await BranchLook.inBackground { (Branches.load(root), Branches.lastFetch(folders), ForgeRemotes.load(root), store?.requests(of: place) ?? []) }
            usualTarget = branches?.usualTarget
            var places = branchPlaces()
            (places.fetched, places.remotes, places.requests, places.main) = (fetched, remotes, requests, branches?.usualTarget.flatMap { branches?.branch($0)?.name })
            branchList.fill(branches, places)
        }
    }

    private func branchPlaces() -> BranchList.Places {
        let trees = model.repository?.worktrees ?? [], name = model.status?.branch, here = name.map { "refs/heads/" + $0 }
        var made = BranchList.Places(here: here, elsewhere: Dictionary(trees.filter { !$0.isCurrent }.compactMap { tree in tree.branch.map { ("refs/heads/" + $0, tree.name) } }, uniquingKeysWith: { first, _ in first }))
        made.name = name
        if branchList.purpose == .target {
            (made.shown, made.only) = (model.branch?.target, model.branch?.request?.remote)
        } else {
            made.shown = switch model.branchLook.picked {
            case nil: here
            case .branch(let reference): reference
            case .request(let request): request.key
            }
        }
        return made
    }

    // MARK: Fetching

    /// Goes online, for the merge request on show or the one that just failed.
    @objc func fetchReviewAgain(_ sender: Any?) {
        guard let wish = wishAgain else { return }
        model.fetch(wish)
    }

    @objc func stopFetching(_ sender: Any?) { model.stopFetching() }

    private var wishAgain: ForgeWish? { model.changes?.scope == .branch ? model.branchLook.fetching?.wish ?? model.branch?.request?.wish : nil }

    // MARK: Comments on what isn't in the folder

    /// One message, for whoever should get it. They stay, because nobody can tell from here what becomes of them.
    func copyAwayComments() {
        guard let found = model.branch, let away = model.away else { return }
        var comments: [ReviewComment] = []
        Comments.shared.change(away.key) { comments = $0.copyAll() }
        guard !comments.isEmpty else { return }
        FileClipboard.shared.put(text: ReviewComment.prompt(comments, about: found.branchTitle, isRequest: found.request != nil, by: found.request?.author, into: found.targetTitle))
        list.pathBar.flash("\(comments.count == 1 ? "1 comment" : "\(comments.count.formatted()) comments") copied. FXer sends them nowhere: paste them where they belong", isGood: true)
    }

    @objc func removeComments(_ sender: Any?) {
        guard let window, let away = model.away, let title = model.branch?.branchTitle else { return }
        let ids = Set(Comments.shared.of(away.key).all.map(\.id))
        guard !ids.isEmpty else { return }
        let alert = NSAlert()
        alert.messageText = ids.count == 1 ? "Remove your comment?" : "Remove \(ids.count.formatted()) comments?"
        alert.informativeText = "What you wrote about “\(PathFormats.shortened(title, to: 60))” is deleted here. Nothing else changes."
        alert.addButton(withTitle: "Remove")
        alert.addButton(withTitle: "Cancel")
        Task {
            let isWanted = if let scripted = Looking.shared.scriptedAnswer { scripted() } else { await alert.beginSheetModal(for: window) == .alertFirstButtonReturn }
            // What was written while the question stood there is not among them.
            if isWanted { Comments.shared.change(away.key) { $0.remove(ids) } }
        }
    }

    // MARK: Why not

    /// What acts on the file in the folder, which can be another version than the one on show, or none.
    private static let onTheFile: Set<Selector> = [
        #selector(openSelection), #selector(toggleQuickLook), #selector(openInEditor), #selector(openInTerminal), #selector(openInApp), #selector(showInFinder), #selector(revealSelection),
        #selector(copy(_:)), #selector(getInfo), #selector(copyPath), #selector(copyShellPath), #selector(copyMarkdown), #selector(copyGitHubLink),
    ]
    /// What changes files. Here somebody looks at commits, and those stay as they are.
    private static let onlyInTheFolder: Set<Selector> = [
        #selector(renameSelection), #selector(duplicateSelection), #selector(trashSelection), #selector(cut(_:)), #selector(compressSelection), #selector(extractSelection),
    ]

    func branchObstacle(to action: Selector) -> String? {
        if action == #selector(chooseBranch) || action == #selector(chooseTarget) {
            guard model.project?.isRepository == true else { return "Not in a Git repository" }
            if model.status?.commit == nil { return model.repository?.hasAnswered == true ? "No commits yet" : "Git hasn’t answered yet" }
            return action == #selector(chooseTarget) && model.changes?.scope != .branch ? "Only while you look at a branch" : nil
        }
        if action == #selector(fetchReviewAgain) { return wishAgain == nil ? "Only while you look at an MR or PR" : model.branchLook.fetching?.isRunning == true ? "It is being fetched now" : nil }
        if action == #selector(stopFetching) { return model.branchLook.fetching?.isRunning == true ? nil : "Nothing is being fetched" }
        if action == #selector(removeComments) { return model.away == nil ? "Only for a branch or MR that isn’t checked out" : Comments.shared.of(model.commentsRoot).isEmpty ? "No comments here" : nil }
        guard model.changes?.scope == .branch else { return nil }
        if Self.onlyInTheFolder.contains(action) { return "Go back to the folder first: this list shows commits" }
        if action == #selector(putBack) || action == #selector(discardLines) { return "These are commits, which FXer doesn’t change" }
        if action == #selector(markSeen) || action == #selector(markAllSeen) { return "Only in the list To Review (⌥⌘G)" }
        guard Self.onTheFile.contains(action), list.selectedItems.contains(where: \.isAway) else { return nil }
        return model.branch?.isHere == true ? "This file isn’t in your folder" : "Your folder has another version: this one is only in “\(model.branch?.branchTitle ?? "the branch")”"
    }
}
