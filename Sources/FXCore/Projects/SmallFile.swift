import Foundation

/// Reads the beginning of a file that nobody vouches for.
public enum SmallFile {
    public enum Problem: Error, Equatable, Sendable { case missing, notAFile, onlyInCloud, unreadable }

    /// Never waits on a pipe, never fetches from iCloud, never reads more than `limit`.
    public static func read(_ path: String, limit: Int) -> Result<(data: Data, size: Int64), Problem> {
        var info = stat()
        guard stat(path, &info) == 0 else { return .failure(.missing) }
        guard info.st_mode & S_IFMT == S_IFREG else { return .failure(.notAFile) }
        guard info.st_flags & UInt32(SF_DATALESS) == 0 else { return .failure(.onlyInCloud) }
        let file = open(path, O_RDONLY | O_NONBLOCK | O_CLOEXEC)
        guard file >= 0 else { return .failure(.unreadable) }
        defer { close(file) }
        var data = Data(count: min(limit, max(0, Int(info.st_size))))
        var filled = 0
        while filled < data.count {
            let count = data.withUnsafeMutableBytes { Darwin.read(file, $0.baseAddress! + filled, $0.count - filled) }
            if count < 0 { return .failure(.unreadable) }
            if count == 0 { break }
            filled += count
        }
        return .success((data.prefix(filled), Int64(info.st_size)))
    }

    static func text(_ path: String, limit: Int = 1_000_000) -> String? {
        guard case .success(let (data, _)) = read(path, limit: limit) else { return nil }
        return String(decoding: data, as: UTF8.self)
    }

    /// For showing text from files: no characters that hide or reorder others.
    ///
    /// Names keep their end, where the ending of the file is. With a limit of one's own, as for a line of output, the beginning is what stays.
    public static func displayable(_ text: String, limit: Int? = nil) -> String {
        var result = String.UnicodeScalarView()
        guard let limit else {
            let all = text.unicodeScalars
            guard all.count > 160 else { return displayable(text, limit: 160) }
            return displayable(String(all.prefix(90)), limit: 90) + "…" + displayable(String(all.suffix(69)), limit: 69)
        }
        for scalar in text.unicodeScalars.prefix(limit) { result.append(isTricky(scalar) ? (scalar == "\n" || scalar == "\t" ? " " : "\u{FFFD}") : scalar) }
        return String(result) + (text.unicodeScalars.count > limit ? "…" : "")
    }

    static func isTricky(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.properties.generalCategory {
        case .control, .format, .lineSeparator, .paragraphSeparator, .privateUse, .surrogate, .unassigned: true
        default: false
        }
    }
}
