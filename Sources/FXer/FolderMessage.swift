import AppKit
import FXCore
import SwiftUI

extension FolderState {
    /// What to say in place of the rows, or nil while they, or nothing at all, are right.
    init?(_ model: BrowserModel, hasRows: Bool, isColumn: Bool) {
        switch model.phase {
        case .failed where model.path == TrashPlace.path: self = .privateTrash
        case .failed(let error): self = .failed(error)
        case .ready where !hasRows:
            if model.path == TrashPlace.path, !model.isFiltering { self = .emptyTrash }
            else if model.search?.isRunning == true || model.changes?.isRunning == true { return nil }
            else if model.isFiltering { self = .noMatches(model.filterText, canWiden: !model.includesSubfolders) }
            else if let changes = model.changes { self = .init(changes.scope, model) }
            else if model.hiddenCount > 0 { self = .onlyHidden(model.hiddenCount) }
            else if isColumn { return nil }
            else { self = .empty }
        default: return nil
        }
    }

    /// Why a list of changes is empty.
    private init(_ scope: BrowserModel.ChangeScope, _ model: BrowserModel) {
        if scope == .branch {
            if let fetching = model.branchLook.fetching, !fetching.isAgain { self = .branch(fetching.message(here: model.status?.branch)); return }
            self = model.branch.map { .branch($0.message(uncommitted: model.status?.changeCount ?? 0)) } ?? .loading
            return
        }
        guard scope.isKept else {
            self = scope != .sinceCommit ? .nothingRecent : model.status?.commit == nil ? .noCommits : .clean
            return
        }
        let name = PathTools.name(of: model.lookedRoot)
        self = switch model.kept?.phase {
        case nil: .notKept(name)
        case .copying(let done, let total): .copying(name, done, total)
        case .unreadable: .keptUnreadable
        case .ready: scope == .answers ? .noAnswers : .allSeen
        }
    }
}

/// The message in place of the rows: one at a time, over the list or in a column.
final class FolderMessage {
    private(set) var state: FolderState?
    private var view: NSView?
    var onShowHidden: (() -> Void)?
    var onGoToNearest: (() -> Void)?
    var onRetry: (() -> Void)?
    var onWiden: (() -> Void)?
    var onEmptyTrash: (() -> Void)?

    /// - Parameter place: puts the message where it belongs, and says how it is held there.
    func show(_ new: FolderState?, folder name: String, place: (NSView) -> [NSLayoutConstraint]) {
        // Drawn afresh on every keystroke it would flicker.
        if case .noMatches = new, new == state, view != nil { return }
        state = new
        view?.removeFromSuperview()
        view = nil
        guard let new else { return }
        let hosted = NSHostingView(rootView: FolderStateView(
            state: new,
            folderName: name,
            showHidden: { [weak self] in self?.onShowHidden?() },
            goToNearest: { [weak self] in self?.onGoToNearest?() },
            retry: { [weak self] in self?.onRetry?() },
            widen: { [weak self] in self?.onWiden?() },
            emptyTrash: { [weak self] in self?.onEmptyTrash?() },
            keep: { NSApp.sendAction(#selector(ReviewActions.keepTrack), to: nil, from: nil) },
            chooseBranch: { NSApp.sendAction(#selector(ReviewActions.chooseBranch), to: nil, from: nil) },
            fetchAgain: { NSApp.sendAction(#selector(ReviewActions.fetchReviewAgain), to: nil, from: nil) },
            stopFetching: { NSApp.sendAction(#selector(ReviewActions.stopFetching), to: nil, from: nil) },
            chooseTarget: { NSApp.sendAction(#selector(ReviewActions.chooseTarget), to: nil, from: nil) },
            stopKeeping: { NSApp.sendAction(#selector(ReviewActions.stopKeepingTrack), to: nil, from: nil) }
        ))
        hosted.safeAreaRegions = [] // The bars above are already kept clear of.
        hosted.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate(place(hosted))
        view = hosted
    }
}
