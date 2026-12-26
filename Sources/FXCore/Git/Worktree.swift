import Foundation

/// One checkout of a repository. Read from git's own small files, without running git.
public struct Worktree: Sendable, Hashable {
    public let path: String
    /// Nil when a commit is checked out and not a branch.
    public let branch: String?
    /// The commit, when there is no branch.
    public let commit: String?
    /// Agents often name every worktree after the repository, so the name alone doesn't tell them apart:
    /// `.claude/worktrees/name` inside the main folder, otherwise `~/.codex/worktrees/ab12/hangar`.
    public let location: String
    /// The one the others were made from.
    public let isMain: Bool
    /// The one that was asked about.
    public let isCurrent: Bool
    /// Where git keeps what it knows about this one. The main one has the shared folder instead.
    var note: String?

    public var name: String { PathTools.name(of: path) }
    /// `side`, or `at 1a2b3c4`.
    public var checkedOut: String { branch ?? commit.map { "at " + $0.prefix(7) } ?? "No branch" }
    public var shortLocation: String { PathFormats.shortened(location, to: 52) }

    /// More than this are not looked at, and then nobody is told a number.
    public static let most = 2_000

    private static func location(_ path: String, main: String?, home: String) -> String {
        if let main, let inside = PathFormats.relative(path, to: main), inside != "." { return inside }
        return PathFormats.relative(path, to: home).map { $0 == "." ? "~" : "~/" + $0 } ?? path
    }

    /// Blocking, and one may be on a disk that never answers. The main one first, then by name. Empty when there is only one.
    public static func all(of project: ProjectInfo, home: String = NSHomeDirectory()) -> [Worktree] {
        // The last folder is the one all worktrees share.
        guard project.isRepository, project.checkout != .submodule, let shared = project.gitFolders.last else { return [] }
        let notes = TreeWalker.entries(of: Disk.join(shared, "worktrees")).filter(\.isFolder).prefix(most)
        // A bare repository has no checkout of its own.
        let main = PathTools.name(of: shared) == ".git" ? PathTools.parent(of: shared).map { PathTools.realPath($0) ?? $0 } : nil
        let home = PathTools.realPath(home) ?? home
        let current = PathTools.realPath(project.root) ?? project.root
        var found: [Worktree] = []
        for note in notes {
            let folder = Disk.join(shared, "worktrees/" + note.name)
            guard let text = SmallFile.text(folder + "/gitdir", limit: 5_000)?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { continue }
            let file = PathTools.normalize(text.hasPrefix("/") ? text : folder + "/" + text)
            // Deleted without telling git, on a disk that isn't there, or never a worktree of this repository.
            guard PathTools.name(of: file) == ".git", leadsBack(file, to: folder), let path = PathTools.parent(of: file).map({ PathTools.realPath($0) ?? $0 }) else { continue }
            let head = head(in: folder)
            found.append(Worktree(path: path, branch: head.branch, commit: head.commit, location: location(path, main: main, home: home), isMain: false, isCurrent: path == current, note: folder))
        }
        guard !found.isEmpty else { return [] }
        found.sort {
            let order = NaturalOrder.compare(.init($0.name), .init($1.name))
            return order == .orderedSame ? $0.path < $1.path : order == .orderedAscending
        }
        guard let main else { return found }
        let head = head(in: shared)
        return [Worktree(path: main, branch: head.branch, commit: head.commit, location: location(main, main: nil, home: home), isMain: true, isCurrent: main == current, note: shared)] + found
    }

    /// Whether a checkout's `.git` file names this note, as this note names it. Anybody can write a path into a note.
    private static func leadsBack(_ file: String, to note: String) -> Bool {
        guard let text = SmallFile.text(file, limit: 5_000), text.hasPrefix("gitdir: "), let parent = PathTools.parent(of: file) else { return false }
        let target = text.dropFirst(8).trimmingCharacters(in: .whitespacesAndNewlines)
        let path = PathTools.normalize(target.hasPrefix("/") ? target : parent + "/" + target)
        return (PathTools.realPath(path) ?? path) == (PathTools.realPath(note) ?? note)
    }

    /// Whether this folder is a second checkout of some repository, whichever tool made it.
    static func isOne(_ folder: String) -> Bool {
        SmallFile.text(folder + "/.git", limit: 5_000)?.contains("/worktrees/") == true
    }

    private static func head(in folder: String) -> (branch: String?, commit: String?) {
        guard let head = SmallFile.text(folder + "/HEAD", limit: 5_000)?.trimmingCharacters(in: .whitespacesAndNewlines) else { return (nil, nil) }
        if head.hasPrefix("ref: refs/heads/") { return (String(head.dropFirst("ref: refs/heads/".count)), nil) }
        return (nil, head.count >= 40 && head.allSatisfy(\.isHexDigit) ? head : nil)
    }

    /// Whether something at this path below the shared git folder can change what `all` says. Git writes a worktree's
    /// files one after the other, so the folder's appearance alone is too early to look.
    public static func isNoted(at path: String) -> Bool {
        let parts = path.split(separator: "/")
        return parts.first == "worktrees" && parts.count <= 2
    }

    /// Whether this path below a repository's folder is inside a checkout that an agent keeps there. To git that is one entry, whatever happens in it.
    public static func isInsideOne(_ path: String) -> Bool {
        let parts = path.split(separator: "/")
        return zip(parts, parts.dropFirst()).enumerated().contains { $1 == (".claude", "worktrees") && parts.count > $0 + 3 }
    }
}
