import Foundation

/// What is in an archive, for a preview. Nothing is unpacked and nothing is written.
public struct ArchiveListing: Sendable, Equatable {
    /// One line of the tree.
    public struct Row: Sendable, Equatable {
        public let name: String
        public let depth: Int
        public let isFolder: Bool
        /// Unpacked. Only zip files say so without being read to the end.
        public let size: Int64?
    }

    public let kind: String
    public private(set) var rows: [Row] = []
    /// Files, not counting folders.
    public private(set) var files = 0
    /// All files together, unpacked.
    public private(set) var size: Int64?
    /// There is more in there than is listed.
    public private(set) var isCut = false
    public private(set) var needsPassword = false

    /// Enough for a look. A longer list would only be scrolled past.
    static let mostRows = 2_000

    struct Entry { let path: String; let isFolder: Bool; let size: Int64? }

    /// Blocking, for at most about `timeout`. Nil when it is no archive that FXer opens.
    public static func read(_ path: String, timeout: TimeInterval = 4) -> ArchiveListing? {
        let file = open(path, O_RDONLY | O_NONBLOCK | O_CLOEXEC)
        guard file >= 0 else { return nil }
        defer { close(file) }
        var info = stat()
        guard fstat(file, &info) == 0, info.st_mode & S_IFMT == S_IFREG, let format = ArchiveFormat.detect(file) else { return nil }
        switch format {
        case .single:
            return ArchiveListing(kind: "Compressed file", [Entry(path: ArchiveFormat.contentName(of: PathTools.name(of: path)), isFolder: false, size: nil)])
        case .zip:
            guard let list = ZipDirectory(file, size: Int64(info.st_size), keeping: mostRows * 5) else { return nil }
            var made = ArchiveListing(kind: "Zip archive", list.entries)
            made.needsPassword = list.needsPassword
            if list.count > list.entries.count { made.isCut = true }
            made.size = list.size
            return made
        case .tar:
            lseek(file, 0, SEEK_SET)
            let most = 1 << 20
            let (bytes, isWhole) = ToolRun.head("/usr/bin/tar", ["-tf", "-", "--passphrase", "none"], input: file, count: most, timeout: timeout)
            var lines = String(decoding: bytes, as: UTF8.self).split(separator: "\n", omittingEmptySubsequences: true)
            // The last name may be only half of one.
            if !isWhole, bytes.last != UInt8(ascii: "\n") { _ = lines.popLast() }
            var made = ArchiveListing(kind: "Tar archive", lines.map { Entry(path: String($0), isFolder: $0.hasSuffix("/"), size: nil) })
            if !isWhole { made.isCut = true }
            return made
        }
    }

    /// Folders that only show in the names of other things get a line as well.
    init(kind: String, _ entries: [Entry]) {
        final class Node {
            var children: [String: Node] = [:], isFolder: Bool, size: Int64?
            init(isFolder: Bool) { self.isFolder = isFolder }
        }
        self.kind = kind
        let top = Node(isFolder: true)
        for entry in entries where !entry.path.hasPrefix("__MACOSX/") {
            let parts = entry.path.split(separator: "/").filter { $0 != "." }.prefix(64).map(String.init)
            // What a Mac adds for itself is not made either.
            guard let last = parts.last, !last.hasPrefix("._"), last != ".DS_Store" else { continue }
            var node = top
            for (index, part) in parts.enumerated() {
                let isFolder = index < parts.count - 1 || entry.isFolder
                let next = node.children[part] ?? Node(isFolder: isFolder)
                if isFolder { next.isFolder = true }
                node.children[part] = next
                node = next
            }
            if !entry.isFolder { node.size = entry.size; files += 1 }
        }
        func add(_ node: Node, _ depth: Int) {
            let sorted = node.children.sorted { a, b in
                a.value.isFolder == b.value.isFolder ? a.key.localizedStandardCompare(b.key) == .orderedAscending : a.value.isFolder
            }
            for (name, child) in sorted {
                guard rows.count < Self.mostRows else { isCut = true; return }
                rows.append(Row(name: SmallFile.displayable(name), depth: depth, isFolder: child.isFolder, size: child.isFolder ? nil : child.size))
                add(child, depth + 1)
            }
        }
        add(top, 0)
    }
}
