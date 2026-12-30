import AppKit
import FXCore

/// The bars above the rows, whatever shows those: the project's, the one for changes, and the filter.
final class FolderBars {
    let view = NSStackView()
    let project = ProjectBar()
    let changes = ChangesBar()
    let filter = FilterBar()
    /// What is known about the project changed.
    var onProject: (() -> Void)?
    /// What git says has changed.
    var onWeather: ((Weather) -> Void)?
    private var calming: Task<Void, Never>?
    /// Beside the code in the focused layout: only what a review needs, in a form that fits.
    var isNarrow = false {
        didSet {
            guard isNarrow != oldValue else { return }
            changes.isNarrow = isNarrow
            filter.isNarrow = isNarrow
            // Hiding it isn't enough: what can't get narrower would hold the list wide all the same.
            if isNarrow { project.removeFromSuperview() } else { add(project, at: 0) }
        }
    }

    init() {
        for (index, bar) in [project, changes, filter].enumerated() {
            bar.isHidden = true
            add(bar, at: index)
        }
        view.orientation = .vertical
        view.spacing = 0
        view.setHuggingPriority(.required, for: .vertical)
        changes.onSeen = { [weak self] in self?.send(#selector(ReviewActions.markAllSeen)) }
        changes.onKeep = { [weak self] in self?.send(#selector(ReviewActions.markSeen)) }
        changes.onUnsee = { [weak self] in self?.send(#selector(ReviewActions.takeBackSeen)) }
        changes.onSettle = { [weak self] in self?.send(#selector(ReviewActions.settleAllAnswered)) }
        changes.onBranch = { [weak self] in self?.send(#selector(ReviewActions.chooseBranch)) }
        changes.onTarget = { [weak self] in self?.send(#selector(ReviewActions.chooseTarget)) }
        changes.onFetch = { [weak self] in self?.send(#selector(ReviewActions.fetchReviewAgain)) }
        changes.onStop = { [weak self] in self?.send(#selector(ReviewActions.stopFetching)) }
        changes.onRemove = { [weak self] in self?.send(#selector(ReviewActions.removeComments)) }
        changes.onComments = { [weak self] in self?.send(#selector(ReviewActions.copyComments)) }
    }

    /// To the window that it is in, whichever is in front.
    private func send(_ action: Selector) { view.tryToPerform(action, with: nil) }

    private func add(_ bar: NSView, at index: Int) {
        view.insertArrangedSubview(bar, at: index)
        bar.widthAnchor.constraint(equalTo: view.widthAnchor).isActive = true
    }

    var hasAny: Bool { [project, changes, filter].contains { !$0.isHidden } }

    func update(_ model: BrowserModel) {
        changes.isHidden = model.changes == nil
        changes.foot.isHidden = model.changes == nil
        if let known = model.project { project.show(known, status: model.status, looked: model.kept?.look?.changes.count, shows: model.changes?.scope) }
        // While git is still looking, there is a bar for what it will say: otherwise everything below would jump.
        project.isHidden = model.project == nil || (project.isEmpty && model.repository?.hasAnswered == true)
        onProject?()
        if let listed = model.changes { show(listed, of: model) }
    }

    private func show(_ listed: BrowserModel.ChangeState, of model: BrowserModel) {
        let count = Set(listed.items.map(\.path)).count, away = model.away
        let look = listed.scope.isKept ? model.kept?.look : nil, comments = Comments.shared.of(model.lookedRoot)
        let isCut = look.map { $0.isCut || $0.changes.count > 5_000 } ?? (model.status?.isTruncated == true)
        let choices = model.changeScopes.map { scope in
            let count: Int? = switch scope {
            case .sinceCommit: model.status?.changeCount
            case .lastHour, .lastDay: nil
            case .sinceLooked: model.kept?.look?.changes.count
            case .answers: comments.listed.count
            case .branch: model.branch?.changes?.files.count
            }
            return (scope, count)
        }
        // Without a folder that is tracked, the list itself says what this would be.
        let note = listed.scope == .branch ? "" : listed.scope == .sinceLooked && model.kept == nil ? "" : listed.isRunning ? "Looking…" : (isCut ? "Too many to list all. " : "") + listed.scope.note
        changes.show(listed.scope, of: choices, note: note, count: count, marked: look?.lastMarked ?? 0, comments: away.map { Comments.shared.of($0.key).all.count } ?? comments.open.count, answered: model.answered.count, branch: listed.scope == .branch ? branchLine(model, branchFacts(listed, model)) : nil, isAway: away != nil)
    }

    private func branchLine(_ model: BrowserModel, _ facts: [String]) -> BranchLine.Content {
        if let fetching = model.branchLook.fetching, !fetching.isAgain {
            return .init(branch: fetching.wish.title, target: fetching.wish.into.map { fetching.wish.remote + "/" + $0 }, facts: facts, fetching: fetching.isRunning ? .running : .no)
        }
        return .init(branch: model.branch?.branchTitle, target: model.branch?.targetTitle, facts: facts, help: model.branchLook.fetching?.help, fetching: model.branchLook.fetching?.isRunning == true ? .running : model.branch?.request != nil ? .possible : .no)
    }

    private func branchFacts(_ listed: BrowserModel.ChangeState, _ model: BrowserModel) -> [String] {
        if let fetching = model.branchLook.fetching { return !fetching.isRunning && !fetching.isAgain ? [] : fetching.words }
        guard let found = model.branch, !listed.isRunning else { return ["Looking…"] }
        // Without files, the message in their place says why.
        guard let changes = found.changes, !changes.files.isEmpty else { return [] }
        return changes.facts(names: found.request != nil, uncommitted: found.isHere ? model.status?.changeCount ?? 0 : 0) + (found.request.map { ["Fetched " + $0.fetched.ago + "."] } ?? [])
    }

    /// Between two projects git takes a moment to answer. The sky waits for that, and does not clear up in between.
    func updateWeather(_ model: BrowserModel) {
        calming?.cancel()
        calming = nil
        let new = Weather(model.status)
        guard new == .still, model.status == nil, model.project?.isRepository == true else { onWeather?(new); return }
        calming = Task {
            try? await Task.sleep(for: .milliseconds(600))
            if !Task.isCancelled { onWeather?(.still) }
        }
    }

    /// How many match, beside the filter.
    func updateMatches(_ model: BrowserModel) {
        guard !filter.isHidden, model.isFiltering, model.phase == .ready else { return filter.show("", isBusy: false) }
        let matches = model.changes == nil ? model.items.count : model.items.eachOnce.count, count = matches.formatted()
        guard let search = model.search else { return filter.show("\(count) of \(model.unfilteredCount.formatted())", isBusy: false) }
        var text = matches == 1 ? "1 match" : "\(count) matches"
        if search.isRunning { text = "Searching…" }
        if search.isTruncated { text = "The first \(count) matches" }
        if !search.skipped.isEmpty {
            // Two by name, so the line stays short; the rest is in the tool tip.
            let more = search.skipped.count - 2
            text += " · Skipped " + search.skipped.prefix(2).joined(separator: ", ") + (more > 0 ? " and \(more) more" : "")
        }
        filter.show(text, isBusy: search.isRunning)
        if !search.skipped.isEmpty { filter.status.toolTip = "Not searched: " + search.skipped.joined(separator: ", ") }
    }

    /// The tab is closing.
    func stop() { calming?.cancel() }
}
