import Foundation

/// What a person has to say about some lines of a file, for the agent that wrote them.
public struct ReviewComment: Codable, Sendable, Hashable, Identifiable {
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
    /// About the file as such. It has no lines then.
    public let isAboutFile: Bool
    /// About lines that are no longer there. Their numbers are those from before.
    public let isAboutRemoved: Bool
    public let first: Int
    public let last: Int
    /// The lines themselves, because numbers move as soon as the agent goes on working.
    public let quote: [String]
    public var text: String
    /// To be answered, without changing anything.
    public var isQuestion: Bool
    /// Asked once more, because the last answer wasn't right.
    public internal(set) var isRepeated = false
    /// What was checked out when it was written. Another branch can take its place in the same folder before an agent gets it.
    public internal(set) var branch: String?
    /// In which round it was given to an agent, and its number in that message, which stays the same. Nil while it waits to be copied.
    /// What became of it is never stored: that is found by comparing files, so nobody can claim it.
    public internal(set) var given: Given?
    public struct Given: Codable, Sendable, Hashable {
        public let round: UUID
        public let number: Int
    }
    /// What the agent says that it did, in its own words. It changes nothing else: neither what FXer found by comparing, nor whether this is settled.
    public internal(set) var said: String?

    /// As `scripts/fxer` tells it, too.
    static let answerLimit = 1_000
    static let quoted = 12

    /// Nil when none of the lines has a number, as between two parts of a difference, or when there is nothing to say.
    public init?(path: String, lines: [Line], text: String, isQuestion: Bool = false) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines), new = lines.filter { $0.new != nil }
        let chosen = new.isEmpty ? lines.filter { $0.old != nil } : new
        let numbers = chosen.compactMap { new.isEmpty ? $0.old : $0.new }
        guard !text.isEmpty, let first = numbers.first, let last = numbers.last else { return nil }
        id = UUID()
        self.path = path
        self.isQuestion = isQuestion
        isAboutFile = false
        isAboutRemoved = new.isEmpty
        (self.first, self.last) = (first, last)
        quote = chosen.prefix(Self.quoted).map(\.text)
        self.text = text
    }

    /// About a whole file, whatever is in it.
    public init?(path: String, text: String, isQuestion: Bool = false) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        id = UUID()
        (self.path, self.text, self.isQuestion) = (path, text, isQuestion)
        (isAboutFile, isAboutRemoved, first, last, quote) = (true, false, 0, 0, [])
    }

    /// Such as `line 12`, for people.
    public var placeName: String { isAboutFile ? "whole file" : (isAboutRemoved ? "removed " : "") + (first == last ? "line \(first)" : "lines \(first)–\(last)") }

    /// Where it belongs now: the lines that still say the same, nearest to where they were. Nil when they are gone.
    public func place(in lines: [Line]) -> Int? {
        guard let start = quote.first else { return nil }
        func number(_ line: Line) -> Int? { isAboutRemoved ? (line.new == nil ? line.old : nil) : line.new }
        return lines.indices.filter { Self.isSame(lines[$0].text, start) && number(lines[$0]) != nil }.min { abs(number(lines[$0])! - first) < abs(number(lines[$1])! - first) }
    }

    /// The preview cuts very long lines, and then only the beginning is known.
    private static func isSame(_ a: String, _ b: String) -> Bool {
        func isBeginning(_ short: String, of long: String) -> Bool {
            short.utf8.count > PreviewText.lineLimit && short.last == "…" && short.count == PreviewText.lineLimit + 1 && long.hasPrefix(short.dropLast())
        }
        return a == b || isBeginning(a, of: b) || isBeginning(b, of: a)
    }

    /// `src/a.ts, line 12`. In the message, and so in the agent's answer.
    private var heading: String { "\(Self.shown(path)), \(placeName)" }

    /// As in the message.
    static func isBefore(_ a: ReviewComment, _ b: ReviewComment) -> Bool { (a.path, a.first) < (b.path, b.first) }

    /// All of them as one message, which any agent understands. In the order of the files, so that it can work through them.
    public static func prompt(_ comments: [ReviewComment], in root: String) -> String {
        let sorted = comments.sorted { ($0.given?.number ?? 0, $0.path, $0.first) < ($1.given?.number ?? 0, $1.path, $1.first) }
        let branches = Set(sorted.map(\.branch)), common = branches.count == 1 ? branches.first ?? nil : nil
        let intro = "I reviewed the files in \(shown(root))\(common.map { ", on the branch \(shown($0))" } ?? ""). Please address \(sorted.count == 1 ? "this comment" : "these \(sorted.count) comments"):"
        // Without this, an agent sums up what it did, and nobody can tell which part answers which comment.
        let end = sorted.count < 2 ? [] : ["When you are done, answer each comment in a line of its own that begins with its number, its place and a few words of mine, such as:\n\(sorted[0].given?.number ?? 1). \(sorted[0].heading) (“…”): what you did."]
        return ([intro] + sorted.enumerated().map { index, comment in
            let left = comment.last - comment.first + 1 - comment.quote.count
            let quote = comment.quote.map { "   > " + shown($0, limit: 300) } + (left > 0 && comment.quote.count == quoted ? ["   > …"] : [])
            let text = comment.text.split(separator: "\n", omittingEmptySubsequences: false).map { $0.isEmpty ? "" : "   " + shown(String($0), limit: 10_000) }
            var notes: [String] = []
            if comment.isQuestion { notes += ["", "   (This is only a question. Please answer it, and change nothing for it.)"] }
            if comment.isRepeated { notes += ["", "   (I asked about this before, and it isn’t right yet.)"] }
            if common == nil, let branch = comment.branch { notes += ["", "   (I wrote this on the branch \(shown(branch)).)"] }
            return (["\(comment.given?.number ?? index + 1). \(comment.heading)" + (comment.isAboutRemoved ? ", numbered as before the change" : "")] + quote + [""] + text + notes).joined(separator: "\n")
        } + end).joined(separator: "\n\n") + "\n"
    }

    /// Pasted into a terminal, so nothing in a file's name or text may act as a key. A tab would complete a word there.
    private static func shown(_ text: String, limit: Int = 4_000) -> String { SmallFile.displayable(text.replacing("\t", with: "    "), limit: limit) }
}

/// The comments on one folder. What was given to an agent stays until a person settles it.
public struct ReviewComments: Codable, Sendable, Equatable {
    public private(set) var all: [ReviewComment] = []
    /// The last round, in case its message is needed once more.
    private var last: UUID?

    public init() {}
    public var isEmpty: Bool { all.isEmpty }
    /// Not given to an agent yet.
    public var open: [ReviewComment] { all.filter { $0.given == nil } }
    /// Given to one, and not settled yet.
    public var asked: [ReviewComment] { all.filter { $0.given != nil } }

    public mutating func add(_ comment: ReviewComment) { all.append(comment) }

    /// Of those that were just written.
    public mutating func note(_ branch: String, forAllBut old: Set<UUID>) {
        for index in all.indices where all[index].branch == nil && !old.contains(all[index].id) { all[index].branch = branch }
    }

    /// Without words, it goes. One that an agent has already is asked again, unless nothing about it is new.
    /// - Parameter instead: the same about the lines as they are now.
    public mutating func change(_ id: UUID, to text: String, isQuestion: Bool = false, instead: ReviewComment? = nil) {
        guard let index = all.firstIndex(where: { $0.id == id }) else { return }
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines), old = all[index]
        if text.isEmpty { all.remove(at: index); return }
        if instead == nil, text == old.text, isQuestion == old.isQuestion { return }
        var new = instead ?? old
        (new.text, new.isQuestion, new.isRepeated, new.given, new.said) = (text, isQuestion, old.isRepeated || old.given != nil, nil, nil)
        all[index] = new
    }

    public mutating func askAgain(_ id: UUID) {
        guard let index = all.firstIndex(where: { $0.id == id && $0.given != nil }) else { return }
        (all[index].isRepeated, all[index].given, all[index].said) = (true, nil, nil)
    }

    /// An agent speaks about the comment with this number. The last words count. Without any, or without such a comment, nothing changes.
    public mutating func say(_ text: String, about number: Int) {
        guard let index = all.firstIndex(where: { $0.given?.number == number }) else { return }
        let lines = String(text.prefix(ReviewComment.answerLimit)).split(whereSeparator: \.isNewline)
        let said = lines.map { SmallFile.displayable(String($0), limit: ReviewComment.answerLimit).trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: "\n")
        if !said.isEmpty { all[index].said = said }
    }

    /// Whether there is something to read about each that an agent has.
    public var isAllSaid: Bool { !asked.isEmpty && asked.allSatisfy { $0.said != nil } }

    public mutating func settle(_ ids: Set<UUID>) { all.removeAll { ids.contains($0.id) && $0.given != nil } }

    /// What `handOver` would say, without doing it.
    public func message(in root: String) -> (text: String, isNew: Bool)? {
        var copy = self
        return copy.handOver().map { (ReviewComment.prompt($0.comments, in: root), $0.isNew) }
    }

    /// The open ones, which then count as given, or else the last ones again. Nil when there are neither.
    public mutating func handOver() -> (comments: [ReviewComment], isNew: Bool)? {
        let new = open.sorted(by: ReviewComment.isBefore)
        guard !new.isEmpty else {
            let again = all.filter { $0.given != nil && $0.given?.round == last }
            return again.isEmpty ? nil : (again, false)
        }
        // Going on from those that still wait, so that no two in Check the Answers have the same number.
        let round = UUID(), taken = asked.compactMap(\.given?.number).max() ?? 0
        for (index, comment) in new.enumerated() {
            if let place = all.firstIndex(where: { $0.id == comment.id }) { all[place].given = .init(round: round, number: taken + index + 1) }
        }
        last = round
        return (all.filter { $0.given?.round == round }, true)
    }
}
