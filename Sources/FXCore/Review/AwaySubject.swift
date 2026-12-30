import Foundation

/// What a comment can be about without being in any folder: a branch that isn't checked out, or a merge request. Such comments are kept like those on a folder's files,
/// under a name that no folder can have, and never handed to an agent as if they were about the files there.
public struct AwaySubject: Hashable, Sendable {
    public enum What: Hashable, Sendable {
        /// A full reference.
        case branch(String)
        case request(remote: String, number: Int)
    }

    /// The repository's own folder, the same for each of its worktrees.
    public let place: String
    public let what: What

    public init(_ what: What, in place: String) { (self.what, self.place) = (what, place) }

    /// No path has this letter.
    private static let border: Character = "\0"

    /// In place of the folder that other comments are about.
    public var key: String {
        let words = switch what {
        case .branch(let name): ["branch", name]
        case .request(let remote, let number): ["request", remote, String(number)]
        }
        return ([place] + words).joined(separator: String(Self.border))
    }

    /// Nil for a folder.
    public init?(_ key: String) {
        let parts = key.split(separator: Self.border, omittingEmptySubsequences: false).map(String.init)
        if parts.count == 3, parts[1] == "branch" { self.init(.branch(parts[2]), in: parts[0]) }
        else if parts.count == 4, parts[1] == "request", let number = Int(parts[3]) { self.init(.request(remote: parts[2], number: number), in: parts[0]) }
        else { return nil }
    }

    /// The folder to look for on the disk: without it, nobody can want these comments any more.
    static func folder(of root: String) -> String { AwaySubject(root)?.place ?? root }
}

extension ReviewComment {
    /// One message for whoever should get these. FXer sends it nowhere.
    /// - Parameters:
    ///   - subject: such as `MR 128`, or the branch.
    ///   - author: who wrote the commits, if it is one person.
    public static func prompt(_ comments: [ReviewComment], about subject: String, isRequest: Bool, by author: String?, into target: String?) -> String {
        let name = (isRequest ? "" : "the branch ") + shown(subject)
        // An agent that gets this in a project would otherwise look for these lines in the files there.
        let warning = (isRequest ? "They are about that request as it is on the server" : "They are about that branch, which isn’t checked out here") + ", and not about the files in this folder. Please change nothing here for them."
        return (["My review comments on \(name)\(author.map { " (\(shown($0)))" } ?? "")\(target.map { ", into \(shown($0))" } ?? ""):", warning]
            + comments.sorted(by: isBefore).enumerated().map { $1.entry($0 + 1, notes: []) }).joined(separator: "\n\n") + "\n"
    }
}
