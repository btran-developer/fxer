import Foundation

/// One checkout of a repository. Read from git's own small files, without running git.
public struct Worktree: Sendable, Hashable {
    public let path: String
    /// Nil when a commit is checked out and not a branch.
    public let branch: String?
    /// The one the others were made from.
    public let isMain: Bool
    /// The one that was asked about.
    public let isCurrent: Bool

    public var name: String { PathTools.name(of: path) }

    /// Blocking, and one may be on a disk that never answers. The main one first, then by name. Empty when there is only one.
    public static func all(of project: ProjectInfo) -> [Worktree] {
        // The last folder is the one all worktrees share.
        guard project.isRepository, project.checkout != .submodule, let shared = project.gitFolders.last else { return [] }
        let notes = TreeWalker.entries(of: Disk.join(shared, "worktrees")).filter(\.isFolder).prefix(200)
        let current = PathTools.realPath(project.root) ?? project.root
        var found: [Worktree] = []
        for note in notes {
            let folder = Disk.join(shared, "worktrees/" + note.name)
            guard let text = SmallFile.text(folder + "/gitdir", limit: 5_000)?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { continue }
            let file = PathTools.normalize(text.hasPrefix("/") ? text : folder + "/" + text)
            // Deleted without telling git, on a disk that isn't there, or never a worktree of this repository.
            guard PathTools.name(of: file) == ".git", leadsBack(file, to: folder), let path = PathTools.parent(of: file).map({ PathTools.realPath($0) ?? $0 }) else { continue }
            found.append(Worktree(path: path, branch: branch(in: folder), isMain: false, isCurrent: path == current))
        }
        guard !found.isEmpty else { return [] }
        found.sort { NaturalOrder.compare(.init($0.name), .init($1.name)) == .orderedAscending }
        // A bare repository has no checkout of its own.
        guard PathTools.name(of: shared) == ".git", let main = PathTools.parent(of: shared).map({ PathTools.realPath($0) ?? $0 }) else { return found }
        return [Worktree(path: main, branch: branch(in: shared), isMain: true, isCurrent: main == current)] + found
    }

    /// Whether a checkout's `.git` file names this note, as this note names it. Anybody can write a path into a note.
    private static func leadsBack(_ file: String, to note: String) -> Bool {
        guard let text = SmallFile.text(file, limit: 5_000), text.hasPrefix("gitdir: "), let parent = PathTools.parent(of: file) else { return false }
        let target = text.dropFirst(8).trimmingCharacters(in: .whitespacesAndNewlines)
        let path = PathTools.normalize(target.hasPrefix("/") ? target : parent + "/" + target)
        return (PathTools.realPath(path) ?? path) == (PathTools.realPath(note) ?? note)
    }

    private static func branch(in folder: String) -> String? {
        guard let head = SmallFile.text(folder + "/HEAD", limit: 5_000), head.hasPrefix("ref: refs/heads/") else { return nil }
        return head.dropFirst("ref: refs/heads/".count).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
