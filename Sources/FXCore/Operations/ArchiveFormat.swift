import Foundation

/// What an archive is, told by its first bytes and never by its name.
///
/// The tool that unpacks knows many more formats, among them one that is only a text naming files on this Mac to
/// take in. So it is given nothing but what was recognised here.
public enum ArchiveFormat: Sendable, Equatable {
    case zip
    case tar(Packing?)
    /// One file, made smaller.
    case single(Packing)

    public enum Packing: Sendable, Equatable {
        case gzip, bzip2, xz

        init?(_ head: [UInt8]) {
            if head.starts(with: [0x1f, 0x8b]) { self = .gzip }
            else if head.starts(with: Array("BZh".utf8)) { self = .bzip2 }
            else if head.starts(with: [0xfd, 0x37, 0x7a, 0x58, 0x5a, 0x00]) { self = .xz }
            else { return nil }
        }

        /// Reads one stream and writes another.
        var tool: (path: String, arguments: [String]) {
            switch self {
            case .gzip: ("/usr/bin/gzip", ["-dc"])
            case .bzip2: ("/usr/bin/bzip2", ["-dc"])
            case .xz: ("/usr/bin/compression_tool", ["-decode", "-a", "lzma"])
            }
        }
    }

    /// Whether a menu should offer to extract something of this name. What it really is shows when it is opened.
    public static func looksLikeOne(_ name: String) -> Bool { suffix(of: name) != nil }

    private static let suffixes = [
        ".tar.gz", ".tar.bz2", ".tar.xz", ".tgz", ".tbz2", ".tbz", ".txz", ".zip", ".tar", ".gz", ".bz2", ".xz",
    ]

    private static func suffix(of name: String) -> String? {
        let lower = name.lowercased()
        return suffixes.first { lower.hasSuffix($0) && lower.utf8.count > $0.utf8.count }
    }

    /// `site.tar.gz` holds `site`; `notes.txt.gz` holds `notes.txt`.
    static func contentName(of name: String) -> String {
        suffix(of: name).map { String(name.dropLast($0.count)) } ?? FileNames.split(name).base
    }

    /// Nil when it is none of these.
    static func detect(_ file: Int32) -> ArchiveFormat? {
        var head = [UInt8](repeating: 0, count: 512)
        let count = pread(file, &head, head.count, 0)
        guard count > 0 else { return nil }
        head = Array(head[..<count])
        if head.starts(with: [0x50, 0x4b, 3, 4]) || head.starts(with: [0x50, 0x4b, 5, 6]) { return .zip }
        if isTar(head) { return .tar(nil) }
        guard let packing = Packing(head) else { return nil }
        lseek(file, 0, SEEK_SET)
        defer { lseek(file, 0, SEEK_SET) }
        return isTar(ToolRun.head(packing.tool.path, packing.tool.arguments, input: file, count: 512)) ? .tar(packing) : .single(packing)
    }

    /// Every tar begins with a header that carries its own sum.
    private static func isTar(_ head: [UInt8]) -> Bool {
        guard head.count == 512, !head.starts(with: Array("#mtree".utf8)) else { return false }
        let field = head[148..<156].filter { $0 != 0 && $0 != 0x20 }
        guard !field.isEmpty, let noted = Int(String(decoding: field, as: UTF8.self), radix: 8) else { return false }
        return noted == head.indices.reduce(0) { $0 + ((148..<156).contains($1) ? 0x20 : Int(head[$1])) }
    }
}

/// The list at the end of a zip file: enough to refuse it before anything is unpacked.
struct ZipDirectory {
    var needsPassword = false
    /// As claimed. The disk is watched as well.
    var size: Int64 = 0
    /// All of them, also those not kept.
    private(set) var count = 0
    private(set) var entries: [ArchiveListing.Entry] = []

    /// Nil when there is no list, or one that makes no sense.
    /// - Parameter keeping: how many names to keep, for a preview.
    init?(_ file: Int32, size length: Int64, keeping: Int = 0) {
        func bytes(_ offset: Int64, _ count: Int) -> [UInt8]? {
            guard offset >= 0, count >= 0, offset <= length, Int64(count) <= length - offset else { return nil }
            var data = [UInt8](repeating: 0, count: count)
            return pread(file, &data, count, offset) == count ? data : nil
        }
        func number(_ data: [UInt8], _ at: Int, _ count: Int) -> UInt64 {
            (0..<count).reduce(0) { $0 | UInt64(data[at + $1]) << (8 * $1) }
        }
        let tailLength = Int(min(length, 65_557)), tailStart = length - Int64(tailLength)
        guard let tail = bytes(tailStart, tailLength), tailLength >= 22,
              let end = stride(from: tailLength - 22, through: 0, by: -1).first(where: { number(tail, $0, 4) == 0x0605_4b50 }) else { return nil }
        var listLength = number(tail, end + 12, 4), listStart = number(tail, end + 16, 4)
        if listLength == 0xffff_ffff || listStart == 0xffff_ffff || number(tail, end + 10, 2) == 0xffff {
            // Large archives have a second ending with room for large numbers.
            if let locator = bytes(tailStart + Int64(end) - 20, 20), number(locator, 0, 4) == 0x0706_4b50,
               let position = Int64(exactly: number(locator, 8, 8)), let large = bytes(position, 56), number(large, 0, 4) == 0x0606_4b50 {
                listLength = number(large, 40, 8)
                listStart = number(large, 48, 8)
            }
        }
        guard listLength < 1 << 30, let start = Int64(exactly: listStart), let list = bytes(start, Int(listLength)) else { return nil }
        var at = 0
        while at + 46 <= list.count, number(list, at, 4) == 0x0201_4b50 {
            if number(list, at + 8, 2) & 1 != 0 { needsPassword = true }
            var claimed = number(list, at + 24, 4)
            let nameLength = Int(number(list, at + 28, 2)), extraLength = Int(number(list, at + 30, 2)), commentLength = Int(number(list, at + 32, 2))
            if claimed == 0xffff_ffff {
                var extra = at + 46 + nameLength
                let extraEnd = min(extra + extraLength, list.count)
                while extra + 4 <= extraEnd {
                    let length = Int(number(list, extra + 2, 2))
                    if number(list, extra, 2) == 1, length >= 8, extra + 12 <= extraEnd { claimed = number(list, extra + 4, 8) }
                    extra += 4 + length
                }
            }
            let (sum, overflows) = size.addingReportingOverflow(Int64(clamping: claimed))
            size = overflows ? .max : sum
            count += 1
            if entries.count < keeping, at + 46 + nameLength <= list.count {
                let name = String(decoding: list[(at + 46)..<(at + 46 + nameLength)], as: UTF8.self)
                entries.append(.init(path: name, isFolder: name.hasSuffix("/"), size: Int64(clamping: claimed)))
            }
            at += 46 + nameLength + extraLength + commentLength
        }
    }
}
