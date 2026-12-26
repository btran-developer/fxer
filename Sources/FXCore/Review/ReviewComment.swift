import Foundation

/// What a person has to say about some lines of a file, for the agent that wrote them.
public struct ReviewComment: Codable, Sendable, Equatable, Identifiable {
    /// A line as it is shown: with its number before, after, or both.
    public struct Line: Sendable, Equatable {
        public let old: Int?
        public let new: Int?
        public let text: String
        public init(old: Int?, new: Int?, text: String) { (self.old, self.new, self.text) = (old, new, text) }

        /// Of a file as it is. By bytes: to Swift, a Windows line end is one character and not a newline.
        public static func all(in text: String) -> [Line] {
            text.utf8.split(separator: 10, omittingEmptySubsequences: false).enumerated().map { index, line in
                Line(old: nil, new: index + 1, text: String(Substring(line.last == 13 ? line.dropLast() : line)))
            }
        }
    }

    public let id: UUID
    /// Relative to the folder that is reviewed.
    public let path: String
    /// About lines that are no longer there. Their numbers are those from before.
    public let isAboutRemoved: Bool
    public let first: Int
    public let last: Int
    /// The lines themselves, because numbers move as soon as the agent goes on working.
    public let quote: [String]
    public var text: String

    static let quoted = 12

    /// Nil when none of the lines has a number, as between two parts of a difference, or when there is nothing to say.
    public init?(path: String, lines: [Line], text: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines), new = lines.filter { $0.new != nil }
        let chosen = new.isEmpty ? lines.filter { $0.old != nil } : new
        let numbers = chosen.compactMap { new.isEmpty ? $0.old : $0.new }
        guard !text.isEmpty, let first = numbers.first, let last = numbers.last else { return nil }
        id = UUID()
        self.path = path
        isAboutRemoved = new.isEmpty
        (self.first, self.last) = (first, last)
        quote = chosen.prefix(Self.quoted).map(\.text)
        self.text = text
    }

    /// Where it belongs now: the lines that still say the same, nearest to where they were. Nil when they are gone.
    public func place(in lines: [Line]) -> Int? {
        guard let start = quote.first else { return nil }
        func number(_ line: Line) -> Int? { isAboutRemoved ? (line.new == nil ? line.old : nil) : line.new }
        return lines.indices.filter { lines[$0].text == start && number(lines[$0]) != nil }.min { abs(number(lines[$0])! - first) < abs(number(lines[$1])! - first) }
    }

    private var lines: String {
        let range = first == last ? "line \(first)" : "lines \(first)–\(last)"
        return isAboutRemoved ? "removed \(range), numbered as before the change" : range
    }

    /// All of them as one message, which any agent understands. In the order of the files, so that it can work through them.
    public static func prompt(_ comments: [ReviewComment], in root: String) -> String {
        let sorted = comments.sorted { ($0.path, $0.first) < ($1.path, $1.first) }
        let intro = "I reviewed the files in \(shown(root)). Please address \(sorted.count == 1 ? "this comment" : "these \(sorted.count) comments"):"
        return ([intro] + sorted.enumerated().map { index, comment in
            let left = comment.last - comment.first + 1 - comment.quote.count
            let quote = comment.quote.map { "   > " + shown($0, limit: 300) } + (left > 0 && comment.quote.count == quoted ? ["   > …"] : [])
            let text = comment.text.split(separator: "\n", omittingEmptySubsequences: false).map { $0.isEmpty ? "" : "   " + shown(String($0), limit: 10_000) }
            return (["\(index + 1). \(shown(comment.path)), \(comment.lines)"] + quote + [""] + text).joined(separator: "\n")
        }).joined(separator: "\n\n") + "\n"
    }

    /// Pasted into a terminal, so nothing in a file's name or text may act as a key. A tab would complete a word there.
    private static func shown(_ text: String, limit: Int = 4_000) -> String { SmallFile.displayable(text.replacing("\t", with: "    "), limit: limit) }
}

/// The comments on one folder.
public struct ReviewComments: Codable, Sendable, Equatable {
    /// Not handed over yet.
    public private(set) var open: [ReviewComment] = []
    /// What was handed over last, in case it is needed once more.
    public private(set) var last: [ReviewComment] = []

    public init() {}
    public var isEmpty: Bool { open.isEmpty && last.isEmpty }

    public mutating func add(_ comment: ReviewComment) { open.append(comment) }

    /// Without words, it goes.
    public mutating func change(_ id: UUID, to text: String) {
        guard let index = open.firstIndex(where: { $0.id == id }) else { return }
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { open.remove(at: index) } else { open[index].text = text }
    }

    /// The open ones, which then count as handed over. Without any, the last ones again. Nil when there never were any.
    public mutating func handOver() -> [ReviewComment]? {
        if !open.isEmpty { (last, open) = (open, []) }
        return last.isEmpty ? nil : last
    }
}
