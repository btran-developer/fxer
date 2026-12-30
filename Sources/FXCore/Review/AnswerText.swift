/// An agent's answer, taken apart for showing: bold words, code, lists and blocks of code. Everything else stays letter by letter as it was written,
/// so headings, tables, links, pictures and HTML are only text. Nothing in it can be clicked, loaded or run.
///
/// The previews' Markdown goes through macOS's own parser. That one takes the marks of headings and links away and joins lines, so it can't leave text as it was written.
public enum AnswerText {
    public struct Piece: Equatable, Sendable {
        public enum Style: Sendable { case plain, bold, code }
        public let text: String
        public let style: Style
    }

    public enum Block: Equatable, Sendable {
        case line([Piece])
        /// How deep it is in lists within lists, and what stands before it, such as `•` or `2.`
        case item(depth: Int, marker: String, [Piece])
        case code(String, Language)
        /// An empty line between two others.
        case gap
    }

    static let deepest = 3

    /// In one go from the beginning to the end, whatever is in it.
    public static func blocks(_ text: String) -> [Block] {
        var blocks: [Block] = [], code: (fence: Substring, indent: Int, language: Language, lines: [Substring])?
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let bare = line.drop { $0 == " " }, indent = line.count - bare.count
            if let open = code {
                if bare.count >= open.fence.count, bare.allSatisfy({ $0 == open.fence.first || $0 == " " }), bare.hasPrefix(open.fence) {
                    blocks.append(.code(open.lines.joined(separator: "\n"), open.language))
                    code = nil
                } else {
                    // A block within a list stands further in, and so does each of its lines.
                    code?.lines.append(line.dropFirst(min(indent, open.indent)))
                }
            } else if let fence = fence(bare) {
                code = (fence, indent, .named(String(bare.dropFirst(fence.count).drop { $0 == " " }.prefix { $0 != " " })), [])
            } else if bare.isEmpty {
                blocks.append(.gap)
            } else if let (marker, rest) = item(bare) {
                blocks.append(.item(depth: min(indent / 2, deepest), marker: marker, pieces(rest)))
            } else {
                blocks.append(.line(pieces(line)))
            }
        }
        // Whoever forgot the end meant all of the rest.
        if let code { blocks.append(.code(code.lines.joined(separator: "\n"), code.language)) }
        return blocks
    }

    private static func fence(_ line: Substring) -> Substring? {
        guard let mark = line.first, mark == "`" || mark == "~" else { return nil }
        let fence = line.prefix { $0 == mark }
        // ```this``` is a word of code.
        return fence.count >= 3 && !line.dropFirst(fence.count).contains("`") ? fence : nil
    }

    private static func item(_ line: Substring) -> (marker: String, rest: Substring)? {
        let marker = line.prefix { $0 != " " }, rest = line.dropFirst(marker.count).drop { $0 == " " }
        guard !rest.isEmpty else { return nil }
        if ["-", "*", "+", "•"].contains(marker) { return ("•", rest) }
        guard let end = marker.last, end == "." || end == ")", (2...4).contains(marker.count), marker.dropLast().allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
        return (String(marker), rest)
    }

    /// Words between backticks are code, and those between two stars are bold. Marks that nobody closes are only text.
    static func pieces(_ line: Substring) -> [Piece] {
        var pieces: [Piece] = [], plain = "", isBold = false
        let all = Array(line)
        // Where a run of so many backticks begins next, looked up from the end once, so that thousands of them take no longer than one.
        var closing: [Int: [Int]] = [:], stars: [Int] = [], at = 0
        while at < all.count {
            let run = all[at...].prefix { $0 == all[at] }.count
            if all[at] == "`" { closing[run, default: []].append(at) }
            if all[at] == "*", run == 2 { stars.append(at) }
            at += max(run, 1)
        }
        for key in closing.keys { closing[key]?.reverse() }
        stars.reverse()
        func close() {
            if !plain.isEmpty { pieces.append(Piece(text: plain, style: isBold ? .bold : .plain)) }
            plain = ""
        }
        at = 0
        while at < all.count {
            let run = all[at...].prefix { $0 == all[at] }.count
            if all[at] == "`" {
                while let next = closing[run]?.last, next <= at { closing[run]?.removeLast() }
                if let end = closing[run]?.last {
                    close()
                    var code = String(all[(at + run)..<end])
                    // As in Markdown, for code that begins with a backtick itself.
                    if code.count > 2, code.first == " ", code.last == " " { code = String(code.dropFirst().dropLast()) }
                    pieces.append(Piece(text: code, style: .code))
                    at = end + run
                    continue
                }
            } else if all[at] == "*", run == 2 {
                while let next = stars.last, next <= at { stars.removeLast() }
                let before = at > 0 ? all[at - 1] : " ", after = at + 2 < all.count ? all[at + 2] : " "
                if isBold ? before != " " : after != " " && stars.contains(where: { all[$0 - 1] != " " }) {
                    close()
                    isBold.toggle()
                    at += 2
                    continue
                }
            }
            plain += String(all[at..<(at + run)])
            at += run
        }
        close()
        return pieces
    }
}
