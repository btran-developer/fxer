import Foundation

/// Where FXer keeps the merge requests that somebody fetched: a repository of its own for each project, in FXer's folder in Application Support.
///
/// The person's repository is only read. Git finds there what it has already, so that little needs to come over the network, and writes everything new here.
/// So a fetch leaves no branch, no file and no trace in the project, and nothing that the project's config says has a part in it.
public struct ReviewStore: Sendable {
    /// Only what is in a folder of this name can be deleted with `Disk.removeFetched`.
    static let name = "Reviews"
    /// How long one stays that nobody opened.
    public static let patience: TimeInterval = 30 * 24 * 3_600

    struct Entry: Codable, Equatable, Sendable {
        let id: String
        /// Where git keeps the project's repository, the same for all of its worktrees.
        let place: String
        let disk: String?
        var requests: [ForgeRequest] = []
    }

    private let folder: String
    private var file: String { folder + "/reviews.json" }

    /// - Parameter support: FXer's own folder in Application Support.
    public init(in support: String) { folder = Disk.join(support, Self.name) }

    // MARK: The list

    /// Reading, changing and writing the list is one step.
    private static let lock = NSLock()

    /// Nil when there is a list that can't be read. Only one that isn't there is empty.
    private func read() -> [Entry]? {
        if let data = FileManager.default.contents(atPath: file) { return try? JSONDecoder().decode([Entry].self, from: data) }
        var info = stat()
        return lstat(file, &info) != 0 && errno == ENOENT ? [] : nil
    }

    @discardableResult private func change(_ work: (inout [Entry]) -> Void) -> Bool {
        Self.lock.withLock {
            guard var entries = read() else { return false }
            let old = entries
            work(&entries)
            guard entries != old else { return true }
            guard let data = try? JSONEncoder().encode(entries) else { return false }
            return Disk.writeOwn(data, to: file)
        }
    }

    private func entry(_ place: String) -> Entry? { Self.lock.withLock { read()?.first { $0.place == place } } }
    private func path(_ entry: Entry) -> String { Disk.join(folder, entry.id) }

    /// What was fetched for a project, the one opened last first. Blocking.
    public func requests(of place: String) -> [ForgeRequest] { (entry(place)?.requests ?? []).sorted { $0.opened > $1.opened } }

    /// Blocking. What it changes, from what is here already. Nothing goes online.
    /// - Parameter target: another branch than the one it was fetched with, as the project has it.
    public func changes(of request: ForgeRequest, in root: String, place: String, known: BranchChanges? = nil) -> Result<BranchChanges, BranchChanges.Problem> {
        guard let entry = entry(place), let found = entry.requests.first(where: { $0.isSame(request) }) else { return .failure(.noBranch) }
        // One that somebody chose since is only as new as the project's last fetch.
        let goal = found.into == request.into ? found.goal : Git(in: root, timeout: 20).line(["rev-parse", "--verify", "--quiet", "refs/remotes/\(request.remote)/\(request.into)^{commit}"]) ?? "refs/none"
        return BranchChanges.load(found.head, into: goal, in: root, store: path(entry), section: request.kind.section, known: known)
    }

    public func noteOpened(_ request: ForgeRequest, place: String, now: Date = .now) {
        change { entries in
            guard let at = entries.firstIndex(where: { $0.place == place }), let which = entries[at].requests.firstIndex(where: { $0.isSame(request) }) else { return }
            entries[at].requests[which].opened = now
        }
    }

    /// Requests that nobody opened for thirty days go, and with the last one the whole repository. So does one whose project is gone.
    public func tidy(now: Date = .now) { tidy(now: now) { FolderPresence.of($0.place, disk: $0.disk) } }

    func tidy(now: Date, presence: (Entry) -> FolderPresence) {
        Self.lock.withLock {
            // Without a list that can be read there is nothing to go by.
            guard let old = read() else { return }
            let new = old.compactMap { entry -> Entry? in
                var entry = entry
                entry.requests.removeAll { now.timeIntervalSince($0.opened) >= Self.patience }
                return entry.requests.isEmpty || presence(entry) == .gone ? nil : entry
            }
            if new != old { guard let data = try? JSONEncoder().encode(new), Disk.writeOwn(data, to: file) else { return } }
            let known = Set(new.map(\.id))
            for name in (try? Disk.children(of: folder)) ?? [] where UUID(uuidString: name) != nil && !known.contains(name) && !Self.busy.contains(name) { Disk.removeFetched(Disk.join(folder, name)) }
        }
    }

    // MARK: Fetching

    /// Folders that something is being fetched into, which no list knows yet. Only touched under `lock`.
    private nonisolated(unsafe) static var busy: Set<String> = []

    /// Goes online. Only for a person who just asked for it. Blocking, until it is there, fails or is stopped.
    /// - Parameters:
    ///   - path: where the person's shell finds commands, for a helper that signs in.
    ///   - progress: a part of a hundred.
    public func fetch(_ wish: ForgeWish, for root: String, place: String, path: [String], stop: FetchStop, progress: @escaping @Sendable (Int) -> Void = { _ in }) -> Result<ForgeRequest, FetchProblem> {
        guard let settings = RemoteSettings.read(Git(in: root, timeout: 20)), let raw = settings.remotes.first(where: { $0.name == wish.remote })?.address, let server = settings.place(of: wish.remote) else {
            return .failure(.address(remote: wish.remote))
        }
        let old = entry(place)
        let first = attempt(wish, raw, server, settings, root, place, old?.id, builds: !settings.isPartial, path, stop, progress)
        // What the project had can be gone by now, so that nothing builds upon it any more.
        guard first == .failure(.incomplete), old != nil || !settings.isPartial else { return first }
        return attempt(wish, raw, server, settings, root, place, nil, builds: false, path, stop, progress)
    }

    private func attempt(_ wish: ForgeWish, _ raw: String, _ server: RemoteAddress, _ settings: RemoteSettings, _ root: String, _ place: String, _ known: String?, builds: Bool, _ path: [String], _ stop: FetchStop,
                         _ progress: @escaping @Sendable (Int) -> Void) -> Result<ForgeRequest, FetchProblem> {
        let id = known ?? UUID().uuidString, store = Disk.join(folder, id)
        Self.lock.withLock { _ = Self.busy.insert(id) }
        defer { Self.lock.withLock { _ = Self.busy.remove(id) } }
        // One that was made for nothing goes again.
        var isKept = known != nil
        defer { if !isKept { Disk.removeFetched(store) } }
        // Shallow clones have a list of where they end.
        let builds = builds && !Disk.exists(place + "/shallow") && !place.contains("\n")
        guard prepare(store, root, place, builds: builds, remote: wish.remote) else { return .failure(.diskFull) }

        let own = Git(in: store, directory: store)
        guard let seen = RemoteSettings.read(own) else { return .failure(.other(remote: wish.remote)) }
        let git = OnlineGit(store: store, settings: settings.missing(in: seen), path: path, stop: stop)
        let shell = OnlineGit.secureShell(settings.own.last { $0.key == "core.sshcommand" }?.value)
        func failed(_ answer: OnlineGit.Answer?) -> Result<ForgeRequest, FetchProblem> { .failure(answer.map { FetchProblem(errors: $0.errors, remote: wish.remote, place: server) } ?? (stop.isStopped ? .stopped : .other(remote: wish.remote))) }

        // First which of the two the server has, and what its main branch is.
        let asked = git.run(["ls-remote", "--symref", "--", raw, "HEAD", ForgeKind.merge.reference(wish.number), ForgeKind.pull.reference(wish.number)], shell: shell)
        guard let asked, asked.status == 0 else { return failed(asked) }
        let there = Self.references(asked.output)
        guard let kind = [wish.kind, wish.kind == .merge ? .pull : .merge].first(where: { there.names.contains($0.reference(wish.number)) }) else { return .failure(.noRequest(title: wish.title, remote: wish.remote)) }
        guard let into = wish.into ?? there.main else { return .failure(.noTarget(branch: "main", remote: wish.remote)) }

        var request = ForgeRequest(kind: kind, number: wish.number, remote: wish.remote, repository: server.identity, into: into, fetched: .now, opened: .now)
        let what = ["+\(kind.reference(wish.number)):\(request.head)", "+refs/heads/\(into):\(request.goal)"]
        let came = git.run(["fetch", "--no-tags", "--no-recurse-submodules", "--no-auto-maintenance", "--no-write-fetch-head", "--no-show-forced-updates", "--atomic", "--progress", "--", raw] + what, shell: shell, progress: progress)
        guard let came, came.status == 0 else {
            if came?.errors.contains("couldn't find remote ref refs/heads/") == true { return .failure(.noTarget(branch: SmallFile.displayable(into), remote: wish.remote)) }
            return failed(came)
        }
        // Whoever stopped at the last moment doesn't want it either.
        guard !stop.isStopped else { return .failure(.stopped) }
        // Git takes our word for what is there already, and doesn't notice when the project has lost it since.
        let look = Git(in: store, timeout: 60, directory: store)
        guard look.run(["rev-list", "--objects", "--quiet", request.head, "^" + request.goal])?.status == 0 else { return .failure(.incomplete) }
        switch BranchChanges.load(request.head, into: request.goal, in: root, store: store, section: kind.section) {
        case .success(let changes): request.author = changes.authors.first
        // Two that really have nothing in common can both be followed to their beginnings.
        case .failure: if look.run(["rev-list", "--count", request.head, request.goal])?.status != 0 { return .failure(.incomplete) }
        }
        let done = change { entries in
            let others = entries.first { $0.place == place }?.requests.filter { !$0.isSame(request) } ?? []
            let entry = Entry(id: id, place: place, disk: FolderPresence.disk(of: place), requests: (known == nil ? [] : others) + [request])
            if let at = entries.firstIndex(where: { $0.place == place }) { entries[at] = entry } else { entries.append(entry) }
        }
        guard done else { return .failure(.diskFull) }
        isKept = true
        return .success(request)
    }

    /// `ref: refs/heads/main TAB HEAD`, and lines with a commit and a name.
    static func references(_ output: String) -> (names: Set<String>, main: String?) {
        var names: Set<String> = [], main: String?
        for line in output.split(separator: "\n") {
            let parts = line.split(separator: "\t", maxSplits: 1)
            guard parts.count == 2 else { continue }
            if parts[0].hasPrefix("ref: refs/heads/"), parts[1] == "HEAD" { main = String(parts[0].dropFirst("ref: refs/heads/".count)) } else { names.insert(String(parts[1])) }
        }
        // It goes into a command, and a server can say anything.
        if let name = main, name.wholeMatch(of: /[^\s:*?\[\\^~\-][^\s:*?\[\\^~]*/) == nil || name.contains("..") { main = nil }
        return (names, main)
    }

    /// An empty repository, written by hand: git would put hooks of a template into it.
    private func prepare(_ store: String, _ root: String, _ place: String, builds: Bool, remote: String) -> Bool {
        let own = Git(in: root, timeout: 20)
        if !Disk.exists(store + "/HEAD") {
            let isLong = own.line(["rev-parse", "--show-object-format"]) == "sha256"
            let config = "[core]\n\trepositoryformatversion = \(isLong ? 1 : 0)\n\tbare = true\n\tlogallrefupdates = false\n" + (isLong ? "[extensions]\n\tobjectformat = sha256\n" : "")
            for folder in ["objects/info", "objects/pack", "refs/heads"] {
                guard (try? FileManager.default.createDirectory(atPath: store + "/" + folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])) != nil else { return false }
            }
            guard Disk.writeOwn(Data(config.utf8), to: store + "/config"), Disk.writeOwn(Data("ref: refs/heads/none\n".utf8), to: store + "/HEAD") else { return false }
            // It can be fetched again at any time.
            var url = URL(filePath: folder), values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? url.setResourceValues(values)
        }
        // Left by a fetch that ended with FXer.
        for name in (try? Disk.children(of: store + "/objects/pack")) ?? [] where name.hasPrefix("tmp_") { Disk.removeFetched(store + "/objects/pack/" + name) }
        guard builds else { return Disk.writeOwn(Data(), to: store + "/objects/info/alternates") }
        guard Disk.writeOwn(Data((place + "/objects\n").utf8), to: store + "/objects/info/alternates") else { return false }

        // What the project has of that remote, so that git asks only for what is new. Without these names it would fetch everything.
        let mine = Git(in: store, timeout: 60, directory: store)
        let branches = Branches.load(root)
        let commits = ((branches?.of(remote).prefix(200)).map(Array.init) ?? []) + ((branches?.local.prefix(50)).map(Array.init) ?? [])
        let noted = (mine.line(["for-each-ref", "--format=%(refname)", "refs/known"]) ?? "").split(separator: "\n")
        let made = Array(Set(commits.map(\.commit))).sorted().enumerated().map { "update refs/known/\($0) \($1)\n" }
        // Each for itself: one that is missing should not keep the others out.
        let leftOver = noted.filter { name in Int(name.dropFirst("refs/known/".count)).map { $0 >= made.count } ?? true }.map { "delete \($0)\n" }
        if mine.run(["update-ref", "--stdin"], input: Data((leftOver + made).joined().utf8))?.status != 0 { for line in made.prefix(20) { _ = mine.run(["update-ref", "--stdin"], input: Data(line.utf8)) } }
        return true
    }
}
