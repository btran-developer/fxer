import CryptoKit
import Foundation

/// What a path held at one moment. Links are never followed.
struct Stamp: Equatable, Sendable, Codable {
    let device: Int32
    let inode: UInt64
    let type: mode_t
    let size: Int64
    let modified: Int64
    let flags: UInt32

    init?(_ path: String, followingLink: Bool = false) {
        var info = stat()
        guard (followingLink ? stat(path, &info) : lstat(path, &info)) == 0 else { return nil }
        device = info.st_dev
        inode = info.st_ino
        type = info.st_mode & S_IFMT
        size = Int64(info.st_size)
        modified = Int64(info.st_mtimespec.tv_sec) * 1_000_000_000 + Int64(info.st_mtimespec.tv_nsec)
        flags = info.st_flags
    }

    var isFolder: Bool { type == S_IFDIR }
    var isLocked: Bool { flags & UInt32(UF_IMMUTABLE | SF_IMMUTABLE | UF_APPEND | SF_APPEND) != 0 }

    /// The same thing on disk, whatever happened to its contents.
    func isSameItem(as other: Stamp?) -> Bool {
        guard let other else { return false }
        return device == other.device && inode == other.inode && type == other.type
    }

    /// Unchanged contents. A folder's own size means nothing.
    func isUnchanged(from other: Stamp?) -> Bool {
        isSameItem(as: other) && modified == other!.modified && (isFolder || size == other!.size)
    }
}

/// The few system calls everything else is made of.
enum Disk {
    static func exists(_ path: String) -> Bool { Stamp(path) != nil }

    static func join(_ folder: String, _ name: String) -> String { folder == "/" ? "/" + name : folder + "/" + name }

    static func check(_ result: Int32, _ path: String) throws {
        if result != 0 { throw OperationError(errno: errno, path: path) }
    }

    static func children(of folder: String) throws -> [String] {
        guard let dir = opendir(folder) else { throw OperationError(errno: errno, path: folder) }
        defer { closedir(dir) }
        let offset = MemoryLayout<dirent>.offset(of: \.d_name)!
        var names: [String] = []
        while true {
            errno = 0
            guard let entry = readdir(dir) else {
                // An incomplete list must never pass for a complete one.
                if errno != 0 { throw OperationError(errno: errno, path: folder) }
                return names.sorted()
            }
            let name = String(cString: (UnsafeRawPointer(entry) + offset).assumingMemoryBound(to: CChar.self))
            if name != ".", name != ".." { names.append(name) }
        }
    }

    /// Renames without ever overwriting: throws `.exists` when `target` is taken.
    static func rename(_ source: String, to target: String) throws {
        if renamex_np(source, target, UInt32(RENAME_EXCL)) == 0 { return }
        let code = errno
        switch code {
        case EEXIST where isSameEntry(source, target):
            // Only the case changes. The "existing" item is the item itself.
            try check(Darwin.rename(source, target), source)
        case ENOTSUP, EINVAL:
            // Some network and FAT disks cannot promise exclusivity. Look first.
            guard Stamp(source) != nil else { throw OperationError.vanished(PathTools.name(of: source)) }
            guard !exists(target) || isSameEntry(source, target) else { throw OperationError.exists(PathTools.name(of: target)) }
            try check(Darwin.rename(source, target), source)
        case EEXIST: throw OperationError.exists(PathTools.name(of: target))
        case ENOENT where exists(source):
            throw OperationError.vanished(PathTools.name(of: PathTools.parent(of: target) ?? target))
        case EACCES where Stamp(source)?.isLocked != true, EPERM where Stamp(source)?.isLocked != true:
            // Blame the folder that refuses, when it is the target's.
            let folder = PathTools.parent(of: target) ?? "/"
            throw OperationError(errno: code, path: access(folder, W_OK) == 0 ? source : folder)
        default: throw OperationError(errno: code, path: source)
        }
    }

    static func isMountPoint(_ path: String, _ stamp: Stamp) -> Bool {
        guard stamp.isFolder else { return false }
        guard let parent = PathTools.parent(of: path) else { return true }
        return Stamp(parent, followingLink: true)?.device != stamp.device
    }

    /// Two spellings of one name on a disk that ignores case.
    static func isSameEntry(_ a: String, _ b: String) -> Bool {
        guard let folder = PathTools.parent(of: a), folder == PathTools.parent(of: b),
              PathTools.name(of: a).compare(PathTools.name(of: b), options: .caseInsensitive) == .orderedSame,
              let stamp = Stamp(a), stamp.isSameItem(as: Stamp(b)) else { return false }
        return pathconf(folder, _PC_CASE_SENSITIVE) == 0
    }

    /// Whether `folder` is `item` or lies somewhere inside it, compared by identity and not by spelling.
    static func isInside(_ folder: String, _ item: Stamp) -> Bool {
        var current = PathTools.realPath(folder) ?? folder
        while true {
            if item.isSameItem(as: Stamp(current)) { return true }
            guard let up = PathTools.parent(of: current) else { return false }
            current = up
        }
    }

    /// A summary of an item and everything in it, to notice later whether anything changed, also after FXer was quit and opened again.
    static func fingerprint(_ path: String) -> Int? {
        var hash = SHA256()
        func combine(_ number: some FixedWidthInteger) { withUnsafeBytes(of: Int64(truncatingIfNeeded: number).littleEndian) { hash.update(bufferPointer: $0) } }
        func add(_ path: String, _ name: String) -> Bool {
            guard let stamp = Stamp(path) else { return false }
            combine(name.utf8.count)
            hash.update(data: Data(name.utf8))
            combine(stamp.device)
            combine(stamp.inode)
            combine(stamp.type)
            guard stamp.isFolder else {
                combine(stamp.size)
                combine(stamp.modified)
                return true
            }
            guard let names = try? children(of: path) else { return false }
            // Finder drops these in any folder it shows.
            let relevant = names.filter { $0 != ".DS_Store" }
            combine(relevant.count)
            return relevant.allSatisfy { add(join(path, $0), $0) }
        }
        return add(path, "") ? hash.finalize().withUnsafeBytes { Int(truncatingIfNeeded: $0.loadUnaligned(as: Int64.self)) } : nil
    }

    /// Deletes something FXer itself made and nobody has seen: a temporary copy.
    static func removeOwn(_ path: String) {
        precondition(PathTools.name(of: path).hasPrefix(temporaryPrefix), "only temporary copies may be deleted")
        func remove(_ path: String) {
            guard let stamp = Stamp(path) else { return }
            if stamp.flags != 0 { lchflags(path, 0) }
            guard stamp.isFolder else { unlink(path); return }
            // A copied "deny delete" rule or read-only mode would otherwise keep it alive.
            clearACL(path)
            chmod(path, 0o700)
            for name in (try? children(of: path)) ?? [] { remove(join(path, name)) }
            rmdir(path)
        }
        remove(path)
    }

    static let temporaryPrefix = ".fxer-partial-"

    static func temporaryPath(in folder: String) -> String { join(folder, temporaryPrefix + UUID().uuidString) }

    static func clearACL(_ path: String) {
        guard let empty = acl_init(0) else { return }
        acl_set_link_np(path, ACL_TYPE_EXTENDED, empty)
        acl_free(UnsafeMutableRawPointer(empty))
    }
}
