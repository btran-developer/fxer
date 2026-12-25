import Foundation

/// What tells one state of a file from another, without reading it.
struct FileMark: Sendable, Hashable, Codable {
    let inode: UInt64
    let size: Int64
    let modified: Int64
    /// The system sets this one by itself, so a tool that puts the old date back is still noticed.
    let changed: Int64
    let isLink: Bool

    private enum CodingKeys: String, CodingKey { case inode = "i", size = "s", modified = "m", changed = "c", isLink = "l" }

    /// Nil for anything but files and links.
    init?(_ info: stat) {
        let type = info.st_mode & S_IFMT
        guard type == S_IFREG || type == S_IFLNK else { return nil }
        func whole(_ time: timespec) -> Int64 { Int64(time.tv_sec) * 1_000_000_000 + Int64(time.tv_nsec) }
        inode = info.st_ino
        size = Int64(info.st_size)
        modified = whole(info.st_mtimespec)
        changed = whole(info.st_ctimespec)
        isLink = type == S_IFLNK
    }

    init?(at path: String) {
        var info = stat()
        guard lstat(path, &info) == 0 else { return nil }
        self.init(info)
    }
}

/// How a file was when somebody last looked, and how it was found now.
public struct KeptState: Sendable, Hashable {
    /// The copy, or nil when there was no such file or none could be made.
    public let copy: String?
    let now: FileMark?
}

/// Copies of the files in one folder as they were when somebody last looked at them, to show what changed and to put it back.
///
/// Only two moments count: when the folder was first kept, and when something is marked as seen. Whatever happens in between,
/// however fast, and whether FXer is open or not, is found by comparing. So nothing here depends on noticing a change in time.
///
/// On the Mac's own disk a copy shares its space with the original until one of them changes.
/// Every method blocks. They wait for each other.
public final class KeptCopies: @unchecked Sendable {
    public enum Problem: Error, Equatable, Sendable {
        /// The home folder, a whole disk, or something above them.
        case tooWide
        case tooMany(Int)
        /// Copies would need as much space again.
        case otherDisk
        case unreadable
        case diskFull
        case cancelled
    }

    public struct Look: Sendable, Equatable {
        public var changes: [ChangedFile] = []
        /// More files than FXer looks at.
        public var isCut = false
        /// How many files the last mark was about, while it can be taken back.
        public var lastMarked = 0
    }

    private struct File: Codable, Equatable {
        var mark: FileMark
        /// Nil when the file could not be copied. It is still known to be there.
        var copy: Int?

        private enum CodingKeys: String, CodingKey { case mark = "f", copy = "k" }
    }

    /// One file as it was before it was marked. Nil when it was not there.
    private struct Earlier: Codable { let file: File? }

    private struct List: Codable {
        var version = 1
        var next = 0
        var seen: [String: File] = [:]
        var earlier: [String: Earlier] = [:]
    }

    /// Above this, looking takes too long to feel light.
    static let limit = 50_000
    /// Larger files are watched, but not copied: once changed, each would take its whole size again.
    static let sizeLimit: Int64 = 1 << 30

    public let root: String
    private let folder: String
    private let limit: Int
    private let lock = NSLock()
    private var list: List?

    /// - Parameter folder: where the copies are, for this one alone and inside `KeptFolders.name`.
    init(of root: String, in folder: String, limit: Int = KeptCopies.limit) {
        self.root = root
        self.folder = folder
        self.limit = limit
    }

    /// Whether a change at this path below the root is surely nothing to look for.
    public static func isLeftOut(_ path: String) -> Bool {
        path.split(separator: "/").contains { TreeWalker.isMade(String($0), inProject: false) } || Worktree.isInsideOne(path)
    }

    // MARK: Beginning

    /// Copies everything as it is now.
    func begin(home: String = NSHomeDirectory(), isCancelled: () -> Bool = { false }, progress: (Int, Int) -> Void = { _, _ in }) throws {
        try lock.withLock {
            let real = PathTools.realPath(root) ?? root, home = PathTools.realPath(home) ?? home
            if real == "/" || real == home || home.hasPrefix(real + "/") || real == "/Volumes" { throw Problem.tooWide }
            guard let stamp = Stamp(root, followingLink: true), stamp.isFolder else { throw Problem.unreadable }
            if Disk.isMountPoint(real, stamp) { throw Problem.tooWide }
            try? FileManager.default.createDirectory(atPath: folder + "/files", withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            guard let own = Stamp(folder) else { throw Problem.diskFull }
            guard own.device == stamp.device else { throw Problem.otherDisk }
            guard let found = scan(isCancelled) else { throw isCancelled() ? Problem.cancelled : Problem.unreadable }
            if found.isCut { throw Problem.tooMany(limit) }
            var new = List(), done = 0
            for (path, mark) in found.files {
                if isCancelled() { throw Problem.cancelled }
                // One that changes at this moment gets another chance. After that it will show as new.
                for mark in [mark, nil, nil] {
                    guard let mark = mark ?? FileMark(at: Disk.join(root, path)) else { break }
                    if let file = try keep(path, mark, &new.next) { new.seen[path] = file; break }
                }
                done += 1
                if done % 200 == 0 { progress(done, found.files.count) }
            }
            try save(new)
        }
    }

    // MARK: Looking

    /// What differs from what was seen. Nil when the folder or the copies can't be read, or when cancelled.
    public func look(isCancelled: () -> Bool = { false }) -> Look? {
        lock.withLock {
            guard var list = loaded(), let found = scan(isCancelled) else { return nil }
            var look = Look(isCut: found.isCut, lastMarked: list.earlier.count), isTidier = false
            for (path, mark) in found.files {
                guard let file = list.seen[path] else {
                    look.changes.append(change(path, .added, nil, mark))
                    continue
                }
                if file.mark == mark { continue }
                if isCancelled() { return nil }
                if isSame(path, mark, file) {
                    // Saved again without a change, or checked out anew. Next time that needs no reading.
                    list.seen[path]?.mark = mark
                    isTidier = true
                } else {
                    look.changes.append(change(path, .modified, file.copy, mark))
                }
            }
            for (path, file) in list.seen where found.files[path] == nil {
                // Left out this time is not deleted: its folder may be unreadable, or count as generated now.
                if isGone(path) { look.changes.append(change(path, .deleted, file.copy, nil)) }
            }
            look.changes.sort { ($0.section, $0.path) < ($1.section, $1.path) }
            if isTidier { try? save(list) }
            return look
        }
    }

    private func change(_ path: String, _ kind: ChangeKind, _ copy: Int?, _ now: FileMark?) -> ChangedFile {
        let section: ChangeSection = kind == .added ? .newSince : kind == .deleted ? .goneSince : .changedSince
        return ChangedFile(path: path, original: nil, kind: kind, section: section, kept: KeptState(copy: copy.map(place), now: now))
    }

    /// Also when a folder has taken its place.
    private func isGone(_ path: String) -> Bool {
        var info = stat()
        if lstat(Disk.join(root, path), &info) == 0 { return FileMark(info) == nil }
        return errno == ENOENT || errno == ENOTDIR
    }

    private func isSame(_ path: String, _ mark: FileMark, _ file: File) -> Bool {
        guard let copy = file.copy, mark.isLink == file.mark.isLink, mark.size == file.mark.size else { return false }
        let path = Disk.join(root, path)
        if mark.isLink { return (try? FileManager.default.destinationOfSymbolicLink(atPath: path)) == (try? FileManager.default.destinationOfSymbolicLink(atPath: place(copy))) }
        return Self.haveSameContents(path, place(copy)) && FileMark(at: path) == mark
    }

    static func haveSameContents(_ a: String, _ b: String) -> Bool {
        Disk.withoutDownloads {
            let files = [a, b].map { open($0, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC) }
            defer { for file in files where file >= 0 { close(file) } }
            guard files.allSatisfy({ $0 >= 0 }) else { return false }
            let size = 1 << 18
            var buffers = [[UInt8](repeating: 0, count: size), [UInt8](repeating: 0, count: size)]
            var offset: off_t = 0
            while true {
                let first = pread(files[0], &buffers[0], size, offset), second = pread(files[1], &buffers[1], size, offset)
                guard first >= 0, first == second else { return false }
                if first == 0 { return true }
                guard memcmp(buffers[0], buffers[1], first) == 0 else { return false }
                offset += off_t(first)
            }
        }
    }

    // MARK: Seen

    /// Takes these as seen, in the state in which they were found. What changed again since then stays in the list.
    /// Returns how many were taken, or nil when nothing could be saved.
    public func markSeen(_ changes: [ChangedFile]) -> Int? {
        lock.withLock {
            guard let old = loaded() else { return nil }
            var new = old
            new.earlier = [:]
            for change in changes {
                guard let kept = change.kept, new.earlier[change.path] == nil else { continue }
                if let mark = kept.now {
                    guard let file = try? keep(change.path, mark, &new.next) else { continue }
                    new.seen[change.path] = file
                } else {
                    guard isGone(change.path) else { continue }
                    new.seen[change.path] = nil
                }
                new.earlier[change.path] = Earlier(file: old.seen[change.path])
            }
            guard !new.earlier.isEmpty else { return 0 }
            do { try save(new) } catch {
                // The list still says what it said, so these copies are nobody's.
                for path in new.earlier.keys { if let copy = new.seen[path]?.copy { remove(copy) } }
                return nil
            }
            // The copies from before this mark stay until the next one, to take it back.
            for earlier in old.earlier.values { if let copy = earlier.file?.copy { remove(copy) } }
            return new.earlier.count
        }
    }

    /// As it was before the last mark.
    public func takeBackMark() -> Bool {
        lock.withLock {
            guard let old = loaded(), !old.earlier.isEmpty else { return false }
            var new = old
            new.earlier = [:]
            for (path, earlier) in old.earlier { new.seen[path] = earlier.file }
            guard (try? save(new)) != nil else { return false }
            for path in old.earlier.keys { if let copy = old.seen[path]?.copy { remove(copy) } }
            return true
        }
    }

    // MARK: Files

    private struct Scan { var files: [String: FileMark] = [:]; var isCut = false }

    /// All files but those that tools make, git's own and other checkouts. Nil when the folder can't be read, or when cancelled.
    private func scan(_ isCancelled: () -> Bool) -> Scan? {
        var found = Scan(), level = [""]
        guard let disk = Stamp(root, followingLink: true)?.device else { return nil }
        while !level.isEmpty {
            var next: [String] = []
            for relative in level {
                if isCancelled() { return nil }
                let folder = relative.isEmpty ? root : Disk.join(root, relative)
                guard let names = try? Disk.children(of: folder) else {
                    if relative.isEmpty { return nil }
                    continue
                }
                if !relative.isEmpty, names.contains(".git"), Worktree.isOne(folder) { continue }
                let isProject = TreeWalker.isProject(names)
                for name in names where name != ".DS_Store" && !name.hasPrefix(Disk.temporaryPrefix) {
                    let path = relative.isEmpty ? name : relative + "/" + name
                    var info = stat()
                    guard lstat(Disk.join(folder, name), &info) == 0 else { continue }
                    if info.st_mode & S_IFMT == S_IFDIR {
                        if info.st_dev == disk, !TreeWalker.isMade(name, inProject: isProject) { next.append(path) }
                    } else if name != ".git", let mark = FileMark(info) {
                        guard found.files.count < limit else { found.isCut = true; return found }
                        found.files[path] = mark
                    }
                }
            }
            level = next
        }
        return found
    }

    private func place(_ copy: Int) -> String { "\(folder)/files/\(copy / 1000)/\(copy)" }

    /// Nil when the file is no longer as `mark` says. A file that can't be copied is kept without a copy.
    private func keep(_ path: String, _ mark: FileMark, _ next: inout Int) throws -> File? {
        let source = Disk.join(root, path)
        guard FileMark(at: source) == mark else { return nil }
        if mark.size > Self.sizeLimit { return File(mark: mark, copy: nil) }
        while true {
            next += 1
            let copy = next, target = place(copy)
            if clonefile(source, target, UInt32(CLONE_NOFOLLOW)) == 0 {
                if FileMark(at: source) == mark { return File(mark: mark, copy: copy) }
                remove(copy)
                return nil
            }
            switch errno {
            case EEXIST: continue // Left by an FXer that ended half way.
            case ENOENT where !PathTools.isFolder(PathTools.parent(of: target)!):
                guard mkdir(PathTools.parent(of: target)!, 0o700) == 0 else { throw Problem.diskFull }
                next -= 1
            case ENOENT: return nil
            case ENOSPC, EDQUOT: throw Problem.diskFull
            default: return File(mark: mark, copy: nil)
            }
        }
    }

    private func remove(_ copy: Int) { Disk.removeKept(place(copy)) }

    // MARK: The list

    private func save(_ new: List) throws {
        let encoder = JSONEncoder()
        guard let data = try? encoder.encode(new), Disk.writeOwn(data, to: folder + "/list.json") else { throw Problem.diskFull }
        list = new
    }

    /// From the disk the first time. Copies that no list knows are what an FXer left behind that ended half way.
    private func loaded() -> List? {
        if let list { return list }
        guard let data = FileManager.default.contents(atPath: folder + "/list.json"), let found = try? JSONDecoder().decode(List.self, from: data), found.version == 1 else { return nil }
        let known = Set(found.seen.values.compactMap(\.copy) + found.earlier.values.compactMap { $0.file?.copy })
        for group in (try? Disk.children(of: folder + "/files")) ?? [] {
            for name in (try? Disk.children(of: folder + "/files/" + group)) ?? [] {
                if let copy = Int(name), !known.contains(copy) { remove(copy) }
            }
        }
        list = found
        return found
    }
}
