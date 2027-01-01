import AppKit
import FXCore

/// The storage view's place in the window: it lies over the list, counts what somebody asks to see, and keeps the counts of where they were.
///
/// Nothing is counted before the view is shown, and it stops as soon as the view or the place is left. The list behind keeps its rows, but nobody can choose any there.
final class StoragePlace: NSObject {
    /// Whose home it is: another one in pictures and checks.
    static var home = NSHomeDirectory()

    private let model: BrowserModel
    /// Puts the view into the window, once it is made.
    var onMake: ((StorageView) -> Void)?
    /// Other rows are chosen, or more is known about them.
    var onSelect: (() -> Void)?
    private(set) lazy var view = makeView()
    private(set) var isShown = false

    /// One place, as far as it is counted, and what somebody was looking at there.
    private struct Counted {
        /// As the tab has it. The count's own can be without a link in it.
        let path: String
        var count: StorageCount
        let id = UUID()
        /// What was in the Trash before it began, and so is not in it.
        let before: Set<Trashed>
        var ended: Date?
        /// Taken out of the count, by their paths.
        var trashed: [String: Trashed] = [:]
        /// No longer in the Trash, although the ledger has them: deleted there for good, or put back in Finder.
        var left: Set<Trashed> = []
        var kind: StorageKind?
        var chosen: [String] = []
    }
    private var here: Counted?
    /// By path, for going back. Only finished ones.
    private var earlier: [String: Counted] = [:]
    private var order: [String] = []
    private var task: Task<Void, Never>?
    /// To be chosen as soon as they have a row, such as the folder somebody came up from.
    private var wanted: Set<String> = []

    init(_ model: BrowserModel) {
        self.model = model
        super.init()
        for (name, object) in [(OperationCenter.didChange, nil), (NSApplication.didBecomeActiveNotification, NSApp)] as [(Notification.Name, Any?)] {
            NotificationCenter.default.addObserver(self, selector: #selector(filesMayHaveChanged), name: name, object: object)
        }
    }

    private func makeView() -> StorageView {
        let made = StorageView(home: Self.home)
        made.onSelect = { [weak self] in self?.selected() }
        made.onCountAsked = { [weak self] in
            Settings.countsAsked = true
            // Counts from before are without them.
            self?.earlier = [:]
            self?.countAgain()
        }
        onMake?(made)
        return made
    }

    // MARK: Showing it

    func show(_ shows: Bool) {
        guard shows != isShown else { return }
        isShown = shows
        view.isHidden = !shows
        if shows { arrive() } else { leave() }
        view.window?.recalculateKeyViewLoop()
    }

    /// Another place, or the same with something to select. Known ones aren't counted again.
    func arrive() {
        guard isShown else { return }
        let path = model.path
        if here?.path != path {
            remember()
            stop()
            if let known = earlier[path] {
                here = known
                view.show(known.count, at: known.ended)
                view.choose(known.kind)
                follow()
            } else { begin(path) }
        }
        choose(model.history.current.view.selection)
        let chosen = Set(here?.chosen ?? [])
        // Several could be chosen, from anywhere below, and a tab's history only knows those directly in the folder.
        if wanted.isSubset(of: chosen) { wanted = chosen; select() }
    }

    /// By their names, directly in this folder, such as the one somebody came up from.
    func choose(_ names: Set<String>) {
        let path = model.path
        wanted = Set(names.map { (path == "/" ? "" : path) + "/" + $0 })
        select()
    }

    /// Whoever asks for the view after a while wants to know how it is now, unlike somebody who only goes back.
    func forgetOld() { if let ended = earlier[model.path]?.ended, Date.now.timeIntervalSince(ended) > 60 { earlier[model.path] = nil } }

    /// ⌘R.
    func countAgain() {
        guard isShown else { return }
        earlier[model.path] = nil
        let chosen = Set(view.selectedPaths)
        begin(model.path)
        wanted = chosen
    }

    /// A folder was read, in whichever view. If macOS asks about it, the answer was yes, and a count can include it from now on.
    static func wasRead(_ path: String) { if StoragePlaces.isSettledByReading(path, home: home) { Settings.foldersRead.insert(path) } }

    /// The folder was read, or can't be any more.
    func folderWasRead() {
        guard isShown else { return }
        switch model.phase {
        case .failed(let error) where model.path != TrashPlace.path:
            stop()
            here = nil
            view.show(.failed(error), at: model.path)
        // It is there again.
        case .ready: if here == nil, case .failed = view.problem { begin(model.path) }
        default: break
        }
    }

    private func leave() {
        remember()
        stop()
        here = nil
    }

    // MARK: What is chosen

    /// More about the chosen rows than the count knows, such as when they changed.
    private var read: [String: FileItem] = [:]
    private var reading: Task<Void, Never>?

    /// With full paths, and only what has a row that somebody sees.
    var selectedItems: [FileItem] { isShown ? view.selectedItems.map { read[$0.path] ?? $0 } : [] }
    /// Of those directly in this folder, also while the row is still being counted. For showing them in another view, and never for an action.
    var names: Set<String> { Set((selectedItems.map(\.path) + wanted).filter { PathTools.parent(of: $0) == model.path }.map(PathTools.name)) }

    private func selected() {
        reading?.cancel()
        read = [:]
        onSelect?()
        let paths = view.selectedPaths
        guard !paths.isEmpty else { return }
        reading = Task { [weak self] in
            let found = await Self.items(paths)
            guard !Task.isCancelled, let self, view.selectedPaths == paths else { return }
            read = Dictionary(found.map { ($0.path, $0) }, uniquingKeysWith: { $1 })
            onSelect?()
        }
    }

    @concurrent private static func items(_ paths: [String]) async -> [FileItem] { paths.compactMap(FolderReader.item) }

    /// The tab is closing.
    func stop() {
        task?.cancel()
        task = nil
    }

    private func remember() {
        guard var here, here.ended != nil else { return }
        (here.kind, here.chosen) = (view.kind, view.selectedPaths)
        let path = here.path
        earlier[path] = here
        order = order.filter { $0 != path } + [path]
        // Each can have some thousand rows.
        while order.count > 20 { earlier[order.removeFirst()] = nil }
    }

    // MARK: Counting

    var isCounting: Bool { task.map { !$0.isCancelled } == true && here != nil && here?.ended == nil }

    private func begin(_ path: String) {
        stop()
        if path == TrashPlace.path {
            here = nil
            return view.show(.notCounted("What is in the Trash takes up space until you empty it."), at: path)
        }
        // Never the real home in a test or a picture: macOS would ask about it, on the screen of whoever sits there.
        if Settings.isEphemeral, path == "/" || (NSHomeDirectory() + "/").hasPrefix(path + "/") {
            here = nil
            return view.show(.notCounted("This is a test."), at: path)
        }
        let new = Counted(path: path, count: .nothing(at: path), before: Set(OperationCenter.shared.ledger.trashed))
        here = new
        view.show(new.count)
        let counter = StorageCounter(places: StoragePlaces(home: Self.home, opens: Settings.countsAsked ? .all : .only(Settings.foldersRead)))
        task = Task { [weak self] in
            do {
                let count = try await counter.count(path) { count in Task { @MainActor in self?.take(count, new.id) } }
                self?.take(count, new.id)
            } catch {
                guard !Task.isCancelled, let self, here?.id == new.id else { return }
                here = nil
                view.show(Self.problem(error, at: path), at: path)
            }
        }
    }

    /// - Parameter id: which count it is from. One that was left can still have something on its way.
    func take(_ count: StorageCount, _ id: UUID) {
        guard isShown, here?.id == id, here?.ended == nil else { return }
        here?.count = count
        here?.trashed = [:]
        if count.isFinished { here?.ended = .now }
        follow(always: true)
        select()
    }

    private func select() {
        guard !wanted.isEmpty else { return }
        // Whoever has chosen something meanwhile knows better.
        guard view.selectedPaths.isEmpty else { wanted = []; return }
        let found = wanted.intersection(view.rows.map(\.path))
        if !found.isEmpty { view.select(found) }
        if !found.isEmpty || here?.ended != nil { wanted = [] }
    }

    private static func problem(_ error: any Error, at path: String) -> FolderState {
        switch error {
        case StorageProblem.notOpened(_, .refused): .failed(.noPermission(byPrivacySettings: false))
        case StorageProblem.notOpened(_, .ownCopies): .notCounted("These are FXer’s own copies for reviewing changes. They share their space with your files.")
        case StorageProblem.notOpened: .notCounted("“\(PathTools.name(of: path))” holds other apps’ private data, and macOS would ask you about it again and again.")
        case let error as ListingError: .failed(error)
        default: .failed(.other(code: EIO))
        }
    }

    // MARK: The Trash

    /// What went into the Trash or came back since, whoever did it and in whichever window: the ledger of Undo knows.
    @objc private func filesMayHaveChanged() {
        guard isShown, OperationCenter.shared.active.isEmpty else { return }
        // The ledger is written right after this is said.
        Task { follow() }
    }

    private func follow(always: Bool = false) {
        guard isShown, let before = here?.count else { return }
        applyLedger()
        if let here, always || here.count != before { view.show(here.count, at: here.ended) }
        if here?.ended != nil { lookIntoTrash() }
    }

    private func applyLedger() {
        guard var now = here else { return }
        let steps = OperationCenter.shared.ledger.trashed.filter { !now.before.contains($0) }
        let there = Dictionary(steps.map { ($0.path, $0) }, uniquingKeysWith: { $1 })
        // What holds others first, or they have nowhere to go.
        for path in now.trashed.keys.sorted(by: { $0.utf8.count < $1.utf8.count }) where there[path] != now.trashed[path] {
            now.count.putBack(path)
            now.trashed[path] = nil
        }
        for step in steps where there[step.path] == step && now.trashed[step.path] == nil && !now.left.contains(step) {
            if now.count.moveToTrash(step.path) { now.trashed[step.path] = step }
        }
        here = now
    }

    /// Somebody may have emptied it, here or in Finder, or put something back there.
    private func lookIntoTrash() {
        guard let now = here, !now.trashed.isEmpty else { return }
        Task { [weak self] in
            let (found, room) = await Self.look(for: Array(now.trashed.values), disk: now.count.root)
            self?.trashWasSeen(of: now, found, room)
        }
    }

    /// Undo takes things out of the Trash before the ledger says so, and that is neither emptying it nor Finder's Put Back. Once it is done, `follow` looks again.
    private func trashWasSeen(of now: Counted, _ found: [Trashed: Trashed.Whereabouts], _ room: DiskRoom?) {
        guard isShown, OperationCenter.shared.active.isEmpty else { return }
        // Nothing to do, which is nearly always.
        let returned = now.trashed.values.filter { found[$0] == .returned }, others = now.trashed.values.filter { found[$0] != .returned }
        // Said only when macOS says that nothing of it is there any more.
        let isEmptied = !others.isEmpty && others.allSatisfy { found[$0] == .gone }
        guard !returned.isEmpty || isEmptied else { return }
        applyLedger()
        guard here?.id == now.id, here?.trashed == now.trashed else { return follow(always: true) }
        // What holds others first, or they have nowhere to go.
        for item in returned.sorted(by: { $0.path.utf8.count < $1.path.utf8.count }) {
            here?.count.putBack(item.path)
            here?.trashed[item.path] = nil
            here?.left.insert(item)
        }
        if isEmptied {
            here?.left.formUnion(others)
            here?.trashed = [:]
            here?.count.trashWasEmptied(room)
        }
        if let here { view.show(here.count, at: here.ended) }
    }

    #if DEBUG || FXER_TOOLS
    /// As when it looked into the Trash just now, and nothing was there.
    func foundTrashEmptyForTest() { if let here { trashWasSeen(of: here, Dictionary(uniqueKeysWithValues: here.trashed.values.map { ($0, .gone) }), nil) } }
    #endif

    @concurrent private static func look(for items: [Trashed], disk root: String) async -> ([Trashed: Trashed.Whereabouts], DiskRoom?) {
        let found = Dictionary(items.map { ($0, $0.whereabouts()) }, uniquingKeysWith: { $1 })
        return (found, found.values.contains(.gone) ? DiskRoom.of(root) : nil)
    }
}
