/// Finds comments, strings, keywords and so on in one pass over the text.
public enum Highlighter {
    public enum Kind: Sendable { case comment, string, keyword, number, type, key, sign }

    public struct Span: Sendable, Equatable {
        /// In UTF-16 units, as text views count.
        public let range: Range<Int>
        public let kind: Kind
    }

    public static func spans(in source: String, language: Language) -> [Span] {
        if language == .plain { return [] }
        var scanner = Scanner(text: Array(source.utf16), language: language)
        if language == .markdown { scanner.markdown() } else if language.isMarkup { scanner.markup() } else { scanner.code() }
        return scanner.spans
    }

    /// Each line by itself: something left open in one must not colour the rest.
    public static func spans(in diff: Diff, language: Language) -> [Span] {
        var start = 0
        return diff.lines.flatMap { line -> [Span] in
            let from = start
            start += line.shown.utf16.count + 1
            if line.kind == .hunk || line.kind == .note { return [Span(range: from..<start - 1, kind: .comment)] }
            return spans(in: line.text, language: language).map { Span(range: $0.range.lowerBound + from..<$0.range.upperBound + from, kind: $0.kind) }
        }
    }

    private struct Scanner {
        let text: [UInt16]
        let language: Language
        var spans: [Span] = []
        private var at = 0

        init(text: [UInt16], language: Language) {
            self.text = text
            self.language = language
        }

        private func has(_ units: [UInt16], at index: Int) -> Bool {
            guard index + units.count <= text.count else { return false }
            for offset in units.indices where text[index + offset] != units[offset] { return false }
            return true
        }

        private static func isWord(_ unit: UInt16) -> Bool {
            unit == 95 || unit >= 128 || (unit | 32) &- 97 < 26 || unit &- 48 < 10
        }

        private mutating func add(_ from: Int, _ kind: Kind) { if at > from { spans.append(Span(range: from..<at, kind: kind)) } }

        private mutating func skipLine() { while at < text.count, text[at] != 10 { at += 1 } }

        /// To just behind `close`, or the end of the text.
        private mutating func skip(to close: [UInt16], spansLines: Bool = true, escapes: Bool = false) {
            while at < text.count {
                if escapes, text[at] == 92 { at += 2; continue }
                if !spansLines, text[at] == 10 { return }
                if has(close, at: at) { at += close.count; return }
                at += 1
            }
            at = min(at, text.count)
        }

        /// Whether a name just read is followed by `:` or `=`, as keys are.
        private func isKey() -> Bool {
            guard !language.keyEnds.isEmpty else { return false }
            var next = at
            while next < text.count, text[next] == 32 || text[next] == 9 { next += 1 }
            return next < text.count && language.keyEnds.contains { $0.utf16.first == text[next] }
        }

        mutating func code() {
            let comments = language.line.map { Array($0.utf16) }
            let block = language.block.map { (Array($0.open.utf16), Array($0.close.utf16)) }
            let quotes = language.quotes.map { (open: Array($0.open.utf16), close: Array($0.close.utf16), rule: $0) }
            let signs = Set(language.signs.compactMap(\.utf16.first))

            while at < text.count {
                let from = at, unit = text[at]
                let isWordStart = from == 0 || !Self.isWord(text[from - 1])
                if let block, has(block.0, at: at) {
                    at += block.0.count
                    skip(to: block.1)
                    add(from, .comment)
                } else if comments.contains(where: { has($0, at: from) }), !language.commentNeedsSpace || from == 0 || text[from - 1] <= 32 {
                    skipLine()
                    add(from, .comment)
                } else if let quote = quotes.first(where: { has($0.open, at: from) }) {
                    at += quote.open.count
                    skip(to: quote.close, spansLines: quote.rule.spansLines, escapes: quote.rule.escapes)
                    add(from, isKey() ? .key : .string)
                } else if language.hasVariables, unit == 36 {
                    at += 1
                    if at < text.count, text[at] == 123 || text[at] == 40 {
                        // Only `${name}`; what is inside `$(…)` is code.
                        if text[at] == 123 { skip(to: [125], spansLines: false) } else { at += 1; continue }
                    } else {
                        while at < text.count, Self.isWord(text[at]) { at += 1 }
                    }
                    add(from, .sign)
                } else if signs.contains(unit), at + 1 < text.count, Self.isWord(text[at + 1]), text[at + 1] &- 48 >= 10, isWordStart {
                    at += 1
                    while at < text.count, Self.isWord(text[at]) || text[at] == 45 { at += 1 }
                    add(from, .sign)
                } else if unit &- 48 < 10, isWordStart {
                    while at < text.count, Self.isWord(text[at]) || (text[at] == 46 && at + 1 < text.count && text[at + 1] &- 48 < 10) { at += 1 }
                    add(from, .number)
                } else if Self.isWord(unit) {
                    let canHaveDash = !language.keyEnds.isEmpty
                    while at < text.count, Self.isWord(text[at]) || (canHaveDash && (text[at] == 45 || text[at] == 46)) { at += 1 }
                    guard at - from <= 64 else { continue }
                    let word = String(decoding: text[from..<at], as: UTF16.self)
                    if isKey() { add(from, .key) }
                    else if language.words.contains(language.ignoresCase ? word.lowercased() : word) { add(from, .keyword) }
                    else if unit &- 65 < 26, language.keyEnds.isEmpty, !language.words.isEmpty, !language.ignoresCase { add(from, .type) }
                } else {
                    at += 1
                }
            }
        }

        mutating func markup() {
            let open = Array("<!--".utf16), close = Array("-->".utf16)
            while at < text.count {
                let from = at
                guard text[at] == 60 else { at += 1; continue } // <
                if has(open, at: at) {
                    skip(to: close)
                    add(from, .comment)
                    continue
                }
                at += 1
                guard at < text.count, Self.isWord(text[at]) || text[at] == 47 || text[at] == 33 || text[at] == 63 else { continue }
                at += 1
                while at < text.count, Self.isWord(text[at]) || text[at] == 45 || text[at] == 58 { at += 1 }
                add(from, .keyword)
                while at < text.count, text[at] != 62 {
                    let inner = at
                    if text[at] == 34 || text[at] == 39 {
                        let quote = text[at]
                        at += 1
                        skip(to: [quote])
                        add(inner, .string)
                    } else if Self.isWord(text[at]) {
                        while at < text.count, Self.isWord(text[at]) || text[at] == 45 || text[at] == 58 { at += 1 }
                        add(inner, .key)
                    } else {
                        at += 1
                    }
                }
            }
        }

        mutating func markdown() {
            var isFenced = false
            while at < text.count {
                let from = at
                skipLine()
                let line = text[from..<at]
                let isFence = line.starts(with: [96, 96, 96])
                if isFence || isFenced { add(from, .string) } else if line.first == 35 { add(from, .keyword) } else if line.first == 62 { add(from, .comment) }
                if isFence { isFenced.toggle() }
                at += 1
            }
        }
    }
}
