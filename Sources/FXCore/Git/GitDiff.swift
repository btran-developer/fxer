import Foundation

public struct Diff: Sendable, Equatable {
    public struct Line: Sendable, Equatable {
        public enum Kind: Sendable { case context, added, removed, hunk, note }
        public let kind: Kind
        public let old: Int?
        public let new: Int?
        public let text: String
        /// With something to see where lines were left out.
        public var shown: String { kind == .hunk ? (text.isEmpty ? "⋯" : "⋯ " + text) : text }
    }

    public internal(set) var lines: [Line] = []
    public internal(set) var isBinary = false
    public internal(set) var isTruncated = false

    public var added: Int { lines.count { $0.kind == .added } }
    public var removed: Int { lines.count { $0.kind == .removed } }

    static let limit = 2_000_000
    /// Longer ones are shown without colours.
    public static let colouredLines = 5_000

    /// Blocking. Nil when git could not say.
    public static func load(_ file: ChangedFile, in root: String) -> Diff? {
        if file.section == .untracked || file.section == .recent || file.section == .unsure || file.section == .conflicted {
            return nil // Nothing to compare with, or two things: the file as it is says more.
        }
        if file.section.isOfBranch, file.branch == nil { return nil }
        guard let git = (file.branch?.range.git ?? Git(in: root, workTree: root)).withoutFilters() else { return nil }
        // Programs named in the repository's config must not run here either.
        var arguments = ["diff", "--no-ext-diff", "--no-textconv", "--no-color", "--find-renames", "--ignore-submodules=dirty", "--submodule=short", "--unified=3"]
        if file.section == .staged { arguments.append("--cached") }
        if let range = file.branch?.range { arguments += [range.base, range.tip] }
        guard let output = git.run(arguments + ["--"] + [file.original, file.path].compactMap(\.self), limit: limit),
              output.status == 0 || output.isTruncated else { return nil }
        var diff = parse(output.text)
        diff.isTruncated = output.isTruncated
        return diff
    }

    /// Blocking. Between a kept copy and the file now, which can be gone. Nil when git is missing or too slow.
    public static func load(from copy: String, to path: String?) -> Diff? {
        // Not in the project's folder: this has nothing to do with its repository or what that names.
        guard let output = Git(in: "/").run(
            ["diff", "--no-index", "--no-ext-diff", "--no-textconv", "--no-color", "--unified=3", "--", copy, path ?? "/dev/null"], limit: limit
        ), output.status <= 1 || output.isTruncated else { return nil }
        var diff = parse(output.text)
        diff.isTruncated = output.isTruncated
        return diff
    }

    /// Counts lines within each hunk, because a removed line `-- x` looks just like a header.
    static func parse(_ text: String) -> Diff {
        var diff = Diff(), old = 0, new = 0, oldLeft = 0, newLeft = 0
        // By bytes: to Swift, a Windows line end is one character and not a newline.
        for line in text.utf8.split(separator: 10, omittingEmptySubsequences: false) {
            let raw = Substring(line)
            if oldLeft > 0 || newLeft > 0 {
                var body = String(Substring(line.dropFirst()))
                if body.utf8.last == 13 { body = String(Substring(body.utf8.dropLast())) }
                switch line.first.map({ Character(UnicodeScalar($0)) }) {
                case "+": diff.lines.append(Line(kind: .added, old: nil, new: new, text: body)); new += 1; newLeft -= 1
                case "-": diff.lines.append(Line(kind: .removed, old: old, new: nil, text: body)); old += 1; oldLeft -= 1
                case "\\": diff.lines.append(Line(kind: .note, old: nil, new: nil, text: body.trimmingCharacters(in: .whitespaces)))
                default:
                    diff.lines.append(Line(kind: .context, old: old, new: new, text: body))
                    old += 1; new += 1; oldLeft -= 1; newLeft -= 1
                }
            } else if let match = raw.firstMatch(of: /^@@+ -(\d+)(?:,(\d+))? .*?\+(\d+)(?:,(\d+))? @@+(.*)/) {
                old = Int(match.1) ?? 0
                new = Int(match.3) ?? 0
                oldLeft = match.2.flatMap { Int($0) } ?? 1
                newLeft = match.4.flatMap { Int($0) } ?? 1
                diff.lines.append(Line(kind: .hunk, old: nil, new: nil, text: match.5.trimmingCharacters(in: .whitespaces)))
            } else if raw.hasPrefix("\\ ") {
                diff.lines.append(Line(kind: .note, old: nil, new: nil, text: String(raw.dropFirst(2))))
            } else if raw.hasPrefix("Binary files ") {
                diff.isBinary = true
            }
        }
        return diff
    }
}
