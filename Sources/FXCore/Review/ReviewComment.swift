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
    public private(set) var isAboutRemoved: Bool
    public private(set) var first: Int
    public private(set) var last: Int
    /// The lines themselves, because numbers move as soon as the agent goes on working.
    public private(set) var quote: [String]
    public var text: String
    /// To be answered, without changing anything.
    public var isQuestion: Bool
    /// Asked once more, because the last answer wasn't right. Only in comments from before there were replies.
    public private(set) var isRepeated = false
    /// What was checked out when it was written. Another branch can take its place in the same folder before an agent gets it.
    public internal(set) var branch: String?
    /// In which round it was given to an agent, and its number in that message, which stays the same. Nil while it waits to be copied.
    /// What became of it is never stored: that is found by comparing files, so nobody can claim it.
    public internal(set) var given: Given?
    public struct Given: Codable, Sendable, Hashable {
        public let round: UUID
        public let number: Int
    }
    /// What was said after the first words, in order. Nil in what 0.13.0 kept.
    public private(set) var talk: [Message]?
    /// Something that the person or the agent said.
    public struct Message: Codable, Sendable, Hashable {
        public let isMine: Bool
        public let text: String
    }
    /// While a reply waits for an agent: how the comment was before, in case somebody takes the reply back.
    public private(set) var before: Before?
    public struct Before: Codable, Sendable, Hashable {
        let given: Given
        let isAboutRemoved: Bool, first: Int, last: Int, quote: [String], branch: String?, touched: Date?
    }
    /// When something was last said about it: handed over, answered or replied to. Nil in what 0.13.0 kept, and before an agent has it.
    public private(set) var touched: Date?

    /// The version of the file in git that the numbers are from, when they aren't from the file in the folder.
    public private(set) var blob: String?
    /// When it was last copied as one of those that no agent is waited for. Nil while that is still to do.
    public internal(set) var copied: Date?

    /// As `scripts/fxer` tells it, too.
    static let answerLimit = 2_000
    static let quoted = 12

    /// Nil when none of the lines has a number, as between two parts of a difference, or when there is nothing to say.
    public init?(path: String, lines: [Line], text: String, isQuestion: Bool = false, blob: String? = nil) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines), new = lines.filter { $0.new != nil }
        let chosen = new.isEmpty ? lines.filter { $0.old != nil } : new
        let numbers = chosen.compactMap { new.isEmpty ? $0.old : $0.new }
        guard !text.isEmpty, let first = numbers.first, let last = numbers.last else { return nil }
        id = UUID()
        self.path = path
        self.isQuestion = isQuestion
        self.blob = blob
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
        let found = lines.indices.filter { Self.isSame(lines[$0].text, start) && number(lines[$0]) != nil }
        // Its number is of another version of the file, so the nearest may be a wrong one.
        if blob != nil { return found.count == 1 ? found[0] : nil }
        return found.min { abs(number(lines[$0])! - first) < abs(number(lines[$1])! - first) }
    }

    /// The preview cuts very long lines, and then only the beginning is known.
    static func isSame(_ a: String, _ b: String) -> Bool {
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
        let sorted = comments.sorted { ($0.number ?? 0, $0.path, $0.first) < ($1.number ?? 0, $1.path, $1.first) }
        let branches = Set(sorted.map(\.branch)), common = branches.count == 1 ? branches.first ?? nil : nil
        let intro = "I reviewed the files in \(shown(root))\(common.map { ", on the branch \(shown($0))" } ?? ""). Please address \(sorted.count == 1 ? "this comment" : "these \(sorted.count) comments"):"
        // Without this, an agent sums up what it did, and nobody can tell which part answers which comment.
        let end = sorted.count < 2 ? [] : ["When you are done, answer each comment in a line of its own that begins with its number, its place and a few words of mine, such as:\n\(sorted[0].number ?? 1). \(sorted[0].heading) (“…”): what you did."]
        return ([intro] + sorted.enumerated().map { index, comment in
            var notes: [String] = []
            if comment.isOnlyAsking { notes += ["", "   (This is only a question. Please answer it, and change nothing for it.)"] }
            if comment.isRepeated, comment.reply == nil { notes += ["", "   (I asked about this before, and it isn’t right yet.)"] }
            if common == nil, let branch = comment.branch { notes += ["", "   (I wrote this on the branch \(shown(branch)).)"] }
            if comment.blob != nil, !comment.isAboutRemoved { notes += ["", "   (The line number is from a commit. The file in the folder was changed there since.)"] }
            return comment.entry(comment.number ?? index + 1, notes: notes)
        } + end).joined(separator: "\n\n") + "\n"
    }

    /// Its part of a message.
    func entry(_ number: Int, notes: [String]) -> String {
        let left = last - first + 1 - quote.count
        let lines = quote.map { "   > " + Self.shown($0, limit: 300) } + (left > 0 && quote.count == Self.quoted ? ["   > …"] : [])
        return (["\(number). \(heading)" + (isAboutRemoved ? ", numbered as before the change" : "")] + lines + [""] + Self.indented(text) + conversation + notes).joined(separator: "\n")
    }

    /// What was said since the first words, and the newest reply by itself, because that is what an agent should answer now.
    private var conversation: [String] {
        guard let talk, let newest = talk.lastIndex(where: \.isMine) else { return [] }
        // Each line stands further in than the names, so that nobody's words can look like another message.
        let earlier = talk[..<newest].flatMap { ["", "   " + ($0.isMine ? "Me:" : "You:")] + Self.indented($0.text, by: 6) }
        return (earlier.isEmpty ? [] : ["", "   We talked about this before. What stands under “You” is what you answered, maybe in an earlier session:"] + earlier)
            + ["", "   My newest reply, which is what this is about now:", ""] + Self.indented(talk[newest].text, by: 6)
            + ["", "   (The lines above are as they were when I replied. If I only ask something, please answer it and change nothing.)"]
    }

    private static func indented(_ text: String, by count: Int = 3) -> [String] {
        text.split(separator: "\n", omittingEmptySubsequences: false).map { $0.isEmpty ? "" : String(repeating: " ", count: count) + shown(String($0), limit: 10_000) }
    }

    /// Pasted into a terminal, so nothing in a file's name or text may act as a key. A tab would complete a word there.
    static func shown(_ text: String, limit: Int = 4_000) -> String { SmallFile.displayable(text.replacing("\t", with: "    "), limit: limit) }
}

/// The conversation about it.
extension ReviewComment {
    /// As the agent knows it, and stays for good. Nil while no agent has got it.
    public var number: Int? { (given ?? before?.given)?.number }
    /// What the agent says about it, in its own words, as long as that is the last word. It changes nothing else: neither what FXer found by comparing, nor whether this is settled.
    public var said: String? { talk?.last.flatMap { $0.isMine ? nil : $0.text } }
    /// The person's last one.
    public var reply: String? { talk?.last(where: \.isMine)?.text }
    /// Whether that one still waits for an agent.
    public var isWaiting: Bool { before != nil }
    /// "Just asking" is about the first words, and a reply can ask for anything.
    public var isOnlyAsking: Bool { isQuestion && reply == nil }
    /// All that was said before the newest reply and its answer.
    public var earlier: [Message] { talk.map { talk in Array(talk[..<(talk.lastIndex(where: \.isMine) ?? 0)]) } ?? [] }

    /// Its last words count, so whoever answers again replaces them.
    mutating func hear(_ text: String, at now: Date) {
        touched = now
        if said != nil { talk?.removeLast() }
        talk = (talk ?? []) + [Message(isMine: false, text: text)]
    }

    /// Only one that an agent has. It then waits for the next round, and the same words can still be changed.
    mutating func reply(_ text: String, on branch: String?, at now: Date) {
        let new = Message(isMine: true, text: text)
        defer { if isWaiting { touched = now } }
        if isWaiting { talk?.removeLast(); talk?.append(new); return }
        guard let given else { return }
        before = Before(given: given, isAboutRemoved: isAboutRemoved, first: first, last: last, quote: quote, branch: self.branch, touched: touched)
        (self.given, talk, self.branch) = (nil, (talk ?? []) + [new], branch ?? self.branch)
    }

    /// The comment is again as before the reply.
    mutating func takeReplyBack() {
        guard let old = before else { return }
        talk?.removeLast()
        if talk?.isEmpty == true { talk = nil }
        (given, isAboutRemoved, first, last, quote, branch, touched, before) = (old.given, old.isAboutRemoved, old.first, old.last, old.quote, old.branch, old.touched, nil)
    }

    /// The same about the lines as they are now, or as before when there are none.
    mutating func move(to lines: [Line]) {
        guard !isAboutFile, let there = ReviewComment(path: path, lines: lines, text: text) else { return }
        (isAboutRemoved, first, last, quote, blob) = (there.isAboutRemoved, there.first, there.last, there.quote, nil)
    }

    mutating func give(_ round: UUID, _ number: Int, at now: Date) { (given, before, touched) = (Given(round: round, number: number), nil, now) }

    // MARK: When it goes

    /// How long one stays that an agent got and about which nobody says anything any more.
    public static let patience: TimeInterval = 30 * 24 * 3_600
    static let notice: TimeInterval = 7 * 24 * 3_600

    /// When it goes by itself. Nil for one that no agent has got and nobody copied, which never does.
    public var goes: Date? { (number == nil ? copied : touched)?.addingTimeInterval(Self.patience) }
    /// The same, once that is close enough to say so.
    public func goesSoon(_ now: Date = .now) -> Date? { goes.flatMap { $0.timeIntervalSince(now) <= Self.notice ? $0 : nil } }
    mutating func touch(_ now: Date) { if number != nil { touched = now } }
}

/// The comments on one folder. What was given to an agent stays until a person settles it.
public struct ReviewComments: Codable, Sendable, Equatable {
    public private(set) var all: [ReviewComment] = []
    /// The last round, in case its message is needed once more.
    private var last: UUID?

    public init() {}
    public var isEmpty: Bool { all.isEmpty }
    /// Not given to an agent yet, and replies that wait for one.
    public var open: [ReviewComment] { all.filter { $0.given == nil } }
    /// An agent has them, and may answer.
    public var asked: [ReviewComment] { all.filter { $0.given != nil } }
    /// Those that Check the Answers lists: an agent got them once, and nobody settled them yet.
    public var listed: [ReviewComment] { all.filter { $0.number != nil } }

    public mutating func add(_ comment: ReviewComment) { all.append(comment) }

    /// Of those that were just written.
    public mutating func note(_ branch: String, forAllBut old: Set<UUID>) {
        for index in all.indices where all[index].branch == nil && !old.contains(all[index].id) { all[index].branch = branch }
    }

    private mutating func change(_ id: UUID, _ work: (inout ReviewComment) -> Void) {
        if let index = all.firstIndex(where: { $0.id == id }) { work(&all[index]) }
    }

    /// Without words, it goes. What an agent has got stays as it is, and takes replies.
    public mutating func change(_ id: UUID, to text: String, isQuestion: Bool = false) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard all.contains(where: { $0.id == id && $0.number == nil }) else { return }
        if text.isEmpty { all.removeAll { $0.id == id } } else { change(id) { ($0.text, $0.isQuestion, $0.copied) = (text, isQuestion, nil) } }
    }

    /// To a comment that an agent has. A second time, it changes the reply that still waits, and without words takes it back.
    public mutating func reply(to id: UUID, _ text: String, on branch: String? = nil, at now: Date = .now) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        change(id) { if text.isEmpty { $0.takeReplyBack() } else { $0.reply(text, on: branch, at: now) } }
    }

    /// The lines that a waiting reply is about, as they are now.
    public mutating func move(_ id: UUID, to lines: [ReviewComment.Line]) { change(id) { if $0.isWaiting { $0.move(to: lines) } } }

    /// An agent speaks about the comment with this number. The last words count. Without any, or while no agent has such a comment, nothing changes.
    public mutating func say(_ text: String, about number: Int, at now: Date = .now) {
        guard let id = all.first(where: { $0.given?.number == number })?.id else { return }
        // Code needs its empty lines, and the room at the beginning of each.
        let lines = String(text.prefix(ReviewComment.answerLimit)).split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map { line in
            let line = SmallFile.displayable(String(line).replacing("\t", with: "    "), limit: 4 * ReviewComment.answerLimit)
            return String(line[..<(line.lastIndex { $0 != " " }.map(line.index(after:)) ?? line.startIndex)])
        }
        guard let first = lines.firstIndex(where: { !$0.isEmpty }), let last = lines.lastIndex(where: { !$0.isEmpty }) else { return }
        change(id) { $0.hear(lines[first...last].joined(separator: "\n"), at: now) }
    }

    /// What was given last, as far as it isn't settled.
    public var lastRound: [ReviewComment] { all.filter { $0.given != nil && $0.given?.round == last } }
    /// Whether there is something to read about each of them.
    public var isAllSaid: Bool { !lastRound.isEmpty && lastRound.allSatisfy { $0.said != nil } }

    public mutating func settle(_ ids: Set<UUID>) { all.removeAll { ids.contains($0.id) && $0.number != nil } }

    // MARK: On what isn't in the folder

    /// All of them, in the order of the message. They stay, and can be copied again.
    public mutating func copyAll(at now: Date = .now) -> [ReviewComment] {
        for index in all.indices { all[index].copied = now }
        return all.sorted(by: ReviewComment.isBefore)
    }

    public mutating func remove(_ ids: Set<UUID>) { all.removeAll { ids.contains($0.id) } }

    /// What `handOver` would say, without doing it.
    public func message(in root: String) -> (text: String, isNew: Bool)? {
        var copy = self
        return copy.handOver().map { (ReviewComment.prompt($0.comments, in: root), $0.isNew) }
    }

    /// The open ones, which then count as given, or else the last ones again. Nil when there are neither.
    public mutating func handOver(at now: Date = .now) -> (comments: [ReviewComment], isNew: Bool)? {
        let new = open.sorted(by: ReviewComment.isBefore)
        guard !new.isEmpty else { return lastRound.isEmpty ? nil : (lastRound, false) }
        // Going on from those on the list, so that no two there have the same number. A conversation keeps its own.
        let round = UUID()
        var next = (listed.compactMap(\.number).max() ?? 0) + 1
        for comment in new {
            change(comment.id) { $0.give(round, $0.number ?? next, at: now) }
            if comment.number == nil { next += 1 }
        }
        last = round
        return (lastRound, true)
    }

    /// Somebody still needs it, so its time begins anew.
    public mutating func keep(_ id: UUID, at now: Date = .now) { change(id) { $0.touch(now) } }

    /// Those from 0.13.0, whose time begins when they are brought over.
    mutating func beginTime(at now: Date) { for index in all.indices where all[index].touched == nil { all[index].touch(now) } }

    /// Those about which nothing was said for too long. With a clock that was set back, or a date to come, that is none.
    public func expired(_ now: Date = .now) -> Set<UUID> { Set(all.filter { $0.goes.map { $0 <= now } == true }.map(\.id)) }

    /// Two notes about the same folder.
    mutating func take(in other: ReviewComments) {
        let known = Set(all.map(\.id))
        all += other.all.filter { !known.contains($0.id) }
        last = last ?? other.last
    }
}
