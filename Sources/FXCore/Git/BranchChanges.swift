import Foundation

/// Two commits, and where git finds them.
public struct BranchRange: Sendable, Hashable {
    /// The project's folder, or a store of FXer's own that has no files.
    public let folder: String
    public let isStore: Bool
    /// Where the branch left its target.
    public let base: String
    /// The branch's last commit.
    public let tip: String

    var git: Git { isStore ? Git(in: folder, timeout: 20, directory: folder) : Git(in: folder, timeout: 20, workTree: folder) }
}

/// What a branch does to one file.
public struct BranchFile: Sendable, Hashable {
    public let range: BranchRange
    /// Nil when git doesn't count lines there, as in a picture.
    public internal(set) var added: Int?
    public internal(set) var removed: Int?
    /// The names of its contents before and after, nil where there is no file.
    let old: String?
    let new: String?
    /// The branch is checked out and the file is in the project's folder. It can still differ there from what is on show, by what isn't committed.
    public var isHere = false

    /// Blocking. The file as the branch has it, or as it was before when the branch deletes it. Nil when it is larger than `limit`, or no file.
    public func contents(limit: Int = 50_000_000) -> Data? {
        guard let object = new ?? old, let output = range.git.run(["cat-file", "blob", object], limit: limit), output.status == 0, !output.isTruncated else { return nil }
        return output.data
    }
}

/// Everything that a branch would change in its target: from where it left that to its last commit.
public struct BranchChanges: Sendable, Equatable {
    public enum Problem: Error, Sendable, Equatable {
        /// There is no such branch any more.
        case noBranch, noTarget
        /// They have no commit in common, or this clone doesn't have it.
        case unrelated, shallow
        /// Git is missing, refuses or takes too long.
        case unreadable
    }

    public let range: BranchRange
    /// The target's last commit.
    let goal: String
    public internal(set) var files: [ChangedFile] = []
    /// Those that the target doesn't have.
    public internal(set) var commits = 0
    /// Who wrote them, by how many.
    public internal(set) var authors: [String] = []
    /// There were more files than fit into the list.
    public internal(set) var isTruncated = false

    /// Blocking.
    /// - Parameters:
    ///   - branch: a full reference, or a commit.
    ///   - store: a repository of FXer's own, where it is looked for instead of in `root`.
    ///   - known: what was found before. It is the answer again when neither has moved.
    public static func load(_ branch: String, into target: String, in root: String, store: String? = nil, section: ChangeSection = .onBranch, known: BranchChanges? = nil, limit: Int = 64_000_000) -> Result<BranchChanges, Problem> {
        let folder = store ?? root, isStore = store != nil
        let git = BranchRange(folder: folder, isStore: isStore, base: "", tip: "").git
        guard git.line(["rev-parse", "--git-dir"]) != nil else { return .failure(.unreadable) }
        // First what they are now: both can move while this runs.
        func commit(_ name: String) -> String? { name.hasPrefix("-") ? nil : git.line(["rev-parse", "--verify", "--quiet", name + "^{commit}"]) }
        guard let tip = commit(branch) else { return .failure(.noBranch) }
        guard let goal = commit(target) else { return .failure(.noTarget) }
        if let known, known.range.folder == folder, known.range.tip == tip, known.goal == goal { return .success(known) }
        guard let found = git.run(["merge-base", goal, tip]) else { return .failure(.unreadable) }
        guard found.status == 0, let base = found.text.split(separator: "\n").first.map(String.init) else {
            return .failure(git.line(["rev-parse", "--is-shallow-repository"]) == "true" ? .shallow : .unrelated)
        }
        var changes = BranchChanges(range: BranchRange(folder: folder, isStore: isStore, base: base, tip: tip), goal: goal)
        // Not `log`, which can be told by the config to check signatures with a program.
        if let written = git.run(["rev-list", "--no-commit-header", "--format=%an", "\(goal)..\(tip)"]), written.status == 0 {
            let names = written.data.split(separator: 10, omittingEmptySubsequences: false).dropLast().map { String(decoding: $0, as: UTF8.self) }
            changes.commits = names.count
            changes.authors = Dictionary(grouping: names, by: \.self).sorted { ($1.value.count, $0.key) < ($0.value.count, $1.key) }.map(\.key)
        }
        guard let output = changes.compare(["--raw", "--numstat"], limit) ?? changes.compare(["--raw"], limit) else { return .failure(.unreadable) }
        changes.read(output.data, section)
        changes.isTruncated = output.isTruncated
        return .success(changes)
    }

    private func compare(_ what: [String], _ limit: Int) -> Git.Output? {
        let arguments = ["diff-tree", "-r", "-z", "--no-abbrev", "--find-renames", "--no-ext-diff", "--no-textconv", "--ignore-submodules=dirty"]
        guard let output = range.git.run(arguments + what + [range.base, range.tip, "--"], limit: limit), output.status == 0 || output.isTruncated else { return nil }
        return output
    }

    /// First a record for each file, `:mode mode object object letter`, then its names. After all of them the lines, in the same order.
    private mutating func read(_ data: Data, _ section: ChangeSection) {
        var parts = data.split(separator: 0, omittingEmptySubsequences: false).makeIterator()
        var places: [String: Int] = [:]
        func text(_ part: Data?) -> String? { part.map { String(decoding: $0, as: UTF8.self) } }
        while let part = parts.next(), !part.isEmpty {
            if part.first == UInt8(ascii: ":") {
                let fields = String(decoding: part.dropFirst(), as: UTF8.self).split(separator: " ")
                guard fields.count == 5, let first = text(parts.next()) else { return }
                let kind: ChangeKind = switch fields[4].first {
                case "A": .added
                case "D": .deleted
                case "R": .renamed
                default: .modified
                }
                let last = kind == .renamed ? text(parts.next()) : first
                guard let last, !last.isEmpty else { return }
                func object(_ name: Substring) -> String? { name.allSatisfy { $0 == "0" } ? nil : String(name) }
                var file = ChangedFile(path: last, original: kind == .renamed ? first : nil, kind: kind, section: section)
                file.branch = BranchFile(range: range, old: object(fields[2]), new: object(fields[3]))
                places[last] = files.count
                files.append(file)
            } else {
                // `4 TAB 1 TAB name`, and for a renamed file no name here but two after it.
                let fields = part.split(separator: 9, maxSplits: 2, omittingEmptySubsequences: false)
                guard fields.count == 3 else { return }
                var name = text(Data(fields[2]))
                if fields[2].isEmpty { _ = parts.next(); name = text(parts.next()) }
                guard let place = name.flatMap({ places[$0] }) else { continue }
                files[place].branch?.added = text(Data(fields[0])).flatMap { Int($0) }
                files[place].branch?.removed = text(Data(fields[1])).flatMap { Int($0) }
            }
        }
    }
}

extension BranchChanges {
    /// `4 commits by Mara Lind`, or `by Mara Lind and 2 others`.
    /// - Parameter names: whether to say who wrote them.
    public func commitWords(names: Bool) -> String {
        let count = commits == 1 ? "1 commit" : "\(commits.formatted()) commits"
        guard names, let first = authors.first.map({ SmallFile.displayable($0) }), !first.isEmpty else { return count }
        return count + " by " + first + (authors.count == 1 ? "" : authors.count == 2 ? " and 1 other" : " and \((authors.count - 1).formatted()) others")
    }

    /// Beside the two branches.
    /// - Parameter uncommitted: how many changed files of the folder are not among these, because they are not committed.
    public func summary(names: Bool, uncommitted: Int) -> String { facts(names: names, uncommitted: uncommitted).joined(separator: " ") }

    /// Each a sentence, for where they are one below the other.
    public func facts(names: Bool, uncommitted: Int) -> [String] {
        [isTruncated || files.count > Self.most ? "Too many files to list all." : "", commitWords(names: names) + ".",
         uncommitted == 0 ? "" : uncommitted == 1 ? "Leaves out 1 file you haven’t committed." : "Leaves out the \(uncommitted.formatted()) files you haven’t committed."]
            .filter { !$0.isEmpty }
    }

    /// As many as a list shows.
    public static let most = 5_000
}
