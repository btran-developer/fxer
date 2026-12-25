import Foundation

/// The user manual: Markdown files that also read well on GitHub. A file is a chapter, and each `##` in it a topic.
///
/// A line `<!-- find: words, more words -->` below a heading holds what people may call it. It is searched and never shown.
public struct Manual: Sendable {
    public struct Topic: Sendable, Equatable {
        /// `undo-and-redo`, as GitHub makes it from the title. Empty for a chapter's introduction.
        public let anchor: String
        public let title: String
        /// Without the heading and the search words.
        public let text: String
        public let keywords: String
        /// The chapter's place in `chapters`.
        public let chapter: Int
    }

    public struct Chapter: Sendable, Equatable {
        /// `04-working-with-files.md`, which links between chapters use.
        public let file: String
        public let title: String
        public let introduction: String
        public let topics: [Topic]
    }

    public let chapters: [Chapter]
    public let topics: [Topic]
    private let words: [(title: [String], keywords: [String], text: [String])]

    /// - Parameter files: in reading order.
    public init(files: [(name: String, text: String)]) {
        chapters = files.enumerated().map { Self.chapter($1.name, $1.text, number: $0) }
        topics = chapters.flatMap(\.topics)
        words = topics.map { (Self.words($0.title), Self.words($0.keywords), Self.words($0.text)) }
    }

    /// Blocking. The numbered files in order, and then the others.
    public static func load(from folder: String) -> Manual {
        let names = ((try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []).filter { $0.hasSuffix(".md") }.sorted()
        return Manual(files: names.compactMap { name in
            (try? String(contentsOfFile: folder + "/" + name, encoding: .utf8)).map { (name, $0) }
        })
    }

    // MARK: Reading

    private static func chapter(_ file: String, _ source: String, number: Int) -> Chapter {
        var title = "", topics: [Topic] = [], introduction = ""
        var heading: String?, body: [Substring] = [], keywords = "", inCode = false
        func finish() {
            let text = body.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if let heading {
                topics.append(Topic(anchor: anchor(of: heading), title: heading, text: text, keywords: keywords, chapter: number))
            } else {
                introduction = text
            }
            body = []
            keywords = ""
        }
        for line in source.split(separator: "\n", omittingEmptySubsequences: false) {
            if line.hasPrefix("```") { inCode.toggle() }
            if !inCode, line.hasPrefix("# "), title.isEmpty {
                title = String(line.dropFirst(2))
            } else if !inCode, line.hasPrefix("## ") {
                finish()
                heading = String(line.dropFirst(3))
            } else if !inCode, line.hasPrefix("<!-- find:"), line.hasSuffix("-->") {
                keywords = line.dropFirst(10).dropLast(3).trimmingCharacters(in: .whitespaces)
            } else {
                body.append(line)
            }
        }
        finish()
        return Chapter(file: file, title: title, introduction: introduction, topics: topics)
    }

    /// As GitHub does it: small letters, a dash for each space, and no other signs.
    static func anchor(of title: String) -> String {
        String(title.lowercased().compactMap { $0 == " " ? "-" : $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" ? $0 : nil })
    }

    /// Where a link in `chapter` leads: `#rename`, `02-getting-around.md` or `../features.md#known-limits`.
    /// In the app all files are in one folder, so the way there does not matter.
    public func target(of link: String, in chapter: Int) -> (chapter: Int, topic: Topic?)? {
        let parts = link.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
        let file = parts[0].split(separator: "/").last.map(String.init) ?? ""
        guard let place = file.isEmpty ? chapter : chapters.firstIndex(where: { $0.file == file }), chapters.indices.contains(place) else { return nil }
        guard parts.count == 2 else { return (place, nil) }
        return chapters[place].topics.first { $0.anchor == parts[1] }.map { (place, $0) }
    }

    // MARK: Searching

    /// Words that say nothing about what is wanted.
    private static let fillers: Set<String> = [
        "a", "an", "the", "how", "do", "does", "i", "to", "can", "could", "what", "where", "why", "is", "are", "my", "in", "on", "of", "for",
        "with", "and", "or", "it", "me", "you", "fxer", "this", "that", "from", "should", "way",
    ]
    private static let questions: Set<String> = ["how", "what", "where", "why", "can", "does", "is"]

    /// `how do I undo`, which wants an explanation first.
    public static func isQuestion(_ text: String) -> Bool {
        let all = split(text)
        return all.count > 1 && questions.contains(all[0])
    }

    private static func split(_ text: String) -> [String] {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).replacing("’", with: "'")
            .split { !($0.isLetter || $0.isNumber || $0 == "'") }.map(String.init)
    }

    private static func words(_ text: String) -> [String] { split(text) }

    /// Places in `topics`, best first. Every word asked for must begin a word of the topic.
    /// - Parameter inText: also looks past titles and search words, into the text.
    public func search(_ query: String, inText: Bool, limit: Int = .max) -> [Int] {
        let all = Self.split(query), telling = all.filter { !Self.fillers.contains($0) }
        guard !telling.isEmpty else { return [] }
        var found: [(place: Int, score: Int)] = []
        for (place, topic) in words.enumerated() {
            var score = 0
            for word in telling {
                func best(_ words: [String], _ whole: Int, _ start: Int) -> Int {
                    var best = 0
                    for other in words {
                        if other == word { return whole }
                        // `files` for `file`, and `renaming` for `rename`: the same but for the ending.
                        if other.hasPrefix(word) || word == other + "s" || (other.count > 4 && word.count - other.count < 4 && word.hasPrefix(other.dropLast())) { best = start }
                    }
                    return best
                }
                let points = max(best(topic.title, 12, 8), best(topic.keywords, 7, 5), inText ? best(topic.text, 2, 1) : 0)
                if points == 0 { score = 0; break }
                score += points
            }
            if score > 0 { found.append((place, score)) }
        }
        // The one that comes first in the manual, among equals.
        return found.sorted { ($1.score, $0.place) < ($0.score, $1.place) }.prefix(limit).map(\.place)
    }

    // MARK: Checking

    /// Every shortcut the text names, such as `⇧⌘C`, written as in the menus.
    public static func shortcuts(in text: String) -> Set<String> {
        Set(text.matches(of: shortcut).map { String($0.output).replacing("Return", with: "↩") })
    }

    /// `⌃⌘S` as `Control-Command-S`, because the signs for Control and Shift are easily mixed up.
    public static func spelled(_ keys: String) -> String {
        let names: [Character: String] = ["⌃": "Control", "⌥": "Option", "⇧": "Shift", "⌘": "Command", "⌫": "Delete", "⇥": "Tab", "↩": "Return",
                                          "↑": "Up Arrow", "↓": "Down Arrow", "←": "Left Arrow", "→": "Right Arrow", ".": "Period", ",": "Comma", "/": "Slash"]
        let signs = keys.prefix { "⌃⌥⇧⌘".contains($0) }, key = keys.dropFirst(signs.count)
        return (signs.map { names[$0]! } + [key.count == 1 ? names[key.first!] ?? String(key) : String(key)]).joined(separator: "-")
    }

    /// Modifier signs with their key.
    public static var shortcut: Regex<Substring> { /[⌃⌥⇧⌘]+(?:Return|[A-Z0-9.,\/?\[\]↑↓←→⌫↩⇥])/ }

    /// Keys that are called by name. An arrow in brackets is a picture and not a key, and one after ⌘ belongs to its shortcut.
    /// Words that explain a sign, as in `⌃⇥ (Control and Tab)` or in a table beside it, stay words.
    public static func namedKeys(in text: String) -> [Range<String.Index>] {
        text.matches(of: /\b(?:Space|Return|Escape|Tab|F2|fn F|(?:Option|Command)(?= to ))\b|[→←↓](?!\))/).map(\.range).filter {
            let before = text[..<$0.lowerBound]
            if "→←↓".contains(text[$0.lowerBound]) { return before.last.map { !"(⌃⌥⇧⌘".contains($0) } ?? true }
            if let sign = before.last(where: { !$0.isWhitespace }), "⌘⇧⌃⌥⌫⇥".contains(sign) { return false }
            return text[$0.upperBound...].first != ")"
        }
    }
}
