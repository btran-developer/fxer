import Foundation
import FXCore

protocol BrowserModelDelegate: AnyObject {
    /// Asked just before leaving a folder.
    func currentViewState() -> NavigationHistory.ViewState
    func locationDidChange()
    func contentDidChange(_ change: BrowserModel.Change)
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

    private var allItems: [FileItem] = []
    private var loadTask: Task<Void, Never>?
    private var watcher: FolderWatcher?
    private var needsUpdate = false
    private var wantedSelection: Set<String>?

    var path: String { history.current.path }
    var parentPath: String? { PathTools.parent(of: path) }

    init(path: String) { history = NavigationHistory(path) }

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
        wantedSelection = nil
        let path = path
        watcher = FolderWatcher(path: path) { [weak self] in
            Task { @MainActor in self?.folderDidChange(path) }
        }
        delegate?.locationDidChange()
        load(arriving: true)
    }

    // MARK: Loading

    func refresh() {
        if phase == .loading { needsUpdate = true } else { load(arriving: false) }
    }

    /// After an operation: show its results, if they landed in this folder.
    func refresh(selecting paths: [String]) {
        let names = paths.filter { PathTools.parent(of: $0) == path }.map(PathTools.name)
        if !names.isEmpty { wantedSelection = Set(names) }
        refresh()
    }

    private func folderDidChange(_ changed: String) {
        guard changed == path else { return }
        // One read at a time; changes during it are picked up by one more.
        if loadTask != nil { needsUpdate = true } else { load(arriving: false) }
    }

    private func load(arriving: Bool) {
        loadTask?.cancel()
        let path = path, order = order, view = history.current.view
        loadTask = Task {
            let patience = arriving ? Task {
                try await Task.sleep(for: .milliseconds(200))
                delegate?.contentDidChange(.slow)
            } : nil
            defer { patience?.cancel() }

            let result: Result<[FileItem], ListingError>
            do {
                result = .success(try await FolderReader.load(path, order: order))
            } catch let error as ListingError {
                result = .failure(error)
            } catch {
                return // Cancelled: whoever did that has started another load.
            }
            guard !Task.isCancelled else { return }
            patience?.cancel()
            loadTask = nil
            finish(result, arriving: arriving, view: view)
        }
    }

    private func finish(_ result: Result<[FileItem], ListingError>, arriving: Bool, view: NavigationHistory.ViewState) {
        let previous = phase
        switch result {
        case .success(let loaded):
            let unchanged = !arriving && previous == .ready && loaded == allItems
            phase = .ready
            let wanted = arriving ? nil : wantedSelection
            if !arriving { wantedSelection = nil }
            if !unchanged || wanted != nil {
                allItems = loaded
                applyFilter()
                delegate?.contentDidChange(arriving ? .arrived(view) : .updated(selecting: wanted))
            }
        case .failure(let error):
            phase = .failed(error)
            allItems = []
            applyFilter()
            if arriving || previous != phase { delegate?.contentDidChange(.arrived(.init())) }
        }
        if needsUpdate {
            needsUpdate = false
            load(arriving: false)
        }
    }

    private func applyFilter() {
        let visible = allItems.filter { !$0.isHidden }
        hiddenCount = allItems.count - visible.count
        items = Settings.showsHidden ? allItems : visible
    }

    // MARK: Presentation

    func hiddenSettingDidChange() {
        guard phase == .ready else { return }
        applyFilter()
        delegate?.contentDidChange(.updated(selecting: nil))
    }

    func setOrder(_ new: ItemOrder) {
        guard new != order else { return }
        order = new
        Settings.order = new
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
