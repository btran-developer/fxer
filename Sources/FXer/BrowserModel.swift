import Foundation
import FXCore

protocol BrowserModelDelegate: AnyObject {
    /// Asked just before leaving a folder.
    func currentViewState() -> NavigationHistory.ViewState
    func locationDidChange()
    func contentDidChange(_ change: BrowserModel.Change)
    /// The same rows, but git or the project have news.
    func projectDidChange()
}

/// What one tab shows. Owns navigation, loading and live updates; knows nothing about views.
final class BrowserModel {
    enum Phase: Equatable {
        case loading, ready
        case failed(ListingError)
    }

    enum Change {
        /// A different folder is ready (or failed): restore this selection and scroll position.
        case arrived(NavigationHistory.ViewState)
        /// The same folder with different rows: keep what the user was looking at.
        /// `selecting` names what an operation just produced.
        case updated(selecting: Set<String>?)
        /// Another filter: show the best place to go on from, which is the top.
        case filtered
        /// Reading takes long enough that the old rows should make way for a spinner.
        case slow
    }

    weak var delegate: BrowserModelDelegate?

    private(set) var history: NavigationHistory
    private(set) var phase = Phase.loading
    /// The rows on screen: sorted, hidden ones left out unless asked for.
    private(set) var items: [FileItem] = []
    private(set) var hiddenCount = 0
    private(set) var order = Settings.order

    private(set) var filterText = ""
    private(set) var includesSubfolders = false
    /// Not nil while the rows come from subfolders too.
    private(set) var search: SearchState?
    struct SearchState {
        var items: [FileItem] = []
        var skipped: [String] = []
        var isRunning = true
        var isTruncated = false
    }

    // MARK: Project state

    nonisolated enum ChangeScope {
        case sinceCommit, lastHour, lastDay, sinceLooked, answers, branch
        /// Compared with the copies that FXer keeps, and not by git or by date.
        var isKept: Bool { self == .sinceLooked || self == .answers }
    }

    private(set) var project: ProjectInfo?
    private(set) var repository: Repository?
    /// Generated folders, folded into one row at the end.
    private(set) var quiet: [FileItem] = []
    /// Not nil while the rows are what changed in the project, and not the folder.
    private(set) var changes: ChangeState?
    struct ChangeState {
        var scope: ChangeScope
        var items: [FileItem] = []
        var isRunning = true
    }
    private var changeTask: Task<Void, Never>?
    /// For the branch among the lists of changes.
    let branchLook = BranchLook()
    var branch: BranchLook.Found? { branchLook.found(in: project) }
    var status: GitStatus? { repository?.status }
    /// The folder around this one whose files are kept as they were last seen.
    private(set) var kept: KeptFolder?
    /// The next row, once those that are about to leave the list have left.
    private var selectionAfterwards: (leaving: Set<String>, next: String)?

    /// How many there would be without a filter. Among changes these are files, as in the footer.
    private(set) var unfilteredCount = 0

    private var allItems: [FileItem] = []
    private var shownProject: ProjectInfo?
    private var subfolders: SubfolderSearch?
    private var searchTask: Task<Void, Never>?
    private var loadTask: Task<Void, Never>?
    private var watcher: FolderWatcher?
    private var pace = Pace()
    private var pacedTask: Task<Void, Never>?
    /// Something else keeps changing this folder.
    var isBusy: Bool { pace.isBusy }
    private var needsUpdate = false
    private var wantedSelection: Set<String>?

    var path: String { history.current.path }
    var parentPath: String? { PathTools.parent(of: path) }

    /// - Parameter view: what to put back once the folder is read.
    init(path: String, view: NavigationHistory.ViewState = .init()) {
        history = NavigationHistory(path)
        history.save(view)
        NotificationCenter.default.addObserver(self, selector: #selector(repositoryDidChange), name: Repository.didChange, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(branchesDidChange), name: Repository.branchesDidChange, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(keptDidChange), name: KeptFolder.didChange, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(keptFoldersDidChange), name: Looking.didChange, object: nil)
    }

    /// The tab is closing.
    func stop() {
        loadTask?.cancel()
        watcher = nil
        pacedTask?.cancel()
        pacedTask = nil
        stopSearch()
        changeTask?.cancel()
        branchLook.stop()
        setProject(nil)
        setKept(nil)
    }

    // MARK: Navigation

    func start() { arrive() }

    func open(_ path: String, selecting names: Set<String> = []) {
        guard path != self.path else {
            if names.isEmpty { refresh() } else { arrive(selecting: names) }
            return
        }
        leave()
        history.visit(path)
        if !names.isEmpty { history.save(.init(selection: names)) }
        arrive()
    }

    func goBack() {
        leave()
        if history.goBack() { arrive() }
    }

    func goForward() {
        leave()
        if history.goForward() { arrive() }
    }

    func goUp() {
        // Select the folder we came out of, so going up and back down is one key each.
        if let parentPath { open(parentPath, selecting: [PathTools.name(of: path)]) }
    }

    private func leave() {
        // While loading, the view still belongs to an earlier folder.
        if phase != .loading, let state = delegate?.currentViewState() { history.save(state) }
    }

    private func arrive(selecting names: Set<String>? = nil) {
        if let names { history.save(.init(selection: names)) }
        phase = .loading
        needsUpdate = false
        pace = Pace()
        pacedTask?.cancel()
        pacedTask = nil
        wantedSelection = nil
        filterText = ""
        includesSubfolders = false
        stopSearch()
        stopChanges()
        let path = path
        watcher = FolderWatcher(path: path) { [weak self] _ in
            Task { @MainActor in self?.folderDidChange(path) }
        }
        delegate?.locationDidChange()
        load(arriving: true)
    }

    // MARK: Loading

    func refresh() {
        searchAgain()
        repository?.refresh(because: "asked to, or FXer came to the front")
        kept?.refresh()
        if changes != nil { loadChanges() }
        if phase == .loading { needsUpdate = true } else { load(arriving: false) }
    }

    /// After an operation: show its results, if they landed in this folder.
    func refresh(selecting paths: [String]) {
        let names = paths.filter { PathTools.parent(of: $0) == path }.map(PathTools.name)
        if !names.isEmpty { wantedSelection = Set(names) }
        refresh()
    }

    private func folderDidChange(_ changed: String) {
        guard changed == path, pacedTask == nil else { return }
        let wait = pace.wait()
        guard wait > .zero else { return follow() }
        pacedTask = Task {
            try? await Task.sleep(for: wait)
            guard !Task.isCancelled else { return }
            pacedTask = nil
            follow()
        }
    }

    /// Catches up with what others changed.
    private func follow() {
        searchAgain()
        if let scope = changes?.scope, scope == .lastHour || scope == .lastDay { loadChanges() }
        // One read at a time; changes during it are picked up by one more.
        if loadTask != nil { needsUpdate = true } else { load(arriving: false) }
    }

    /// The folder was read, also when it looks the same: permissions, for one, are not among its rows.
    var onRead: (() -> Void)?

    /// How long the old rows stay while a folder is read.
    static var patience = Duration.milliseconds(200)

    private func load(arriving: Bool) {
        loadTask?.cancel()
        let path = path, order = order, view = history.current.view
        loadTask = Task {
            let patience = arriving ? Task {
                try await Task.sleep(for: Self.patience)
                // Its time can be up while the folder has come, and then this would come after it, and empty the list for good.
                guard !Task.isCancelled, phase == .loading, self.path == path else { return }
                delegate?.contentDidChange(.slow)
            } : nil
            defer { patience?.cancel() }

            // Beside the reading, so that the header is there with the first rows and nothing jumps.
            let detection = Task { try await ProjectInfo.find(at: path) }
            let result: Result<[FileItem], ListingError>
            do {
                result = .success(try await FolderReader.load(path, order: order))
            } catch let error as ListingError {
                result = .failure(error)
            } catch {
                detection.cancel()
                return // Cancelled: whoever did that has started another load.
            }
            let found = await withTaskCancellationHandler { try? await detection.value } onCancel: { detection.cancel() }
            guard !Task.isCancelled else { return }
            patience?.cancel()
            loadTask = nil
            if case .success = result { setProject(found) } else { setProject(nil) }
            setKept(Looking.shared.folder(around: path, in: project))
            finish(result, arriving: arriving, view: view)
        }
    }

    private func finish(_ result: Result<[FileItem], ListingError>, arriving: Bool, view: NavigationHistory.ViewState) {
        let previous = phase, hadProject = shownProject
        shownProject = project
        switch result {
        case .success(let loaded):
            let unchanged = !arriving && previous == .ready && loaded == allItems
            phase = .ready
            // The rows of a list of changes have other keys, and what is selected there is decided by `loadChanges`.
            let wanted = arriving || changes != nil ? nil : wantedSelection
            if !arriving { wantedSelection = nil }
            if !unchanged || wanted != nil {
                allItems = loaded
                applyFilter()
                delegate?.contentDidChange(arriving ? .arrived(view) : .updated(selecting: wanted))
            } else if hadProject != project {
                applyFilter()
                delegate?.contentDidChange(.updated(selecting: nil))
            }
        case .failure(let error):
            phase = .failed(error)
            allItems = []
            applyFilter()
            if arriving || previous != phase { delegate?.contentDidChange(.arrived(.init())) }
        }
        onRead?()
        if needsUpdate {
            needsUpdate = false
            load(arriving: false)
        }
    }

    private func applyFilter() {
        let filter = NameFilter(filterText)
        if let changes {
            quiet = []
            hiddenCount = 0
            unfilteredCount = changes.items.eachOnce.count
            items = filter.isEmpty ? changes.items : changes.items.filter { filter.matches($0.name) }
            return
        }
        let quietNames = quietNames()
        let isCalm = project != nil && Settings.quietFolders
        let shown = allItems.filter {
            Settings.showsHidden || !$0.isHidden || (isCalm && (quietNames.contains($0.name) || QuietFolders.isUsefulHidden($0.name)))
        }
        hiddenCount = allItems.count - shown.count
        unfilteredCount = shown.count
        if !filter.isEmpty {
            // Someone who types a name wants it found, folded away or not.
            quiet = []
            items = search?.items ?? shown.filter { filter.matches($0.name) }
        } else {
            quiet = quietNames.isEmpty ? [] : shown.filter { quietNames.contains($0.name) }
            items = quietNames.isEmpty ? shown : shown.filter { !quietNames.contains($0.name) }
        }
    }

    // MARK: Project

    private func setProject(_ new: ProjectInfo?) {
        let old = repository
        project = new
        let next = new.flatMap(Repository.at)
        guard next !== old else { return }
        if let new { next?.attach(new) }
        repository = next
        old?.detach()
    }

    private func setKept(_ new: KeptFolder?) {
        guard new !== kept else { return }
        let old = kept
        kept = new
        new?.attach()
        old?.detach()
    }

    @objc private func keptFoldersDidChange() {
        guard phase == .ready else { return }
        setKept(Looking.shared.folder(around: path, in: project))
        keptChanged()
    }

    @objc private func keptDidChange(_ notification: Notification) {
        if notification.object as AnyObject? === kept, phase == .ready { keptChanged() }
    }

    private func keptChanged() {
        if changes?.scope.isKept == true { loadChanges() } else { delegate?.projectDidChange() }
    }

    /// `src/` for a folder in the repository, empty at its top.
    private var prefix: String {
        guard let project, let inside = PathFormats.relative(path, to: project.root), inside != "." else { return "" }
        return inside + "/"
    }

    private func quietNames() -> Set<String> {
        guard let project, Settings.quietFolders else { return [] }
        let folders = allItems.lazy.filter { $0.isFolder && $0.link == .none && QuietFolders.isKnown($0.name) }.map(\.name)
        guard !folders.isEmpty else { return [] }
        return QuietFolders.find(in: Array(folders), stacks: Stack.detect(in: allItems.lazy.map(\.name)), prefix: prefix, git: project.isRepository ? status : nil)
    }

    @objc private func repositoryDidChange(_ notification: Notification) {
        guard notification.object as AnyObject? === repository, phase == .ready else { return }
        if changes?.scope.isKept == true { delegate?.projectDidChange(); return }
        if changes != nil { return loadChanges() }
        let before = quiet.map(\.name)
        applyFilter()
        if quiet.map(\.name) != before { delegate?.contentDidChange(.updated(selecting: nil)) } else { delegate?.projectDidChange() }
    }

    /// Somebody committed, fetched or switched, maybe in another worktree. That can be about the branch on show without a word in this one's status.
    @objc private func branchesDidChange(_ notification: Notification) {
        guard notification.object as AnyObject? === repository, phase == .ready, let scope = changes?.scope else { return }
        if scope == .branch { loadChanges() } else { countBranch() }
    }

    func quietSettingDidChange() {
        guard phase == .ready else { return }
        applyFilter()
        delegate?.contentDidChange(.updated(selecting: nil))
    }

    /// What git says about a row. A folder has no letter of its own, but may have changes inside.
    func gitMark(for item: FileItem) -> (kind: ChangeKind?, hasChangesInside: Bool, isIgnored: Bool) {
        if let change = item.change { return (change.section == .recent ? nil : change.kind, false, false) }
        guard let project, let status, let path = PathFormats.relative(item.path, to: project.root) else { return (nil, false, false) }
        return (status.mark(path), item.isFolder && status.hasChanges(below: path), status.isIgnored(path))
    }

    // MARK: What changed

    /// What Review Changes is about here, kept or not yet: the project, or else the folder.
    var lookedRoot: String { kept?.root ?? project?.root ?? path }

    /// What is on show when it isn't in the folder: another branch, or a merge request.
    var away: AwaySubject? {
        guard changes?.scope == .branch, let project, let branch, !branch.isHere else { return nil }
        return AwaySubject(branch.request.map { .request(remote: $0.remote, number: $0.number) } ?? .branch(branch.branch), in: BranchLook.place(of: project))
    }

    /// Whose comments are on show.
    var commentsRoot: String { away?.key ?? lookedRoot }

    /// What there is to choose from here, in the order of the switch.
    var changeScopes: [ChangeScope] {
        let recent: [ChangeScope] = project.map { [$0.isRepository ? .sinceCommit : changes?.scope == .lastDay ? .lastDay : .lastHour] } ?? []
        let hasAnswers = changes?.scope == .answers || !Comments.shared.of(lookedRoot).listed.isEmpty
        let hasBranch = changes?.scope == .branch || status?.commit != nil
        return recent + [.sinceLooked] + (hasAnswers ? [.answers] : []) + (hasBranch ? [.branch] : [])
    }

    /// The one used last, unless it is empty and the other isn't.
    static func usualChanges(first: ChangeScope, uncommitted: Int?, toReview: Int?, reviewsFirst: Bool) -> ChangeScope {
        if uncommitted == 0 { return .sinceLooked }
        return toReview == 0 || !reviewsFirst ? first : .sinceLooked
    }

    /// Opening the other one, because this is empty, is nobody's choice, so it isn't remembered as one.
    func showUsualChanges() {
        let first = changeScopes[0], chosen = Settings.reviewsFirst
        let uncommitted = first == .sinceCommit ? status.map { $0.changeCount + $0.unsureCount } : nil
        showChanges(kept == nil ? first : Self.usualChanges(first: first, uncommitted: uncommitted, toReview: kept?.look?.changes.count, reviewsFirst: chosen))
        Settings.reviewsFirst = chosen
    }

    func showChanges(_ scope: ChangeScope) {
        guard project != nil || scope.isKept else { return }
        if scope != .branch { Settings.reviewsFirst = scope.isKept }
        if scope != .answers { leaveAnswers() }
        filterText = ""
        includesSubfolders = false
        stopSearch()
        changes = ChangeState(scope: scope)
        applyFilter()
        delegate?.contentDidChange(.filtered)
        loadChanges()
    }

    /// With the last comment settled, the round is over once somebody leaves it.
    private func leaveAnswers() {
        guard changes?.scope == .answers, let kept, kept.look?.round != nil, Comments.shared.of(kept.root).listed.isEmpty else { return }
        kept.forget(asked: [], ends: true)
    }

    func endChanges() {
        guard changes != nil else { return }
        leaveAnswers()
        stopChanges()
        filterText = ""
        applyFilter()
        delegate?.contentDidChange(.filtered)
    }

    /// The files that a branch changes. Nil is the one that is checked out.
    func showBranch(_ reference: String?) {
        guard project?.isRepository == true else { return }
        branchLook.cancelFetching()
        branchLook.picked = reference == status?.branch.map { "refs/heads/" + $0 } ? nil : reference.map { .branch($0) }
        showChanges(.branch)
    }

    /// One that was fetched before, into what somebody chose for it.
    func showRequest(_ request: ForgeRequest) {
        guard let project else { return }
        branchLook.cancelFetching()
        branchLook.picked = .request(withChosenTarget(request, project))
        showChanges(.branch)
    }

    private func withChosenTarget(_ request: ForgeRequest, _ project: ProjectInfo) -> ForgeRequest {
        var request = request
        if let chosen = Settings.branchTargets.target(of: request.key, in: BranchLook.place(of: project)) { request.into = chosen }
        return request
    }

    /// Goes online: only for a person who just asked for it.
    func fetch(_ wish: ForgeWish) {
        guard let project else { return }
        // Whoever reads one of its files stays there. Emptied for a moment, the list would begin with its first one.
        let isAgain = branchLook.isOnShow(wish, in: project) && changes?.scope == .branch && changes?.isRunning == false
        branchLook.fetch(wish, project) { [weak self] isDone in
            guard let self, changes?.scope == .branch else { return }
            // The message in place of the files, or the files themselves.
            if isDone, !isAgain { return showChanges(.branch) }
            delegate?.projectDidChange()
            if isDone { loadChanges() }
        }
        if isAgain { delegate?.projectDidChange() } else { showChanges(.branch) }
    }

    func stopFetching() {
        let isAgain = branchLook.fetching?.isAgain == true
        branchLook.cancelFetching()
        guard changes?.scope == .branch else { return }
        if isAgain, changes?.isRunning == false { delegate?.projectDidChange() } else { showChanges(.branch) }
    }

    /// Remembered for this branch, unless it is the one that FXer would take anyway.
    func setTarget(_ reference: String, usual: String?) {
        guard let project, let branch else { return }
        if var request = branch.request {
            request.into = String(reference.dropFirst("refs/remotes/\(request.remote)/".count))
            Settings.branchTargets.choose(request.into, for: request.key, in: BranchLook.place(of: project))
            branchLook.picked = .request(request)
        } else {
            Settings.branchTargets.choose(reference == usual ? nil : reference, for: branch.branch, in: BranchLook.place(of: project))
        }
        showChanges(.branch)
    }

    private func countBranch() {
        guard let project, let status, status.commit != nil else { return }
        branchLook.count(project, status) { [weak self] in if self?.changes != nil { self?.delegate?.projectDidChange() } }
    }

    private func stopChanges() {
        branchLook.stop()
        changeTask?.cancel()
        changeTask = nil
        changes = nil
        selectionAfterwards = nil
    }

    /// Before marking or putting back: the row that takes the place of these. Empty when some of them stay after all.
    func selectNext(after leaving: Set<String>) {
        selectionAfterwards = nil
        guard let last = items.lastIndex(where: { leaving.contains($0.key) }) else { return }
        let next = items[(last + 1)...].first { !leaving.contains($0.key) } ?? items[..<last].last { !leaving.contains($0.key) }
        selectionAfterwards = next.map { (leaving, $0.key) }
    }

    /// Comments that somebody can be done with: an agent answered, or something changed, and no reply waits.
    var answered: Set<UUID> { Set((changes?.items ?? []).compactMap(\.change?.answer).filter { $0.state != .waiting && ($0.comment.said != nil || $0.state.isChange) }.map(\.comment.id)) }

    func commentsDidChange() { if changes?.scope == .answers { loadChanges() } }

    private func loadChanges() {
        guard let scope = changes?.scope, let root = scope.isKept ? kept?.root ?? path : project?.root else { return }
        if scope == .sinceCommit || scope == .branch, status == nil { return } // Git is still reading, and tells when it is done.
        changeTask?.cancel()
        if scope == .branch { return loadBranch() }
        countBranch()
        // Still copying, or its first look isn't over. It tells when it is.
        if scope.isKept, let kept, kept.look == nil, kept.phase == .ready { return }
        let order = order
        let look = kept?.look, asked = kept == nil ? [] : Comments.shared.of(root).listed
        let listed = (scope == .sinceLooked ? kept?.look?.changes ?? [] : status?.changes ?? []).prefix(5_000)
        changeTask = Task {
            let stop = Flag()
            let items = await withTaskCancellationHandler {
                await withCheckedContinuation { continuation in
                    DispatchQueue.global(qos: .userInitiated).async {
                        if scope == .answers {
                            let rows = Answer.rows(asked, look, in: root)
                            let others = order.sorted(Answer.others(look, besides: rows).prefix(5_000).map { $0.item(in: root) })
                            return continuation.resume(returning: rows.map { $0.item(in: root) } + others)
                        }
                        guard scope == .sinceCommit || scope == .sinceLooked else {
                            let since = Date.now - (scope == .lastHour ? 3_600 : 86_400)
                            let found = RecentFiles.find(in: root, since: since, isCancelled: { stop.isSet })
                            return continuation.resume(returning: found.map { $0.item(in: root) })
                        }
                        let sorted = order.sorted(listed.map { $0.item(in: root) })
                        // By group, and within each in the order of the list.
                        continuation.resume(returning: ChangeSection.allCases.flatMap { section in sorted.filter { $0.change?.section == section } })
                    }
                }
            } onCancel: { stop.set() }
            if !Task.isCancelled { put(items) }
        }
    }

    private func loadBranch() {
        guard let project, let status else { return }
        let order = order
        changeTask = Task { if let items = await branchLook.load(project, status, order), !Task.isCancelled { put(items) } }
    }

    private func put(_ items: [FileItem]) {
        guard changes != nil else { return }
        let isFirst = changes?.isRunning == true
        changes?.items = items
        changes?.isRunning = false
        applyFilter()
        // Only once the rows it takes the place of are gone.
        var wanted: Set<String>?
        if let after = selectionAfterwards, !items.contains(where: { after.leaving.contains($0.key) }) {
            if items.contains(where: { $0.key == after.next }) { wanted = [after.next] }
            selectionAfterwards = nil
        }
        delegate?.contentDidChange(isFirst ? .filtered : .updated(selecting: wanted))
    }

    // MARK: Filtering

    var isFiltering: Bool { !NameFilter(filterText).isEmpty }

    func setFilter(_ text: String, subfolders wanted: Bool) {
        guard text != filterText || wanted != includesSubfolders else { return }
        filterText = text
        let wanted = wanted && changes == nil // Those come from everywhere already.
        includesSubfolders = wanted
        if wanted, isFiltering {
            // The rows of the last search stay until the first new ones are there.
            search = SearchState(items: search?.items ?? items)
            startSearch(after: .milliseconds(80))
        } else {
            stopSearch()
        }
        applyFilter()
        if phase == .ready { delegate?.contentDidChange(.filtered) }
    }

    private func stopSearch() {
        searchTask?.cancel()
        searchTask = nil
        search = nil
        if !includesSubfolders { subfolders = nil }
    }

    /// Something changed on the disk, so what was read before no longer counts.
    private func searchAgain() {
        guard search != nil else { return }
        subfolders = nil
        startSearch(after: .milliseconds(150))
    }

    private func startSearch(after delay: Duration) {
        searchTask?.cancel()
        search?.isRunning = true
        let worker = subfolders ?? SubfolderSearch(root: path, includesHidden: Settings.showsHidden)
        subfolders = worker
        let filter = NameFilter(filterText), order = order
        searchTask = Task {
            // Letters typed in quick succession are one search.
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            let updates = AsyncStream<SubfolderSearch.Update> { continuation in
                let stop = Flag()
                continuation.onTermination = { _ in stop.set() }
                DispatchQueue.global(qos: .userInitiated).async {
                    worker.run(filter, order: order, isCancelled: { stop.isSet }) { continuation.yield($0) }
                    continuation.finish()
                }
            }
            for await update in updates {
                guard !Task.isCancelled, search != nil else { return }
                search = SearchState(items: update.items, skipped: update.skipped, isRunning: !update.isFinished, isTruncated: update.isTruncated)
                applyFilter()
                delegate?.contentDidChange(.updated(selecting: nil))
            }
        }
    }

    // MARK: Presentation

    func hiddenSettingDidChange() {
        guard phase == .ready else { return }
        searchAgain()
        applyFilter()
        delegate?.contentDidChange(.updated(selecting: nil))
    }

    func setOrder(_ new: ItemOrder) {
        guard new != order else { return }
        order = new
        Settings.order = new
        if search != nil { startSearch(after: .zero) }
        if changes != nil { loadChanges() }
        // A running load would come back in the old order.
        if loadTask != nil { return load(arriving: phase == .loading) }
        guard phase == .ready else { return }
        let items = allItems
        loadTask = Task {
            guard let sorted = try? await FolderReader.sort(items, order: new), !Task.isCancelled else { return }
            loadTask = nil
            finish(.success(sorted), arriving: false, view: .init())
        }
    }
}
