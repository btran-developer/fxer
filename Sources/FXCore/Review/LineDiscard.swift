import Foundation

/// A file with some of its changed lines as they were before. Made from a difference that somebody looks at, and only while that still holds.
public struct LineDiscard: Sendable, Equatable {
    /// Which lines, and of what.
    public struct Wish: Sendable {
        public let change: ChangedFile
        public let path: String
        /// The folder that the change counts from.
        public let root: String
        public let diff: Diff
        public let rows: ClosedRange<Int>

        public init(_ change: ChangedFile, at path: String, in root: String, _ diff: Diff, rows: ClosedRange<Int>) {
            (self.change, self.path, self.root, self.diff, self.rows) = (change, path, root, diff, rows)
        }

        /// Whether nothing of the difference is left afterwards.
        public var isAll: Bool { diff.changedLines(in: rows) == diff.added + diff.removed }
    }

    public enum Problem: Error, Equatable, Sendable {
        /// The file is no longer as it was shown.
        case changed
        /// It can't be put together line by line.
        case impossible
    }

    public let path: String
    let root: String
    /// The file that this was made from.
    let stamp: Stamp
    let content: [UInt8]
    public let lineCount: Int

    static let limit = 20_000_000

    /// Only where the file itself is what changed. What is staged is in git, which FXer never changes, and a new or deleted file has no lines that could stay.
    public static func isPossible(_ change: ChangedFile, _ diff: Diff) -> Bool {
        guard change.kind == .modified, !diff.isTruncated, !diff.isBinary, diff.added + diff.removed > 0 else { return false }
        return change.section == .notStaged || change.kept?.copy != nil
    }

    /// Blocking.
    public static func make(_ wish: Wish) -> Result<LineDiscard, Problem> {
        let change = wish.change, path = wish.path
        guard isPossible(change, wish.diff), wish.diff.changedLines(in: wish.rows) > 0 else { return .failure(.impossible) }
        guard let stamp = Stamp(path), stamp.type == S_IFREG else { return .failure(.changed) }
        let copy = change.kept?.copy
        // The rows were chosen in what was on show. An agent may have gone on since.
        guard let now = copy.map({ Diff.load(from: $0, to: path) }) ?? Diff.load(change, in: wish.root) else { return .failure(.impossible) }
        guard now.lines == wish.diff.lines else { return .failure(.changed) }
        guard let new = bytes(path), let old = copy.map(bytes) ?? stored(change, in: wish.root),
              let content = now.discarding(wish.rows, old: old, new: new) else { return .failure(.impossible) }
        guard stamp.isUnchanged(from: Stamp(path)) else { return .failure(.changed) }
        return .success(LineDiscard(path: path, root: wish.root, stamp: stamp, content: content, lineCount: now.changedLines(in: wish.rows)))
    }

    private static func bytes(_ path: String) -> [UInt8]? {
        guard case .success(let (data, size)) = SmallFile.read(path, limit: limit), size == data.count else { return nil }
        return Array(data)
    }

    /// What git compares the file with, as it is stored.
    private static func stored(_ change: ChangedFile, in root: String) -> [UInt8]? {
        guard let output = Git(in: root, workTree: root).run(["cat-file", "blob", ":0:" + change.path], limit: limit), output.status == 0, !output.isTruncated else { return nil }
        return Array(output.data)
    }
}
