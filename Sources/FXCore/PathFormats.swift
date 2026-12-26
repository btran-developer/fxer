import Foundation

/// The ways a path is written elsewhere.
public enum PathFormats {
    /// Without the middle when it is long, because both ends say the most.
    public static func shortened(_ text: String, to most: Int) -> String {
        guard text.count > most, most > 2 else { return text }
        let start = (most - 1) * 3 / 7
        return text.prefix(start) + "…" + text.suffix(most - 1 - start)
    }

    /// Safe to paste into zsh or bash, whatever the name contains.
    public static func shell(_ path: String) -> String {
        // A leading dash would read as an option.
        quote(path.hasPrefix("-") ? "./" + path : path)
    }

    /// Any text as exactly one word of a shell command.
    public static func quote(_ path: String) -> String {
        guard !path.isEmpty else { return "''" }
        let isPlain = path.utf8.allSatisfy { byte in
            (byte | 32) &- 97 < 26 || byte &- 48 < 10 || "_@%+=:,./-".utf8.contains(byte)
        }
        if isPlain { return path }
        guard path.unicodeScalars.contains(where: { $0.value < 32 || (127..<160).contains($0.value) }) else {
            return "'" + path.replacing("'", with: "'\\''") + "'"
        }
        // Control characters are spelled out: a raw newline could run half a command when pasted.
        var result = "$'"
        for scalar in path.unicodeScalars {
            switch scalar {
            case "\\": result += "\\\\"
            case "'": result += "\\'"
            case "\n": result += "\\n"
            case "\t": result += "\\t"
            case "\r": result += "\\r"
            case _ where scalar.value < 32 || (127..<160).contains(scalar.value):
                result += String(scalar).utf8.map { String(format: "\\x%02x", $0) }.joined()
            default: result.unicodeScalars.append(scalar)
            }
        }
        return result + "'"
    }

    /// `[name](path/to/name)`, with a destination every renderer accepts.
    public static func markdown(name: String, destination: String) -> String {
        var label = ""
        for character in name {
            if character.isNewline { label += " " } else {
                if "\\[]*_`<>".contains(character) { label += "\\" }
                label.append(character)
            }
        }
        return "[\(label)](\(urlPath(destination)))"
    }

    /// Percent-encodes everything but letters, digits, `-._~` and the slashes.
    public static func urlPath(_ path: String) -> String {
        path.utf8.map { byte in
            (byte | 32) &- 97 < 26 || byte &- 48 < 10 || "-._~/".utf8.contains(byte)
                ? String(UnicodeScalar(byte)) : String(format: "%%%02X", byte)
        }.joined()
    }

    /// `~/dev` for a folder at home.
    public static func tilde(_ path: String, home: String = NSHomeDirectory()) -> String { relative(path, to: home).map { $0 == "." ? "~" : "~/" + $0 } ?? path }

    /// Nil when `path` is not below `root`.
    public static func relative(_ path: String, to root: String) -> String? {
        if path == root { return "." }
        let prefix = root == "/" ? "/" : root + "/"
        return path.hasPrefix(prefix) ? String(path.dropFirst(prefix.count)) : nil
    }
}

/// A place in a file, as compilers print it: `src/main.swift:12:5`.
public struct FileLocation: Sendable, Equatable {
    public let path: String
    public let line: Int?
    public let column: Int?

    public init(path: String, line: Int? = nil, column: Int? = nil) {
        self.path = path
        self.line = line
        self.column = column
    }

    /// Readings of what was typed, likeliest first. A name may really contain a colon,
    /// so the literal reading leads and the caller takes the first that exists.
    public static func readings(of input: String, relativeTo folder: String, home: String = NSHomeDirectory()) -> [FileLocation] {
        var readings: [FileLocation] = []
        if let whole = PathTools.parse(input, relativeTo: folder, home: home) { readings.append(FileLocation(path: whole)) }
        if let match = input.trimmingCharacters(in: .whitespacesAndNewlines).wholeMatch(of: /(.+?):(\d{1,9})(?::(\d{1,9}))?:?/),
           let line = Int(match.2), line > 0 {
            // "/a b/c.swift":12 puts the quotes around the path only.
            if let path = PathTools.parse(String(match.1), relativeTo: folder, home: home) {
                readings.append(FileLocation(path: path, line: line, column: match.3.flatMap { Int($0) }.flatMap { $0 > 0 ? $0 : nil }))
            }
        }
        return readings
    }

    /// Whether text is meant as a path, and not as a few letters to search for.
    public static func looksLikePath(_ text: String) -> Bool {
        let text = text.trimmingCharacters(in: .whitespaces)
        return text.contains("/") || text.hasPrefix("~") || text == ".." || text.hasPrefix("\"") || text.hasPrefix("'")
            || text.contains(/\w\.\w+:\d+/)
    }
}
