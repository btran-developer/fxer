import Foundation

public enum ChangeKind: Sendable, Hashable {
    case modified, added, deleted, renamed, untracked, conflicted
    /// It goes through a program that the repository names, which FXer never runs. So git can't tell here.
    case unsure

    /// So that colour is not the only cue.
    public var letter: String {
        switch self {
        case .modified: "M"
        case .added: "A"
        case .deleted: "D"
        case .renamed: "R"
        case .untracked: "U"
        case .conflicted: "!"
        case .unsure: "?"
        }
    }

    public var word: String {
        switch self {
        case .modified: "modified"
        case .added: "added"
        case .deleted: "deleted"
        case .renamed: "renamed"
        case .untracked: "new, not tracked"
        case .conflicted: "in conflict"
        case .unsure: "may have changed: git compares it with the help of a program, which FXer doesn’t run"
        }
    }
}

public enum ChangeSection: Int, Sendable, Hashable, CaseIterable, Comparable {
    case conflicted, staged, notStaged, untracked, unsure, recent
    /// Compared with what was last seen. New ones come first, because they can be anywhere.
    case newSince, changedSince, goneSince
    /// In Check the Answers: comments given to an agent, and what changed since then besides.
    case asked, sinceRound
    /// What a branch would change in its target, and what somebody asks to be taken over, by the name that its website has for that.
    case onBranch, inMergeRequest, inPullRequest

    /// Two commits are compared, and not the files on the disk.
    public var isOfBranch: Bool { self >= .onBranch }

    public var title: String {
        switch self {
        case .conflicted: "Conflicts"
        case .staged: "Staged"
        case .notStaged: "Not Staged"
        case .untracked: "Untracked"
        case .unsure: "Can’t Tell"
        case .recent: "Recently Modified"
        case .newSince: "New"
        case .changedSince: "Changed"
        case .goneSince: "Deleted"
        case .asked: "Your Comments"
        case .sinceRound: "Also Changed, Without a Comment"
        case .onBranch: "Changed on This Branch"
        case .inMergeRequest: "Changed in This MR"
        case .inPullRequest: "Changed in This PR"
        }
    }

    public static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
}

public struct ChangedFile: Sendable, Hashable {
    /// Relative to the repository.
    public let path: String
    /// Where a renamed file was.
    public let original: String?
    public let kind: ChangeKind
    public let section: ChangeSection
    /// Only in Review Changes and Check the Answers.
    public var kept: KeptState?
    /// The row is about this comment, and not about the whole file.
    public var answer: Answer?
    /// Only for what a branch changes. Then nothing about this file is read from the project's folder.
    public var branch: BranchFile?

    /// Nothing to compare it with, so all of it is new.
    public var isWhollyNew: Bool { section == .untracked || section == .newSince || (section == .sinceRound && kind == .added) }
}

/// What git knows about a working folder, from one reading.
public struct GitStatus: Sendable, Equatable {
    /// Nil when a commit is checked out and not a branch.
    public internal(set) var branch: String?
    /// Nil before the first commit.
    public internal(set) var commit: String?
    public internal(set) var upstream: String?
    /// As of the last fetch. Nothing here uses the network.
    public internal(set) var ahead = 0
    public internal(set) var behind = 0
    public internal(set) var changes: [ChangedFile] = []
    /// Folders with a generated name that nevertheless hold tracked files.
    public internal(set) var trackedGenerated: Set<String> = []
    public internal(set) var isTruncated = false

    private var ignored: Set<String> = []
    private var marks: [String: ChangeKind] = [:]
    private var changedFolders: Set<String> = []
    /// Changed in the working folder, and what git holds in its place. Only files whose mode is the same.
    private var suspects: [String: String] = [:]

    /// Files, not entries: one that is staged and then changed again counts once.
    public var changeCount: Int { marks.count - unsureCount }
    public var unsureCount: Int { marks.values.count { $0 == .unsure } }
    public var conflictCount: Int { marks.values.count { $0 == .conflicted } }

    public func mark(_ path: String) -> ChangeKind? { marks[path] }
    public func hasChanges(below folder: String) -> Bool { changedFolders.contains(folder) }

    public func isIgnored(_ path: String) -> Bool {
        guard !ignored.isEmpty else { return false }
        var current = Substring(path)
        while !current.isEmpty {
            if ignored.contains(String(current)) { return true }
            guard let slash = current.lastIndex(of: "/") else { return false }
            current = current[..<slash]
        }
        return false
    }

    // MARK: Reading

    static let arguments = [
        "status", "--porcelain=v2", "--branch", "-z", "--untracked-files=all", "--ignored=matching", "--find-renames",
        // Asking about a submodule's own files would run git in there, by that repository's rules.
        "--ignore-submodules=dirty",
    ]

    /// Blocking. Nil when git is missing, refuses, or takes too long.
    public static func load(_ root: String, timeout: TimeInterval = 20) -> GitStatus? {
        let git = Git(in: root, timeout: timeout, workTree: root).withoutFilters()
        guard let git, let output = git.run(arguments), output.status == 0 || output.isTruncated else { return nil }
        var status = parse(output.text)
        status.isTruncated = output.isTruncated
        status.clearSuspects(git, root)
        if let files = git.run(["ls-files", "-z"]), files.status == 0 { status.trackedGenerated = generated(in: files.text) }
        return status
    }

    /// Blocking. How many files under these folders git tracks, or nil when it can't say.
    public static func trackedFiles(under folders: [String], in root: String) -> Int? {
        guard let output = Git(in: root, timeout: 10, workTree: root).run(["ls-files", "-z", "--"] + folders), output.status == 0 else { return nil }
        return output.text.utf8.count { $0 == 0 }
    }

    /// Blocking. Only what `QuietFolders` asks about, without comparing a single file, so that many repositories can be asked in a row.
    static func trackedOnly(in root: String) -> GitStatus? {
        guard let files = Git(in: root, timeout: 10, workTree: root).run(["ls-files", "-z"]), files.status == 0, !files.isTruncated else { return nil }
        var status = GitStatus()
        status.trackedGenerated = generated(in: files.text)
        return status
    }

    /// Blocking. The same, knowing also which of these paths are ignored. Nil when git can't say.
    func asking(whichAreIgnored paths: [String], in root: String) -> GitStatus? {
        let input = Data(paths.joined(separator: "\0").utf8 + [0])
        // It refuses to take names literally, and does so by itself but for a colon at the start. Status 1 means that none is ignored.
        guard let answer = Git(in: root, timeout: 10, workTree: root).run(["--no-literal-pathspecs", "check-ignore", "-z", "--stdin"], input: input), answer.status <= 1 else { return nil }
        var status = self
        status.ignored.formUnion(answer.text.utf8.split(separator: 0).map { String(Substring($0)) })
        return status
    }

    /// The first generated folder on the way to each tracked file.
    static func generated(in listing: String) -> Set<String> {
        var found: Set<String> = [], last = ""
        for path in listing.utf8.split(separator: 0) {
            guard let slash = path.lastIndex(of: UInt8(ascii: "/")) else { continue }
            // Neighbours share their folder, so most files are done with one comparison.
            let folder = String(path[..<slash])!
            if folder == last { continue }
            last = folder
            var current = ""
            for part in folder.split(separator: "/") {
                current += current.isEmpty ? String(part) : "/" + part
                if QuietFolders.isKnown(String(part)) { found.insert(current) }
            }
        }
        return found
    }

    static func parse(_ text: String) -> GitStatus {
        var status = GitStatus()
        // By bytes, because an accent at the start of a name would join the space before it into one character.
        var records = text.utf8.split(separator: 0).makeIterator()
        func fields(_ record: Substring.UTF8View, _ count: Int) -> [String]? {
            let parts = record.split(separator: 32, maxSplits: count - 1, omittingEmptySubsequences: false)
            return parts.count == count ? parts.map { String(Substring($0)) } : nil
        }
        func name(_ record: Substring.UTF8View) -> String {
            // `? folder/` is a repository of its own inside this one.
            let path = record.dropFirst(2)
            return String(Substring(path.last == 47 ? path.dropLast() : path))
        }
        while let record = records.next() {
            switch record.first.map({ Character(UnicodeScalar($0)) }) {
            case "#":
                guard let parts = fields(record, 3) else { continue }
                switch parts[1] {
                case "branch.oid": status.commit = parts[2] == "(initial)" ? nil : parts[2]
                case "branch.head": status.branch = parts[2] == "(detached)" ? nil : parts[2]
                case "branch.upstream": status.upstream = parts[2]
                case "branch.ab":
                    let counts = parts[2].split(separator: " ").compactMap { Int($0) }
                    if counts.count == 2 { status.ahead = counts[0]; status.behind = -counts[1] }
                default: break
                }
            case "1":
                if let parts = fields(record, 9) {
                    status.add(parts[8], codes: parts[1], original: nil)
                    if parts[1].last == "M", parts[4] == parts[5] { status.suspects[parts[8]] = parts[7] }
                }
            case "2":
                let original = records.next().map { String(Substring($0)) }
                if let parts = fields(record, 10) {
                    status.add(parts[9], codes: parts[1], original: original)
                    if parts[1].last == "M", parts[4] == parts[5] { status.suspects[parts[9]] = parts[7] }
                }
            case "u":
                if let parts = fields(record, 11) { status.add(ChangedFile(path: parts[10], original: nil, kind: .conflicted, section: .conflicted)) }
            case "?": status.add(ChangedFile(path: name(record), original: nil, kind: .untracked, section: .untracked))
            case "!": status.ignored.insert(name(record))
            default: break
            }
        }
        return status
    }

    /// With filters switched off, git compares a filtered file as it is on disk with what it stores, and so calls it modified.
    /// For Git LFS the stored pointer says what the file should be. For any other filter there is no telling.
    private mutating func clearSuspects(_ git: Git, _ root: String) {
        guard !git.drivers.isEmpty, !suspects.isEmpty else { return }
        var filters: [String: String] = [:]
        let paths = suspects.keys.sorted()
        guard let answer = git.run(["check-attr", "-z", "--stdin", "filter"], input: Data(paths.joined(separator: "\0").utf8 + [0])), answer.status == 0 else { return }
        let parts = answer.text.utf8.split(separator: 0, omittingEmptySubsequences: false).map { String(Substring($0)) }
        for index in stride(from: 0, to: parts.count - 2, by: 3) where git.drivers.contains(parts[index + 2]) { filters[parts[index]] = parts[index + 2] }
        guard !filters.isEmpty else { return }

        let pointers = Self.pointers(filters.filter { $0.value == "lfs" }.keys.compactMap { suspects[$0] }, git)
        var budget = LFSPointer.Budget(), same: Set<String> = [], unsure: Set<String> = []
        for path in filters.keys.sorted() {
            let isSame = filters[path] != "lfs" ? nil : suspects[path].flatMap { pointers[$0] }.flatMap { $0.matches(Disk.join(root, path), budget: &budget) }
            if isSame == true { same.insert(path) }
            if isSame == nil { unsure.insert(path) }
        }
        let before = changes
        changes = []
        marks = [:]
        changedFolders = []
        for file in before {
            guard file.section == .notStaged, same.contains(file.path) || unsure.contains(file.path) else { add(file); continue }
            if unsure.contains(file.path) { add(ChangedFile(path: file.path, original: nil, kind: .unsure, section: .unsure)) }
        }
    }

    /// The stored contents that are LFS pointers. Anything large is none, and is not read.
    private static func pointers(_ objects: [String], _ git: Git) -> [String: LFSPointer] {
        func ask(_ mode: String, _ names: [String]) -> String? {
            guard !names.isEmpty, let answer = git.run(["cat-file", mode], input: Data((names.joined(separator: "\n") + "\n").utf8)), answer.status == 0 else { return nil }
            return answer.text
        }
        let small = (ask("--batch-check", Set(objects).sorted()) ?? "").split(separator: "\n").compactMap { line -> String? in
            let parts = line.split(separator: " ")
            return parts.count == 3 && parts[1] == "blob" && (Int(parts[2]) ?? .max) <= 1_024 ? String(parts[0]) : nil
        }
        var found: [String: LFSPointer] = [:]
        // One after another: a header line, that many bytes, a line end.
        var rest = Substring(ask("--batch", small) ?? "").utf8
        while let end = rest.firstIndex(of: 10) {
            let header = String(Substring(rest[..<end])).split(separator: " ")
            rest = rest[rest.index(after: end)...]
            guard header.count == 3, let size = Int(header[2]), rest.count > size else { break }
            found[String(header[0])] = LFSPointer(String(decoding: rest.prefix(size), as: UTF8.self))
            rest = rest.dropFirst(size + 1)
        }
        return found
    }

    private mutating func add(_ path: String, codes: String, original: String?) {
        guard let staged = codes.first, let unstaged = codes.last else { return }
        func kind(_ code: Character) -> ChangeKind? {
            switch code {
            case ".": nil
            case "A": .added
            case "D": .deleted
            case "R", "C": .renamed
            default: .modified
            }
        }
        if let kind = kind(staged) { add(ChangedFile(path: path, original: kind == .renamed ? original : nil, kind: kind, section: .staged)) }
        if let kind = kind(unstaged) { add(ChangedFile(path: path, original: kind == .renamed ? original : nil, kind: kind, section: .notStaged)) }
    }

    private mutating func add(_ file: ChangedFile) {
        changes.append(file)
        // Added and then edited is still new; deleted wins over what came before.
        if marks[file.path] == nil || marks[file.path] == .unsure || file.kind == .deleted || file.kind == .conflicted { marks[file.path] = file.kind }
        if file.kind == .unsure { return }
        var folder = Substring(file.path)
        while let slash = folder.lastIndex(of: "/") {
            folder = folder[..<slash]
            if !changedFolders.insert(String(folder)).inserted { break }
        }
    }
}
