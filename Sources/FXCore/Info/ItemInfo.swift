import Foundation
import ImageIO
import UniformTypeIdentifiers

/// What Get Info shows at once: everything the disk answers without reading the contents.
public struct ItemInfo: Sendable, Equatable {
    public struct Person: Sendable, Equatable {
        public let name: String
        public let isMe: Bool
    }

    /// One line of the permissions: who, and what they may do.
    public struct Right: Sendable, Equatable {
        public let who: String
        /// `Read and write`
        public let words: String
    }

    public let item: FileItem
    /// Nil for folders, which have to be counted: see `FolderContents`.
    public let size: Int64?
    /// What it takes up. Less than the size when it is compressed, a clone or only in iCloud.
    public let sizeOnDisk: Int64?
    /// Nil where the disk doesn't note it.
    public let created: Date?
    public let modified: Date
    /// The folder it is in. Nil for the top of the disk.
    public let folder: String?
    /// As the link has it.
    public let linkTarget: String?
    /// Where that leads in the end. Nil when it leads nowhere.
    public let resolvedTarget: String?
    public let owner: Person
    public let group: String
    /// The nine ordinary bits and the three special ones.
    public let mode: UInt16
    public let isLocked: Bool
    /// The system's own lock, which nobody can open here.
    public let isLockedBySystem: Bool
    public let isOnlyInICloud: Bool
    /// More rules than the three lines can show, such as "everyone may not delete".
    public let hasCustomRules: Bool

    /// `644`, or `4755` when there are special bits.
    public var octal: String { String(mode, radix: 8).leftPadded(to: 3) }

    /// `rw-r--r--`
    public var symbols: String {
        (0..<9).map { mode & (0o400 >> $0) != 0 ? ["r", "w", "x"][$0 % 3] : "-" }.joined()
    }

    public var rights: [Right] {
        let isFolder = item.isFolder || item.isPackage
        return [
            Right(who: owner.isMe ? "\(owner.name) (you)" : owner.name, words: Self.words(mode >> 6, isFolder: isFolder)),
            Right(who: "Group \(group)", words: Self.words(mode >> 3, isFolder: isFolder)),
            Right(who: "Everyone else", words: Self.words(mode, isFolder: isFolder)),
        ]
    }

    /// Why the lock and the permissions can't be changed here, or nil when they can.
    public var obstacle: String? {
        if linkTarget != nil { return "This is a link. Get Info on what it leads to." }
        if isLockedBySystem { return "macOS protects this item." }
        return owner.isMe ? nil : "It belongs to \(owner.name)."
    }

    public static func words(_ bits: UInt16, isFolder: Bool) -> String {
        if isFolder {
            // For a folder the bits mean other things: seeing the names, changing what is in it, and going through it.
            return switch bits & 7 {
            case 7: "Open, and add or remove items"
            case 5: "Open"
            case 0: "No access"
            case 4: "See the names only"
            case 1: "Pass through only"
            case 3: "Pass through, and add or remove items"
            default: "See the names, but not open"
            }
        }
        return switch bits & 7 {
        case 7: "Read, write and run"
        case 6: "Read and write"
        case 5: "Read and run"
        case 4: "Read only"
        case 3: "Write and run"
        case 2: "Write only"
        case 1: "Run only"
        default: "No access"
        }
    }

    /// Blocking. Nil when it is gone. Links are described themselves, not what they lead to.
    public static func read(_ path: String) -> ItemInfo? {
        var info = stat()
        guard lstat(path, &info) == 0, let stamp = Stamp(path), let item = FolderReader.item(at: path) else { return nil }
        let isFolder = stamp.isFolder, isLink = stamp.type == S_IFLNK
        let born = info.st_birthtimespec
        return ItemInfo(
            item: item, size: isFolder ? nil : stamp.size, sizeOnDisk: isFolder ? nil : Int64(info.st_blocks) * 512,
            created: born.tv_sec > 0 ? Date(timeIntervalSince1970: Double(born.tv_sec)) : nil, modified: item.modified,
            folder: PathTools.parent(of: path), linkTarget: isLink ? item.linkTarget : nil, resolvedTarget: isLink ? PathTools.realPath(path) : nil,
            owner: Person(name: name(ofUser: info.st_uid), isMe: info.st_uid == geteuid()), group: name(ofGroup: info.st_gid),
            mode: UInt16(info.st_mode & 0o7777), isLocked: stamp.flags & UInt32(UF_IMMUTABLE) != 0,
            isLockedBySystem: stamp.flags & UInt32(SF_IMMUTABLE | SF_RESTRICTED) != 0, isOnlyInICloud: stamp.isElsewhere, hasCustomRules: Disk.hasACL(path)
        )
    }

    private static func name(ofUser id: uid_t) -> String {
        var entry = passwd(), found: UnsafeMutablePointer<passwd>?, buffer = [CChar](repeating: 0, count: 4096)
        return getpwuid_r(id, &entry, &buffer, buffer.count, &found) == 0 && found != nil ? String(cString: entry.pw_name) : "user \(id)"
    }

    private static func name(ofGroup id: gid_t) -> String {
        var entry = Darwin.group(), found: UnsafeMutablePointer<Darwin.group>?, buffer = [CChar](repeating: 0, count: 16384)
        return getgrgid_r(id, &entry, &buffer, buffer.count, &found) == 0 && found != nil ? String(cString: entry.gr_name) : "\(id)"
    }

    /// Blocking. Width and height of a picture as it is shown, from its first bytes: nothing is decoded.
    public static func pictureSize(_ path: String) -> (width: Int, height: Int)? {
        guard let source = Picture.source(path), let found = CGImageSourceCopyPropertiesAtIndex(source, CGImageSourceGetPrimaryImageIndex(source), nil) as? [CFString: Any],
              let width = found[kCGImagePropertyPixelWidth] as? Int, let height = found[kCGImagePropertyPixelHeight] as? Int else { return nil }
        // Photos taken upright are often stored lying down, with a note to turn them.
        let isTurned = (found[kCGImagePropertyOrientation] as? Int).map { $0 >= 5 } ?? false
        return isTurned ? (height, width) : (width, height)
    }
}

/// Opening pictures the careful way.
enum Picture {
    static func isOne(_ name: String) -> Bool {
        UTType(filenameExtension: FileKind.fileExtension(of: name))?.conforms(to: .image) ?? false
    }

    /// Nil for anything but an ordinary file that is really on this Mac.
    static func source(_ path: String) -> CGImageSource? {
        guard isOne(path), let stamp = Stamp(path, followingLink: true), stamp.type == S_IFREG, !stamp.isElsewhere else { return nil }
        return Disk.withoutDownloads { CGImageSourceCreateWithURL(URL(filePath: path) as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) }
    }
}

private extension String {
    func leftPadded(to length: Int) -> String { String(repeating: "0", count: max(0, length - count)) + self }
}
