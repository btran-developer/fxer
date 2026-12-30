import FXCore
import Foundation

/// One repository's git status, shared by all tabs that show some of it, and kept up to date while any does.
final class Repository {
    static let didChange = Notification.Name("Repository.didChange")
    /// Some branch, or what is checked out. That can be in another worktree, or from a fetch.
    static let branchesDidChange = Notification.Name("Repository.branchesDidChange")
    private static var known: [String: Repository] = [:]

    static func at(_ project: ProjectInfo) -> Repository? {
        guard project.isRepository else { return nil }
        if let known = known[project.root] { return known }
        // A few that are not on show stay, so coming back shows their marks at once.
        if known.count >= 12, let idle = known.first(where: { $0.value.users == 0 }) { known[idle.key] = nil }
        let new = Repository(project)
        known[project.root] = new
        return new
    }

    /// What is checked out there, as far as git was asked already.
    static func branch(in root: String) -> String? { known[root]?.status?.branch }

    let root: String
    private let project: ProjectInfo
    /// The last answer. Nil until git has spoken, or when it can't.
    private(set) var status: GitStatus?
    private(set) var hasAnswered = false
    /// Its checkouts, when there is more than one.
    private(set) var worktrees: [Worktree] = []
    /// When git last noted something in each, by path.
    private(set) var noted: [String: Date] = [:]
    /// The same for all of its checkouts.
    var shared: String { worktrees.map(\.path).min() ?? root }
    private var users = 0
    /// For the self-test: it must stop growing when nothing happens.
    private(set) static var readings = 0
    #if DEBUG || FXER_TOOLS
    /// Why each of the last readings happened.
    private(set) static var reasons: [String] = []
    #endif
    private var watchers: [FolderWatcher] = []
    private var work: Task<Void, Never>?
    private var needsAnother = false
    private var pace = Pace()

    private init(_ project: ProjectInfo) { self.project = project; root = project.root }

    func attach(_ project: ProjectInfo) {
        users += 1
        guard users == 1 else { return }
        // Starting to watch takes a moment, and the rows should not wait for it.
        Task { if users > 0, watchers.isEmpty { watch(project) } }
    }

    private func watch(_ project: ProjectInfo) {
        let changed: @Sendable (String) -> Void = { [weak self] path in Task { @MainActor in self?.refresh(because: "event in " + path) } }
        watchers = [FolderWatcher(path: root, isRelevant: Self.concerns, onChange: changed)]
        // The state of worktrees and submodules is kept elsewhere.
        for folder in project.gitFolders where PathFormats.relative(folder, to: root) == nil {
            watchers.append(FolderWatcher(path: folder, isRelevant: { Self.concerns($0 == "." ? ".git" : ".git/" + $0) }, onChange: changed))
        }
        // On its own, as it takes no run of git, and as the first worktree makes this folder.
        if project.checkout != .submodule, let shared = project.gitFolders.last {
            watchers.append(FolderWatcher(path: shared, isRelevant: Worktree.isNoted) { [weak self] _ in Task { @MainActor in self?.findWorktrees() } })
        }
        if let shared = project.gitFolders.last {
            watchers.append(FolderWatcher(path: shared, isRelevant: Branches.isNoted) { [weak self] _ in Task { @MainActor in if let self { NotificationCenter.default.post(name: Self.branchesDidChange, object: self) } } })
        }
        refresh(because: "came on show")
    }

    func detach() {
        users -= 1
        guard users == 0 else { return }
        watchers = []
        needsAnother = false
    }

    /// Not every write is news: a build writes thousands of files that git ignores, and git's own objects and logs say nothing new.
    private nonisolated static func concerns(_ path: String) -> Bool {
        let parts = path.split(separator: "/")
        if parts.first == ".git" { return parts.count == 1 || parts[1] == "refs" }
        if Worktree.isInsideOne(path) { return false }
        return !parts.contains { $0 == "node_modules" || ($0.hasPrefix(".") && QuietFolders.isKnown(String($0))) || $0 == "DerivedData" }
    }

    private var isFindingWorktrees = false
    private var mustLookAgain = false

    /// On its own, as one of them may be on a disk that does not answer, and git's answer should not wait for that.
    func findWorktrees() {
        guard !isFindingWorktrees else { mustLookAgain = true; return }
        isFindingWorktrees = true
        let project = project
        Task {
            let (found, dates) = await withCheckedContinuation { continuation in
                DispatchQueue.global(qos: .utility).async {
                    let all = Worktree.all(of: project)
                    continuation.resume(returning: (all, WorktreeChoice.noted(all)))
                }
            }
            isFindingWorktrees = false
            // Nothing on show depends on these alone.
            noted = dates
            if mustLookAgain { mustLookAgain = false; findWorktrees() }
            guard found != worktrees else { return }
            worktrees = found
            NotificationCenter.default.post(name: Self.didChange, object: self)
        }
    }

    /// One reading at a time. What happens meanwhile is covered by one more, after a pause as long as the reading took.
    func refresh(because reason: String) {
        guard work == nil else { needsAnother = true; return }
        let root = root, wait = pace.wait()
        findWorktrees()
        Self.readings += 1
        #if DEBUG || FXER_TOOLS
        Self.reasons = Self.reasons.suffix(200) + [reason]
        #endif
        work = Task {
            // During a build, the marks can follow at their leisure.
            if wait > .zero { try? await Task.sleep(for: wait) }
            let begin = ContinuousClock.now
            let new = await withCheckedContinuation { continuation in
                DispatchQueue.global(qos: .userInitiated).async { continuation.resume(returning: GitStatus.load(root)) }
            }
            let took = ContinuousClock.now - begin
            if new != status || !hasAnswered {
                (status, hasAnswered) = (new, true)
                NotificationCenter.default.post(name: Self.didChange, object: self)
            }
            try? await Task.sleep(for: max(.milliseconds(250), took * 2))
            work = nil
            if needsAnother, users > 0 { needsAnother = false; refresh(because: "changed while reading") }
        }
    }
}
