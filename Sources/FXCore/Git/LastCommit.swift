import Foundation

/// The commit that last changed a file or something in a folder.
public struct LastCommit: Sendable, Equatable {
    /// All of it. Seven letters are enough to show.
    public let id: String
    public let author: String
    public let date: Date
    /// The first line of its message.
    public let subject: String

    /// Blocking, for at most `timeout`: in a long history the answer can be far back. Nil when there is none, or git can't say.
    /// - Parameter path: relative to the repository.
    public static func of(_ path: String, in root: String, timeout: TimeInterval = 5) -> LastCommit? {
        // Without signatures: checking them would start a program that the repository can name.
        let arguments = ["log", "-1", "--no-show-signature", "--no-patch", "--no-color", "--no-notes", "--format=%H%x00%an%x00%at%x00%s", "--", path.isEmpty ? "." : path]
        guard let line = Git(in: root, timeout: timeout, workTree: root).line(arguments) else { return nil }
        let parts = line.split(separator: "\0", maxSplits: 3, omittingEmptySubsequences: false)
        guard parts.count == 4, let seconds = TimeInterval(parts[2]) else { return nil }
        return LastCommit(id: String(parts[0]), author: SmallFile.displayable(String(parts[1]), limit: 80), date: Date(timeIntervalSince1970: seconds),
                          subject: SmallFile.displayable(String(parts[3]), limit: 200))
    }
}
