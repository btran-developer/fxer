import Foundation

/// A file as a commit has it, while somebody looks at a branch. The same file in the folder can have other lines by now, and comments go by those.
///
/// A comment is shown only where that is certain: a line such as `}` is there many times.
public struct ShownLines: Sendable {
    /// Which version of the file it is.
    public let blob: String
    /// The version before, for lines that the branch removes.
    let old: String?
    private let shown: [String]
    /// Nil when the comments are about the commit alone, or the file isn't in the folder.
    private let folder: [String]?
    /// How many lines at the beginning and at the end are the same in both.
    private let head: Int, tail: Int

    /// Blocking.
    /// - Parameter path: the file in the folder, when the comments are about that.
    public init?(_ file: BranchFile, folder path: String?) {
        guard let blob = file.new ?? file.old else { return nil }
        // Of one that is gone only the removed lines are on show. In one that is too large no place is certain.
        let text = file.new == nil ? "" : file.contents(limit: Self.limit).map { String(decoding: $0, as: UTF8.self) } ?? ""
        self.init(blob: blob, old: file.old, shown: text, folder: path.flatMap(Self.read))
    }

    private static let limit = 4_000_000

    private static func read(_ path: String) -> String? {
        var info = stat()
        guard lstat(path, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_size <= limit else { return nil }
        return FileManager.default.contents(atPath: path).map { String(decoding: $0, as: UTF8.self) }
    }

    init(blob: String, old: String?, shown: String, folder: String?) {
        (self.blob, self.old) = (blob, old)
        let lines = ReviewComment.Line.all(in: shown).map(\.text), other = folder.map { ReviewComment.Line.all(in: $0).map(\.text) }
        (self.shown, self.folder) = (lines, other)
        let same = zip(lines, other ?? []).prefix { $0 == $1 }.count
        head = same
        tail = zip(lines.dropFirst(same).reversed(), (other ?? []).dropFirst(same).reversed()).prefix { $0 == $1 }.count
    }

    // MARK: Where a comment is

    /// The row for a comment, among those on show. Nil when it can't be told, or is outside of them.
    public func place(of comment: ReviewComment, in rows: [ReviewComment.Line]) -> Int? {
        guard !comment.quote.isEmpty, !comment.isAboutFile else { return nil }
        if comment.isAboutRemoved { return removed(comment, in: rows) }
        return number(of: comment).flatMap { number in rows.firstIndex { $0.new == number } }
    }

    /// A comment on lines that aren't on show.
    public struct Stray: Sendable, Equatable {
        public let comment: ReviewComment
        /// The lines are in this version, but not in the part on show, because nothing changes there any more. Otherwise the comment is about an earlier version.
        public let isThere: Bool
        /// Their number in this version, if they are there.
        public let line: Int?
    }

    /// Those without a row, in the order of the file.
    public func strays(among comments: [ReviewComment], in rows: [ReviewComment.Line]) -> [Stray] {
        comments.filter { !$0.isAboutFile && place(of: $0, in: rows) == nil }.sorted(by: ReviewComment.isBefore).map { comment in
            if comment.isAboutRemoved { let isSame = comment.blob != nil && comment.blob == old; return Stray(comment: comment, isThere: isSame, line: isSame ? comment.first : nil) }
            let line = number(of: comment)
            return Stray(comment: comment, isThere: line != nil, line: line)
        }
    }

    private func number(of comment: ReviewComment) -> Int? {
        let first = comment.first, quote = comment.quote
        if comment.blob == blob, Self.has(quote, at: first, in: shown) { return first }
        if comment.blob == nil, let folder, Self.has(quote, at: first, in: folder) { return moved(quote, first, from: folder, to: shown) }
        return Self.only(quote, in: shown)
    }

    private func removed(_ comment: ReviewComment, in rows: [ReviewComment.Line]) -> Int? {
        let found = rows.indices.filter { start in
            comment.quote.indices.allSatisfy { index in
                let row = start + index
                return row < rows.count && rows[row].new == nil && rows[row].old != nil && ReviewComment.isSame(rows[row].text, comment.quote[index])
            }
        }
        if comment.blob != nil, comment.blob == old { return found.first { rows[$0].old == comment.first } }
        return found.count == 1 ? found[0] : nil
    }

    /// For a new comment: the lines with the numbers that they have in the folder, and nil in place of the version. When they aren't there any more, as they are, with the version that the numbers are from.
    public func noted(_ lines: [ReviewComment.Line]) -> (lines: [ReviewComment.Line], blob: String?) {
        let new = lines.filter { $0.new != nil }
        guard let first = new.first?.new else { return (lines, old) }
        guard let folder, let start = moved(new.map(\.text), first, from: shown, to: folder) else { return (lines, blob) }
        return (new.map { .init(old: $0.old, new: $0.new! - first + start, text: $0.text) }, nil)
    }

    /// The same lines in the other version: certain at the beginning and the end, and in between only when they are there once in both.
    private func moved(_ quote: [String], _ first: Int, from: [String], to: [String]) -> Int? {
        if first - 1 + quote.count <= head { return first }
        if first - 1 >= from.count - tail { return first + to.count - from.count }
        return Self.only(quote, in: from) == nil ? nil : Self.only(quote, in: to)
    }

    private static func has(_ quote: [String], at first: Int, in lines: [String]) -> Bool {
        first >= 1 && first - 1 + quote.count <= lines.count && quote.indices.allSatisfy { ReviewComment.isSame(lines[first - 1 + $0], quote[$0]) }
    }

    /// Where these lines are, if that is one place only.
    private static func only(_ quote: [String], in lines: [String]) -> Int? {
        var found: Int?
        for first in 1...max(1, lines.count) where has(quote, at: first, in: lines) {
            if found != nil { return nil }
            found = first
        }
        return found
    }
}
