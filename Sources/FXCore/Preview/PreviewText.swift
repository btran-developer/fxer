import Foundation

/// A file's text, made ready to show: decoded, shortened where it must be, and with colours.
public struct PreviewText: Sendable, Equatable {
    public enum Problem: Error, Equatable, Sendable { case binary, onlyInCloud, missing, unreadable }

    public let text: String
    public let language: Language
    public let spans: [Highlighter.Span]
    /// What was changed for reading.
    public let notes: [String]
    public let lineCount: Int
    /// Whether line 5 here is line 5 of the file. Not when it was laid out afresh, or has the line ends of an old Mac.
    public private(set) var hasOwnLines: Bool
    /// Only the beginning is there: how much, and of how much. Nil when it is whole.
    public private(set) var part: (shown: Int64, of: Int64)?

    public static func == (a: Self, b: Self) -> Bool {
        a.text == b.text && a.language == b.language && a.spans == b.spans && a.notes == b.notes && a.part?.of == b.part?.of
    }

    public static let limit = 1_000_000
    /// Beyond this a line is data and not code, and text views crawl.
    static let lineLimit = 2_000
    static let colourLimit = 400_000

    /// Blocking. `laysOut` lays out JSON afresh when it is valid. Then line 5 is another one than in the file.
    public static func load(_ path: String, limit: Int = limit, laysOut: Bool = true) -> Result<PreviewText, Problem> {
        switch SmallFile.read(path, limit: limit) {
        case .failure(.missing): .failure(.missing)
        case .failure(.onlyInCloud): .failure(.onlyInCloud)
        case .failure(.notAFile): .failure(.binary)
        case .failure(.unreadable): .failure(.unreadable)
        case .success(let (data, size)): make(data, name: PathTools.name(of: path), size: size, laysOut: laysOut)
        }
    }

    static func make(_ data: Data, name: String, size: Int64, laysOut: Bool = true) -> Result<PreviewText, Problem> {
        guard var text = decode(data, isCut: size > Int64(data.count)) else { return .failure(.binary) }
        var notes: [String] = [], hasOwnLines = true
        let isCut = size > Int64(data.count)
        let language = Language.of(fileName: name)
        if laysOut, language.name == "JSON", !isCut, let formatted = JSONLayout.format(text) {
            if formatted != text.trimmingCharacters(in: .whitespacesAndNewlines) { notes.append("Formatted for reading") }
            // The same, except for empty lines after it.
            hasOwnLines = text.replacing("\r\n", with: "\n").utf8.starts(with: formatted.utf8)
            text = formatted
        }
        var made = PreviewText(text, language: language, notes: notes)
        if !hasOwnLines { made.hasOwnLines = false }
        if isCut { made.part = (Int64(data.count), size) }
        return .success(made)
    }

    public init(_ source: String, language: Language, notes: [String] = []) {
        var notes = notes, lines: [Substring] = [], hasLong = false
        var source = source
        if source.utf8.contains(13) { source = source.replacing("\r\n", with: "\n") }
        hasOwnLines = !source.utf8.contains(13)
        if !hasOwnLines { source = source.replacing("\r", with: "\n") }
        for line in source.split(separator: "\n", omittingEmptySubsequences: false) {
            if line.utf8.count > Self.lineLimit, line.count > Self.lineLimit { hasLong = true; lines.append(line.prefix(Self.lineLimit) + "…") } else { lines.append(line) }
        }
        // The newline at the end of a file does not begin another line.
        if lines.count > 1, lines.last == "" { lines.removeLast() }
        if hasLong { notes.append("Very long lines are cut") }
        text = lines.joined(separator: "\n")
        lineCount = lines.count
        self.language = language
        self.notes = notes
        spans = text.utf8.count <= Self.colourLimit ? Highlighter.spans(in: text, language: language) : []
    }

    /// UTF-8 as good as always; UTF-16 when marked so. A zero byte means it is not text.
    private static func decode(_ data: Data, isCut: Bool) -> String? {
        if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]) { return String(data: data.prefix(data.count & ~1), encoding: .utf16) }
        if data.contains(0) { return nil }
        let body = data.starts(with: [0xEF, 0xBB, 0xBF]) ? data.dropFirst(3) : data
        // Cut in the middle of a character, up to three bytes are left over.
        for extra in 0...(isCut ? min(3, body.count) : 0) { if let text = String(data: body.dropLast(extra), encoding: .utf8) { return text } }
        // An old encoding is still readable, unless it is mostly control characters.
        let odd = body.prefix(4000).count { $0 < 32 && $0 != 9 && $0 != 10 && $0 != 13 }
        return odd > 0 ? nil : String(data: body, encoding: .isoLatin1)
    }
}

/// Lays out JSON without going through values, so keys keep their order and numbers their digits.
public enum JSONLayout {
    /// Nil when it is not valid JSON.
    public static func format(_ text: String) -> String? {
        let data = Data(text.utf8)
        guard (try? JSONSerialization.jsonObject(with: data, options: .fragmentsAllowed)) != nil else { return nil }
        var result: [UInt8] = [], depth = 0, inString = false, isEscaped = false
        result.reserveCapacity(data.count * 2)
        let bytes = Array(data)
        func newline() { result.append(10); result += repeatElement(32, count: min(depth, 60) * 2) }
        var index = 0
        while index < bytes.count {
            let byte = bytes[index]
            index += 1
            if inString {
                result.append(byte)
                if isEscaped { isEscaped = false } else if byte == 92 { isEscaped = true } else if byte == 34 { inString = false }
                continue
            }
            switch byte {
            case 32, 9, 10, 13: continue
            case 34: inString = true; result.append(byte)
            case 123, 91: // { [
                result.append(byte)
                var next = index
                while next < bytes.count, [32, 9, 10, 13].contains(bytes[next]) { next += 1 }
                if next < bytes.count, bytes[next] == byte + 2 { result.append(byte + 2); index = next + 1 } else { depth += 1; newline() }
            case 125, 93: depth -= 1; newline(); result.append(byte)
            case 44: result.append(byte); newline()
            case 58: result += [58, 32]
            default: result.append(byte)
            }
        }
        return String(decoding: result, as: UTF8.self)
    }
}
