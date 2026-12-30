import Foundation

/// What became of a comment, as far as the files on the disk can tell. Never whether it is right.
public struct Answer: Sendable, Hashable {
    public enum State: Sendable, Hashable {
        case same, changed
        /// The lines are the same, but something right beside them is not.
        case nearby
        case deleted
        /// What was gone is there again.
        case back
        /// There is no copy to compare with.
        case unknown
        /// The file changed, but whether these lines did can't be told: they are not in the copy, or it can't be compared line by line.
        case unclear
        /// There is a reply that no agent has got yet, so nothing is compared.
        case waiting

        /// Whether the row of the comment shows a difference.
        public var isChange: Bool { self != .same && self != .unknown && self != .unclear && self != .waiting }
        /// Whether its file is spoken for, and no change without a comment.
        public var coversFile: Bool { isChange || self == .waiting }
    }

    public let comment: ReviewComment
    public let state: State

    /// Where to look: rows in the difference, or else the line in the file now.
    public struct Place: Sendable, Equatable {
        public var state: State
        public var rows: ClosedRange<Int>?
        public var line: Int?
    }

    /// How many unchanged lines may stand between its own and a change that still counts as beside them, such as an empty one.
    static let near = 1
    /// Larger files are not read for this.
    static let sizeLimit = 20_000_000

    /// Blocking. Rows for all comments that an agent got and nobody settled, in the order of the message.
    public static func rows(_ comments: [ReviewComment], _ look: KeptCopies.Look?, in root: String) -> [ChangedFile] {
        comments.sorted { ($0.number ?? 0, $0.path, $0.first, $0.text) < ($1.number ?? 0, $1.path, $1.first, $1.text) }.map { comment in
            let asked = comment.isWaiting ? nil : look?.asked[comment.id]
            var kept: KeptState?, isGone = Stamp(Disk.join(root, comment.path)) == nil
            if case .changed(let change) = asked { kept = change.kept; isGone = change.kind == .deleted }
            let state = comment.isWaiting ? .waiting : place(of: comment, asked, in: root).state
            return ChangedFile(path: comment.path, original: nil, kind: isGone ? .deleted : .modified, section: .asked, kept: kept, answer: Answer(comment: comment, state: state))
        }
    }

    /// What changed besides. A file is left out only when a comment's own row already shows how it changed, or will once the reply is answered.
    public static func others(_ look: KeptCopies.Look?, besides rows: [ChangedFile]) -> [ChangedFile] {
        let shown = Set(rows.filter { $0.answer?.state.coversFile == true }.map(\.path))
        return (look?.round ?? []).filter { !shown.contains($0.path) }
    }

    /// Blocking.
    public static func place(of comment: ReviewComment, _ asked: KeptCopies.Asked?, in root: String) -> Place {
        guard case .changed(let change) = asked else { return Place(state: asked == nil ? .unknown : .same) }
        switch change.kind {
        case .deleted: return Place(state: .deleted)
        case .added: return Place(state: .back)
        default: break
        }
        if comment.isAboutFile { return Place(state: .changed) }
        guard let copy = change.kept?.copy else { return Place(state: .unknown) }
        guard let diff = Diff.load(from: copy, to: Disk.join(root, change.path)), let before = lines(of: copy) else { return Place(state: .unclear) }
        return place(of: comment, in: diff, before: before)
    }

    /// Nil for anything but a file of text that isn't too large.
    static func lines(of path: String) -> [ReviewComment.Line]? {
        guard let stamp = Stamp(path), stamp.type == S_IFREG, let data = try? Data(contentsOf: URL(filePath: path), options: .mappedIfSafe), data.count <= sizeLimit else { return nil }
        return ReviewComment.Line.all(in: String(decoding: data, as: UTF8.self))
    }

    /// - Parameter before: the whole file as it was when the comment was given to the agent.
    public static func place(of comment: ReviewComment, in diff: Diff, before: [ReviewComment.Line]) -> Place {
        if comment.isAboutFile { return Place(state: .changed) }
        if diff.isBinary { return Place(state: .unclear) }
        let lines = diff.lines
        if comment.isAboutRemoved {
            return run(comment.quote, in: lines).map { Place(state: .back, rows: $0, line: lines[$0.lowerBound].new) } ?? Place(state: diff.isTruncated ? .unclear : .same)
        }
        // Such as when it was changed already between writing the comment and copying it. Nobody compared these lines then.
        guard let start = comment.place(in: before) else { return Place(state: .unclear) }
        let first = start + 1, last = first + comment.last - comment.first
        var old = 0, shift = 0, touched: [Int] = [], beside: [Int] = []
        for (index, line) in lines.enumerated() {
            if let number = line.old { old = number }
            switch line.kind {
            case .removed:
                if first <= old, old <= last { touched.append(index) } else if first - near - 1 <= old, old <= last + near + 1 { beside.append(index) }
                if old < first { shift -= 1 }
            case .added:
                // It stands after line `old` of the file before.
                if first <= old, old < last { touched.append(index) } else if first - near - 1 <= old, old <= last + near { beside.append(index) }
                if old < first { shift += 1 }
            default: break
            }
        }
        // What was removed here and is added elsewhere, word for word, only moved.
        if !touched.isEmpty, comment.last - comment.first < comment.quote.count, let there = run(comment.quote, in: lines) {
            return Place(state: .same, line: lines[there.lowerBound].new)
        }
        if let from = touched.first, let to = touched.last { return Place(state: .changed, rows: whole(from...to, in: lines)) }
        // What git left out may be about these lines.
        if diff.isTruncated, old <= last + near { return Place(state: .unclear) }
        if let from = beside.first, let to = beside.last { return Place(state: .nearby, rows: whole(from...to, in: lines), line: first + shift) }
        return Place(state: .same, line: first + shift)
    }

    /// Lines that were added one below the other and say exactly this. Not for a lone bracket, which is everywhere.
    private static func run(_ quote: [String], in lines: [Diff.Line]) -> ClosedRange<Int>? {
        guard !quote.isEmpty, quote.joined().unicodeScalars.count(where: CharacterSet.alphanumerics.contains) >= 3, lines.count >= quote.count else { return nil }
        for start in 0...(lines.count - quote.count) where quote.indices.allSatisfy({ lines[start + $0].kind == .added && lines[start + $0].text == quote[$0] }) {
            return start...(start + quote.count - 1)
        }
        return nil
    }

    /// With what was changed together with it: a new line stands below those that it replaces.
    private static func whole(_ rows: ClosedRange<Int>, in lines: [Diff.Line]) -> ClosedRange<Int> {
        func isChange(_ index: Int) -> Bool { lines.indices.contains(index) && (lines[index].kind == .added || lines[index].kind == .removed) }
        var from = rows.lowerBound, to = rows.upperBound
        while isChange(from - 1) { from -= 1 }
        while isChange(to + 1) { to += 1 }
        return from...to
    }

    /// Blocking. The lines as they are now, for a reply. Empty when there are none to point at.
    public static func linesNow(_ comment: ReviewComment, _ asked: KeptCopies.Asked?, in root: String) -> [ReviewComment.Line] {
        guard case .changed(let change) = asked, change.kind == .modified, let copy = change.kept?.copy else { return [] }
        let place = place(of: comment, asked, in: root)
        // Its own lines are still there, maybe at another number. For `nearby` the rows are what changed beside them.
        if place.state == .nearby || place.state == .same, !comment.isAboutRemoved {
            guard let line = place.line, line > 0, let now = lines(of: Disk.join(root, change.path)) else { return [] }
            return Array(now.dropFirst(line - 1).prefix(comment.last - comment.first + 1))
        }
        guard let rows = place.rows, let diff = Diff.load(from: copy, to: Disk.join(root, change.path)), rows.upperBound < diff.lines.count else { return [] }
        return diff.lines[rows].map { .init(old: $0.old, new: $0.new, text: $0.text) }
    }
}
