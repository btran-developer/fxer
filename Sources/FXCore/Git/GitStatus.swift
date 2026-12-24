import Foundation

public enum ChangeKind: Sendable, Hashable {
    case modified, added, deleted, renamed, untracked, conflicted

    /// So that colour is not the only cue.
    public var letter: String {
        switch self {
        case .modified: "M"
        case .added: "A"
        case .deleted: "D"
        case .renamed: "R"
        case .untracked: "U"
        case .conflicted: "!"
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
        }
    }
}

public enum ChangeSection: Int, Sendable, Hashable, CaseIterable, Comparable {
    case conflicted, staged, notStaged, untracked, recent

    public var title: String {
        switch self {
        case .conflicted: "Conflicts"
        case .staged: "Staged"
        case .notStaged: "Not Staged"
        case .untracked: "Untracked"
        case .recent: "Recently Modified"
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

    /// Files, not entries: one that is staged and then changed again counts once.
    public var changeCount: Int { marks.count }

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
        if let files = git.run(["ls-files", "-z"]), files.status == 0 { status.trackedGenerated = generated(in: files.text) }
        return status
    }

    /// Blocking. How many files under these folders git tracks, or nil when it can't say.
    public static func trackedFiles(under folders: [String], in root: String) -> Int? {
        guard let output = Git(in: root, timeout: 10, workTree: root).run(["ls-files", "-z", "--"] + folders), output.status == 0 else { return nil }
        return output.text.utf8.count { $0 == 0 }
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
                if let parts = fields(record, 9) { status.add(parts[8], codes: parts[1], original: nil) }
            case "2":
                let original = records.next().map { String(Substring($0)) }
                if let parts = fields(record, 10) { status.add(parts[9], codes: parts[1], original: original) }
            case "u":
                if let parts = fields(record, 11) { status.add(ChangedFile(path: parts[10], original: nil, kind: .conflicted, section: .conflicted)) }
            case "?": status.add(ChangedFile(path: name(record), original: nil, kind: .untracked, section: .untracked))
            case "!": status.ignored.insert(name(record))
            default: break
            }
        }
        return status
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
        if marks[file.path] == nil || file.kind == .deleted || file.kind == .conflicted { marks[file.path] = file.kind }
        var folder = Substring(file.path)
        while let slash = folder.lastIndex(of: "/") {
            folder = folder[..<slash]
            if !changedFolders.insert(String(folder)).inserted { break }
        }
    }
}
