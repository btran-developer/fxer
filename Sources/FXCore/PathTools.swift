import Foundation

public enum PathTools {
    /// Turns what someone typed or pasted into an absolute path, or nil if it is blank.
    ///
    /// Understands `~`, relative paths, `..`, quotes, shell-escaped spaces and `file://` links.
    public static func parse(_ input: String, relativeTo folder: String, home: String = NSHomeDirectory()) -> String? {
        var text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }

        if text.lowercased().hasPrefix("file://") {
            guard let url = URL(string: text), url.isFileURL else { return nil }
            return normalize(url.path(percentEncoded: false))
        }
        if let quote = text.first, quote == "\"" || quote == "'", text.count > 1, text.last == quote {
            text = String(text.dropFirst().dropLast())
            guard !text.isEmpty else { return nil }
        } else {
            text = unescape(text)
        }

        if text == "~" { return normalize(home) }
        if text.hasPrefix("~/") { return normalize(home + text.dropFirst()) }
        if text.hasPrefix("~") {
            let expanded = (text as NSString).expandingTildeInPath
            if expanded.hasPrefix("/") { return normalize(expanded) }
        }
        return normalize(text.hasPrefix("/") ? text : folder + "/" + text)
    }

    /// Removes `.`, `..`, doubled and trailing slashes, as `cd` does: without following links.
    public static func normalize(_ path: String) -> String {
        var parts: [Substring] = []
        for part in path.split(separator: "/") where part != "." {
            if part == ".." { _ = parts.popLast() } else { parts.append(part) }
        }
        return "/" + parts.joined(separator: "/")
    }

    /// Nil at the top of the disk.
    public static func parent(of path: String) -> String? {
        let clean = normalize(path)
        guard clean != "/" else { return nil }
        return normalize(clean + "/..")
    }

    public static func name(of path: String) -> String {
        normalize(path).split(separator: "/").last.map(String.init) ?? "/"
    }

    /// The way from a folder to something in it: `src/a.txt`. By bytes, because an accent can join the slash before it.
    static func relative(_ path: String, to folder: String) -> String {
        String(decoding: Array(path.utf8.dropFirst(folder == "/" ? 1 : folder.utf8.count + 1)), as: UTF8.self)
    }

    public struct Crumb: Equatable, Sendable {
        public let name: String
        public let path: String
    }

    /// Every folder from the top of the disk to `path`.
    public static func crumbs(for path: String) -> [Crumb] {
        var crumbs = [Crumb(name: "/", path: "/")]
        var current = ""
        for part in normalize(path).split(separator: "/") {
            current += "/" + part
            crumbs.append(Crumb(name: String(part), path: current))
        }
        return crumbs
    }

    public static func isFolder(_ path: String) -> Bool {
        var info = stat()
        return stat(path, &info) == 0 && info.st_mode & S_IFMT == S_IFDIR
    }

    /// Which disk a path is on.
    public static func disk(of path: String) -> Int32? {
        var info = stat()
        return stat(path, &info) == 0 ? info.st_dev : nil
    }

    public static func nearestExistingFolder(to path: String) -> String {
        var current = normalize(path)
        while !isFolder(current), let up = parent(of: current) { current = up }
        return current
    }

    public static func realPath(_ path: String) -> String? {
        guard let resolved = realpath(path, nil) else { return nil }
        defer { free(resolved) }
        return String(cString: resolved)
    }

    private static func unescape(_ text: String) -> String {
        var result = ""
        var escaped = false
        for character in text {
            if escaped {
                result.append(character)
                escaped = false
            } else if character == "\\" {
                escaped = true
            } else {
                result.append(character)
            }
        }
        return escaped ? result + "\\" : result
    }
}
