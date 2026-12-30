import AppKit
import FXCore

/// One folder whose files are kept as they were last seen, shared by all tabs that show some of it.
final class KeptFolder {
    static let didChange = Notification.Name("KeptFolder.didChange")

    enum Phase: Equatable {
        /// How many files are copied, and of how many.
        case copying(Int, Int)
        case ready
        /// The folder or the copies can't be read.
        case unreadable
    }

    let root: String
    fileprivate(set) var phase: Phase
    /// The last answer, and nil before the first.
    private(set) var look: KeptCopies.Look?
    fileprivate(set) var entry: KeptFolders.Entry?
    fileprivate var copies: KeptCopies?
    fileprivate let stopper = Flag()
    private var users = 0
    private var watcher: FolderWatcher?
    fileprivate var work: Task<Void, Never>?
    private var needsAnother = false
    private var pace = Pace()

    fileprivate init(root: String) { self.root = root; phase = .copying(0, 0) }

    fileprivate init(_ entry: KeptFolders.Entry, _ copies: KeptCopies) {
        root = entry.root
        phase = .ready
        self.entry = entry
        self.copies = copies
    }

    fileprivate func begin(_ entry: KeptFolders.Entry, _ copies: KeptCopies) {
        self.entry = entry
        self.copies = copies
        phase = .ready
        if users > 0 { watch() }
    }

    func attach() {
        users += 1
        if users == 1, copies != nil { watch() }
    }

    func detach() {
        users -= 1
        guard users == 0 else { return }
        watcher = nil
        needsAnother = false
    }

    private func watch() {
        watcher = FolderWatcher(path: root, latency: 0.3, isRelevant: { !KeptCopies.isLeftOut($0) }) { [weak self] _ in Task { @MainActor in self?.refresh() } }
        refresh()
    }

    fileprivate func tell() { NotificationCenter.default.post(name: Self.didChange, object: self) }

    /// Between two looks, so that a folder that changes all the time costs little.
    static var leastRest = Duration.milliseconds(200)

    /// One look at a time. What happens meanwhile is covered by one more.
    func refresh() {
        guard users > 0, !stopper.isSet, let copies else { return }
        guard work == nil else { needsAnother = true; return }
        let wait = pace.wait(), stopper = stopper
        work = Task {
            if wait > .zero { try? await Task.sleep(for: wait) }
            let begin = ContinuousClock.now
            let new = await Looking.inBackground { copies.look(isCancelled: { stopper.isSet }) }
            let took = ContinuousClock.now - begin
            if !stopper.isSet { take(new) }
            try? await Task.sleep(for: max(Self.leastRest, took * 2))
            work = nil
            if needsAnother, users > 0 { needsAnother = false; refresh() }
        }
    }

    private func take(_ new: KeptCopies.Look?) {
        let now: Phase = new == nil ? .unreadable : .ready
        guard new != look || now != phase else { return }
        look = new
        phase = now
        tell()
    }

    /// Returns how many were taken as seen, or nil when it could not be saved. The list is up to date by then.
    func markSeen(_ changes: [ChangedFile]) async -> Int? {
        guard let copies else { return nil }
        let (count, new) = await Looking.inBackground { (copies.markSeen(changes), copies.look()) }
        take(new)
        return count
    }

    /// Notes how everything is now, because an agent is about to answer these comments.
    func beginRound(_ comments: [ReviewComment]) async -> Bool {
        guard let copies else { return false }
        let files = Dictionary(comments.map { ($0.id, $0.path) }) { $1 }
        let (done, new) = await Looking.inBackground { (copies.beginRound(files), copies.look()) }
        take(new)
        return done
    }

    func settle(_ paths: Set<String>) async {
        guard let copies, !paths.isEmpty else { return }
        take(await Looking.inBackground { _ = copies.settle(paths); return copies.look() })
    }

    func forget(asked ids: Set<UUID>, ends: Bool = false) {
        guard let copies, !ids.isEmpty || ends else { return }
        Task { take(await Looking.inBackground { copies.forget(asked: ids, ends: ends); return copies.look() }) }
    }

    func takeBackMark() async -> Bool {
        guard let copies else { return false }
        let (done, new) = await Looking.inBackground { (copies.takeBackMark(), copies.look()) }
        take(new)
        return done
    }
}

/// Which folders are kept. Nothing is, until somebody asks for it.
final class Looking {
    static let shared = Looking()
    /// Posted when a folder was added or removed.
    static let didChange = Notification.Name("Looking.didChange")

    /// Nil in test runs, unless they bring their own.
    private(set) var store: KeptFolders?
    private(set) var folders: [KeptFolder] = []
    /// Copying, looking and marking read many files, so not among the threads that all tasks share.
    private static let queue = DispatchQueue(label: "dev.btran.fxer.looking", qos: .userInitiated, attributes: .concurrent)

    static func inBackground<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { continuation in queue.async { continuation.resume(returning: work()) } }
    }

    func open(_ store: KeptFolders) async {
        self.store = store
        let entries = await Self.inBackground { store.tidy(); return store.all() }
        folders = entries.map { KeptFolder($0, store.copies(of: $0)) }
        NotificationCenter.default.post(name: Self.didChange, object: nil)
    }

    /// The closest one around a path.
    func folder(around path: String) -> KeptFolder? {
        folders.filter { path == $0.root || path.hasPrefix($0.root + "/") }.max { $0.root.utf8.count < $1.root.utf8.count }
    }

    /// The same, but never the one around a worktree: that holds nothing of it.
    func folder(around path: String, in project: ProjectInfo?) -> KeptFolder? { folder(around: path).flatMap { project?.isApart(from: $0.root) == true ? nil : $0 } }

    /// Returns what went wrong, in words.
    func keep(_ root: String) async -> String? {
        guard let store, !folders.contains(where: { $0.root == root }) else { return nil }
        let folder = KeptFolder(root: root), stopper = folder.stopper
        folders.append(folder)
        NotificationCenter.default.post(name: Self.didChange, object: nil)
        let result = await Self.inBackground {
            Result { try store.add(root, isCancelled: { stopper.isSet }) { done, total in
                Task { @MainActor in
                    guard case .copying = folder.phase else { return }
                    folder.phase = .copying(done, total)
                    folder.tell()
                }
            } }
        }
        switch result {
        case .success(let entry):
            folder.begin(entry, store.copies(of: entry))
            folder.tell()
            return nil
        case .failure(let error):
            folders.removeAll { $0 === folder }
            NotificationCenter.default.post(name: Self.didChange, object: nil)
            return switch error as? KeptCopies.Problem {
            case .cancelled: nil
            case .tooWide: "This folder holds too much. Choose a project, or a folder in here."
            case .tooMany(let limit): "This folder has more than \(limit.formatted()) files. Choose one in here."
            case .otherDisk: "This only works on the Mac’s own disk, where copies take almost no space."
            case .listUnreadable: "FXer can’t read its own list of folders, and won’t write a new one over it. It is folders.json in Library/Application Support/FXer/Kept."
            case .diskFull: "There is not enough space on the disk, or FXer can’t write its copies there."
            case .unreadable, nil: "This folder can’t be read."
            }
        }
    }

    /// How everything is at this moment, so that what comes after can be told apart. False when that could not be noted, and nil for a folder that isn't tracked.
    /// - Parameter project: the one that the folder is in. It is tracked from the first time that it matters, as when an agent starts from here.
    func beginRound(_ comments: [ReviewComment], in root: String, _ project: ProjectInfo?) async -> Bool? {
        if folder(around: root, in: project) == nil, project?.root == root, Settings.tracksAgents { _ = await keep(root) }
        guard let kept = folder(around: root), kept.root == root else { return nil }
        // It leaves the list when copying fails or is stopped.
        while case .copying = kept.phase, folders.contains(where: { $0 === kept }) { try? await Task.sleep(for: .milliseconds(100)) }
        return await kept.beginRound(comments)
    }

    /// For an agent that is about to start. Most projects are copied in less than a second, so it waits for that, but never for long.
    /// Returns whether the folder is kept, or about to be.
    func keepSoon(_ root: String) async -> Bool {
        func folder() -> KeptFolder? { folders.first { $0.root == root } }
        guard store != nil, folder() == nil else { return false }
        Task { _ = await keep(root) }
        for _ in 0..<20 {
            try? await Task.sleep(for: .milliseconds(100))
            guard case .copying = folder()?.phase else { break }
        }
        return folder() != nil
    }

    /// Asks first: after this nothing in there can be discarded.
    func stop(_ folder: KeptFolder, in window: NSWindow?) async {
        guard let store else { return }
        if folder.entry != nil {
            let isWanted: Bool
            if let scriptedAnswer { isWanted = scriptedAnswer() } else {
                let alert = NSAlert()
                alert.messageText = "Stop tracking changes in “\(PathTools.name(of: folder.root))”?"
                alert.informativeText = "Your files stay as they are. FXer deletes its copies, so what changed until now can’t be discarded any more."
                alert.addButton(withTitle: "Stop")
                alert.addButton(withTitle: "Cancel")
                let answer: NSApplication.ModalResponse
                if let window { answer = await alert.beginSheetModal(for: window) } else { answer = alert.runModal() }
                isWanted = answer == .alertFirstButtonReturn
            }
            guard isWanted else { return }
        }
        if !(await remove(folder, from: store)) { NSSound.beep() }
    }

    /// With the daily look, which `Comments` begins: copies of folders that are gone take real space, because they share it with nothing any more.
    func tidy(now: Date = .now) async {
        guard let store else { return }
        let (all, overdue) = await Self.inBackground { store.look(now: now) }
        var isNews = false
        for entry in all { if let folder = folders.first(where: { $0.entry?.id == entry.id }), folder.entry != entry { (folder.entry, isNews) = (entry, true) } }
        for entry in overdue { if let folder = folders.first(where: { $0.entry?.id == entry.id }) { _ = await remove(folder, from: store) } }
        if isNews { NotificationCenter.default.post(name: Self.didChange, object: nil) }
    }

    /// False when that could not be noted. Then it is still kept.
    private func remove(_ folder: KeptFolder, from store: KeptFolders) async -> Bool {
        folder.stopper.set()
        guard let entry = folder.entry else { return true } // Still copying, which ends by itself now.
        // A look that is still under way could write its list again after everything is gone.
        // It may only be resting, for twice as long as the look took.
        folder.work?.cancel()
        await folder.work?.value
        let isGone = await Self.inBackground { store.remove(entry) }
        folders.removeAll { $0 === folder }
        if !isGone {
            // Nothing could be noted, so it is still kept, and starts anew.
            folders.append(KeptFolder(entry, store.copies(of: entry)))
        }
        NotificationCenter.default.post(name: Self.didChange, object: nil)
        return isGone
    }

    /// Answers for a person in the self-test.
    var scriptedAnswer: (() -> Bool)?

    #if DEBUG || FXER_TOOLS
    /// For the self-test, which has to leave everything as it was.
    func close() { store = nil; folders = [] }
    #endif
}
