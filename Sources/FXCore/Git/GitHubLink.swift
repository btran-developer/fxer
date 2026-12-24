import Foundation

/// The web address of a file, as its repository on GitHub shows it.
public enum GitHubLink {
    public enum Reason: Error, Equatable, Sendable {
        case noRepository, noRemote, noCommits, untracked

        public var text: String {
            switch self {
            case .noRepository: "Not in a Git repository"
            case .noRemote: "No GitHub remote"
            case .noCommits: "No commits yet"
            case .untracked: "Not tracked by Git"
            }
        }
    }

    public struct Repository: Equatable, Sendable {
        public let owner: String
        public let name: String
    }

    /// Reads SSH and HTTPS addresses. Keeps the owner and name only, so a password or token in the address goes nowhere.
    public static func repository(fromRemote address: String) -> Repository? {
        let part = /[A-Za-z0-9._-]+/
        var path: Substring
        if let match = address.wholeMatch(of: /(?i)(?:https?|ssh|git):\/\/(?:[^\/@]*@)?(?:www\.|ssh\.)?github\.com(?::\d+)?\/(.+)/) {
            path = match.1
        } else if let match = address.wholeMatch(of: /(?i)(?:[^\/@:]+@)?(?:ssh\.)?github\.com:(.+)/) {
            path = match.1
        } else {
            return nil
        }
        while path.hasPrefix("/") { path = path.dropFirst() }
        while path.hasSuffix("/") { path = path.dropLast() }
        if path.hasSuffix(".git") { path = path.dropLast(4) }
        let pieces = path.split(separator: "/", omittingEmptySubsequences: false)
        guard pieces.count == 2, pieces.allSatisfy({ $0.wholeMatch(of: part) != nil && $0 != "." && $0 != ".." }) else { return nil }
        return Repository(owner: String(pieces[0]), name: String(pieces[1]))
    }

    static func address(_ repository: Repository, reference: String, path: String, isFolder: Bool) -> String {
        let base = "https://github.com/\(repository.owner)/\(repository.name)"
        let kind = isFolder ? "tree" : "blob"
        return "\(base)/\(kind)/\(PathFormats.urlPath(reference))" + (path.isEmpty ? "" : "/" + PathFormats.urlPath(path))
    }

    /// Blocking; asks git a few quick questions.
    public static func make(for path: String, isFolder: Bool) -> Result<String, Reason> {
        // From inside the folder, git itself says where that is in the repository, links and all.
        let folder = isFolder ? path : PathTools.parent(of: path) ?? "/"
        let git = Git(in: folder)
        guard git.line(["rev-parse", "--is-inside-work-tree"]) == "true" else { return .failure(.noRepository) }
        guard let commit = git.line(["rev-parse", "--verify", "--quiet", "HEAD"]) else {
            return .failure(remote(git, branch: nil) == nil ? .noRemote : .noCommits)
        }
        let branch = git.line(["symbolic-ref", "--quiet", "--short", "HEAD"])
        guard let repository = remote(git, branch: branch) else { return .failure(.noRemote) }

        let prefix = git.line(["rev-parse", "--show-prefix"]) ?? ""
        let inside = isFolder ? String(prefix.hasSuffix("/") ? prefix.dropLast() : prefix[...]) : prefix + PathTools.name(of: path)
        let tracked = git.run(["ls-files", "-z", "--", isFolder ? "." : PathTools.name(of: path)])
        guard let tracked, tracked.status == 0, !tracked.text.isEmpty else { return .failure(.untracked) }
        return .success(address(repository, reference: branch ?? commit, path: inside, isFolder: isFolder))
    }

    /// The branch's own remote, then origin, then any other on GitHub.
    private static func remote(_ git: Git, branch: String?) -> Repository? {
        var names = (git.line(["remote"]) ?? "").split(separator: "\n").map(String.init)
        names.sort { a, _ in a == "origin" }
        if let branch, let own = git.line(["config", "--get", "branch.\(branch).remote"]) { names.insert(own, at: 0) }
        return names.lazy.compactMap { git.line(["config", "--get", "remote.\($0).url"]) }.compactMap(repository(fromRemote:)).first
    }
}
