import Foundation

/// A branch of this Mac, or one of a remote as it was last fetched.
public struct Branch: Sendable, Hashable {
    /// As git writes it in full, `refs/heads/fix/tide` or `refs/remotes/origin/fix/tide`. So a branch that is called `origin/main` is never taken for the other.
    public let reference: String
    /// Without the remote.
    public let name: String
    public let remote: String?
    public let commit: String
    /// Of its last commit.
    public let date: Date
    public let author: String

    /// `fix/tide` or `origin/fix/tide`.
    public var title: String { remote.map { $0 + "/" + name } ?? name }

    /// The same for a reference alone, also for a commit without a branch.
    public static func title(of reference: String) -> String {
        for start in ["refs/heads/", "refs/remotes/"] where reference.hasPrefix(start) { return String(reference.dropFirst(start.count)) }
        return "at " + reference.prefix(7)
    }
}

/// All branches of a repository, from one reading. Nothing here goes online.
public struct Branches: Sendable, Equatable {
    /// The latest commit first.
    public internal(set) var all: [Branch] = []
    /// What each remote had checked out when it was cloned: its default branch, by the remote's name.
    public internal(set) var defaults: [String: String] = [:]
    /// None yet.
    public static let none = Branches()

    /// Origin first, or whichever takes its place.
    public internal(set) var remotes: [String] = []

    public var local: [Branch] { all.filter { $0.remote == nil } }
    public func of(_ remote: String) -> [Branch] { all.filter { $0.remote == remote } }
    public func branch(_ reference: String) -> Branch? { all.first { $0.reference == reference } }

    /// Blocking. Nil when git is missing, refuses or takes too long.
    public static func load(_ root: String) -> Branches? {
        let git = Git(in: root, timeout: 20)
        guard let output = git.run(["for-each-ref", "--sort=-committerdate", "--format=" + format, "refs/heads", "refs/remotes"]), output.status == 0, !output.isTruncated else { return nil }
        return parse(output.data, remotes: remotes(git))
    }

    private static let format = ["refname", "symref", "objecttype", "objectname", "committerdate:unix", "authorname"].map { "%(\($0))" }.joined(separator: "%00")

    /// Their names, from the config alone.
    static func remotes(_ git: Git) -> [String] {
        guard let found = git.run(["config", "--null", "--name-only", "--get-regexp", "^remote\\..*\\.url$"]), found.status == 0 else { return [] }
        let names = found.data.split(separator: 0).map { String(decoding: $0.dropFirst("remote.".utf8.count).dropLast(".url".utf8.count), as: UTF8.self) }
        return Set(names).sorted { ($0 == "origin" ? 0 : 1, $0) < ($1 == "origin" ? 0 : 1, $1) }
    }

    static func parse(_ data: Data, remotes: [String]) -> Branches {
        var found = Branches(remotes: remotes)
        // A remote's name can have a slash, and then one can begin like another.
        let longest = remotes.sorted { $0.utf8.count > $1.utf8.count }
        for line in data.split(separator: 10) {
            let parts = line.split(separator: 0, maxSplits: 5, omittingEmptySubsequences: false).map { String(decoding: $0, as: UTF8.self) }
            guard parts.count == 6 else { continue }
            let reference = parts[0]
            var name = reference, remote: String?
            if reference.hasPrefix("refs/heads/") {
                name = String(reference.dropFirst("refs/heads/".count))
            } else {
                name = String(reference.dropFirst("refs/remotes/".count))
                // One that was removed from the config can have left branches behind.
                let owner = longest.first { name.hasPrefix($0 + "/") } ?? name.split(separator: "/").first.map(String.init) ?? ""
                guard name.utf8.count > owner.utf8.count + 1 else { continue }
                name = String(name.dropFirst(owner.count + 1))
                remote = owner
            }
            if let remote, !parts[1].isEmpty {
                if name == "HEAD" { found.defaults[remote] = parts[1] }
                continue
            }
            guard parts[2] == "commit" else { continue }
            found.all.append(Branch(reference: reference, name: name, remote: remote, commit: parts[3], date: Date(timeIntervalSince1970: Double(parts[4]) ?? 0), author: parts[5]))
        }
        return found
    }

    /// Where a branch most likely goes: the remote's default branch as it was last fetched, or else the main one here. Nil when there is no such branch.
    public var usualTarget: String? {
        let known = Set(all.map(\.reference))
        for remote in remotes {
            if let named = defaults[remote], known.contains(named) { return named }
            for name in ["main", "master"] where known.contains("refs/remotes/\(remote)/\(name)") { return "refs/remotes/\(remote)/\(name)" }
        }
        return ["main", "master", "trunk", "develop"].lazy.map { "refs/heads/" + $0 }.first(where: known.contains)
    }

    /// Whether something at this path below the shared git folder can change what `load` says.
    public static func isNoted(at path: String) -> Bool { path == "packed-refs" || path == "refs" || path.hasPrefix("refs/heads") || path.hasPrefix("refs/remotes") }

    /// When git last heard from a remote, if it has since the repository was cloned.
    /// - Parameter folders: the project's own git folder and the shared one. Each worktree notes its own fetches.
    public static func lastFetch(_ folders: [String]) -> Date? {
        folders.compactMap { Stamp($0 + "/FETCH_HEAD")?.modified }.max().map { Date(timeIntervalSince1970: Double($0) / 1e9) }
    }
}

/// The targets that somebody picked, each for one branch of one repository. The latest are last.
public struct ChosenTargets: Codable, Sendable, Equatable {
    private struct Choice: Codable, Equatable { let repository: String, branch: String, target: String }
    private var choices: [Choice] = []
    static let most = 300

    public init() {}

    public func target(of branch: String, in repository: String) -> String? { choices.last { $0.repository == repository && $0.branch == branch }?.target }

    /// - Parameter target: nil goes back to the usual one.
    public mutating func choose(_ target: String?, for branch: String, in repository: String) {
        choices.removeAll { $0.repository == repository && $0.branch == branch }
        if let target { choices.append(Choice(repository: repository, branch: branch, target: target)) }
        choices.removeFirst(max(0, choices.count - Self.most))
    }
}
