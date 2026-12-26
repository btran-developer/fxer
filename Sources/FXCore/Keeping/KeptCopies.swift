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

    func hasSameDate(as other: FileMark) -> Bool { size == other.size && modified == other.modified && isLink == other.isLink }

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
        /// The home folder, a whole disk, something above them, or where the copies themselves are.
        case tooWide
        case tooMany(Int)
        /// Copies would need as much space again.
        case otherDisk
        case unreadable
        /// FXer's own list of folders is there, but can't be read. Writing a new one would lose the others.
        case listUnreadable
        case diskFull
        case cancelled
    }

    public struct Look: Sendable, Equatable {
        public var changes: [ChangedFile] = []
        /// More files than FXer looks at.
        public var isCut = false
        /// How many files the last mark was about, while it can be taken back.
        public var lastMarked = 0
        /// What changed since `beginRound`. Nil when none was begun.
        public var round: [ChangedFile]?
        /// The files that were asked about, compared with how each was then.
        public var asked: [UUID: Asked] = [:]
    }

    public enum Asked: Sendable, Equatable {
        case same
        case changed(ChangedFile)
    }

    private struct File: Codable, Equatable {
        var mark: FileMark
        /// Nil when the file could not be copied. It is still known to be there.
        var copy: Int?

        private enum CodingKeys: String, CodingKey { case mark = "f", copy = "k" }
    }

    /// One file as it was before it was marked. Nil when it was not there.
    private struct Earlier: Codable { var file: File? }
    private struct AskedFile: Codable { var path: String; var file: File? }

    private struct List: Codable {
        var version = 1
        var next = 0
        var seen: [String: File] = [:]
        var earlier: [String: Earlier] = [:]
        /// The moment comments were last given to an agent: files that were not as in `seen` then, or have been marked since. Nil when there is none.
        var round: [String: Earlier]?
        /// Files that a comment is about, by its id, as they were when it was given to an agent. These stay through later rounds.
        var asked: [String: AskedFile]?
        /// Folders that weren't looked into at the start. What turns up in them later may have been there all along.
        var leftOut: Set<String> = []

        var copies: Set<Int> {
            Set(seen.values.compactMap(\.copy)).union(earlier.values.compactMap { $0.file?.copy })
                .union((round ?? [:]).values.compactMap { $0.file?.copy }).union((asked ?? [:]).values.compactMap { $0.file?.copy })
        }

        /// Before `seen` changes for a file, so that the round still knows how it was.
        mutating func holdRound(_ path: String) {
            if round != nil, round?[path] == nil { round?[path] = Earlier(file: seen[path]) }
        }

        func wasLeftOut(_ path: String) -> Bool {
            guard !leftOut.isEmpty else { return false }
            var folder = path
            while true {
                if leftOut.contains(folder) { return true }
                guard let slash = folder.lastIndex(of: "/") else { return false }
                folder = String(folder[..<slash])
            }
        }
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
        try reading {
            let real = PathTools.realPath(root) ?? root, home = PathTools.realPath(home) ?? home
            if real == "/" || real == home || home.hasPrefix(real + "/") || real == "/Volumes" { throw Problem.tooWide }
            guard let stamp = Stamp(root, followingLink: true), stamp.isFolder else { throw Problem.unreadable }
            if Disk.isMountPoint(real, stamp) { throw Problem.tooWide }
            try? FileManager.default.createDirectory(atPath: folder + "/files", withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            guard let own = Stamp(folder), let support = PathTools.realPath(folder).flatMap(PathTools.parent).flatMap(PathTools.parent) else { throw Problem.diskFull }
            // Copies of the copies would show as new files, and putting those back would lose everything kept.
            let inner = support.lowercased() + "/", outer = real.lowercased() + "/"
            if inner.hasPrefix(outer) || outer.hasPrefix(inner) { throw Problem.tooWide }
            guard own.device == stamp.device else { throw Problem.otherDisk }
            guard let found = scan(isCancelled) else { throw isCancelled() ? Problem.cancelled : Problem.unreadable }
            if found.isCut { throw Problem.tooMany(limit) }
            var new = List(), done = 0
            new.leftOut = found.leftOut
            for (path, mark) in found.files {
                if isCancelled() { throw Problem.cancelled }
                new.seen[path] = try keepNow(path, mark, &new.next)
                done += 1
                if done % 200 == 0 { progress(done, found.files.count) }
            }
            try save(new)
        }
    }

    // MARK: Looking

    /// What differs from what was seen. Nil when the folder or the copies can't be read, or when cancelled.
    public func look(isCancelled: () -> Bool = { false }) -> Look? {
        reading {
            guard var list = loaded(), let found = scan(isCancelled) else { return nil }
            var isTidier = followCase(&list, found)
            var look = Look(isCut: found.isCut, lastMarked: list.earlier.count)
            for (path, mark) in found.files {
                guard let file = list.seen[path] else {
                    if list.wasLeftOut(path) {
                        // Seen for the first time, and nobody can say since when it is there.
                        if isCancelled() { return nil }
                        list.seen[path] = (try? keep(path, mark, &list.next)) ?? File(mark: mark, copy: nil)
                        isTidier = true
                        continue
                    }
                    look.changes.append(change(path, .added, nil, mark))
                    continue
                }
                if file.mark == mark { continue }
                if isCancelled() { return nil }
                if mark.hasSameDate(as: file.mark), file.copy == nil || Stamp(Disk.join(root, path))?.isElsewhere == true {
                    // Fetched from iCloud or gone back there, or only its permissions changed. If it can be copied by now, it is.
                    list.seen[path] = file.copy == nil ? (try? keep(path, mark, &list.next)) ?? File(mark: mark, copy: nil) : File(mark: mark, copy: file.copy)
                    isTidier = true
                    continue
                }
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
                if isFileGone(path) { look.changes.append(change(path, .deleted, file.copy, nil)) }
            }
            if !found.isCut, !list.leftOut.isEmpty {
                let still = found.leftOut.filter(list.wasLeftOut)
                let new = still.union(list.leftOut.filter { !found.read.contains($0) && !isGone($0) })
                if new != list.leftOut { list.leftOut = new; isTidier = true }
            }
            look.changes.sort { ($0.section, $0.path) < ($1.section, $1.path) }
            if lookAtRound(&list, found, &look) { isTidier = true }
            if isTidier { try? save(list) }
            return look
        }
    }

    /// Only files that differ from `seen` in some way need another look here. Returns whether the list learned something.
    private func lookAtRound(_ list: inout List, _ found: Scan, _ look: inout Look) -> Bool {
        var isTidier = false
        func compare(_ path: String, _ file: inout File?) -> ChangedFile? {
            guard let mark = found.files[path] else {
                guard let file, isFileGone(path) else { return nil }
                return change(path, .deleted, file.copy, nil, .sinceRound)
            }
            guard let known = file else { return change(path, .added, nil, mark, .sinceRound) }
            if known.mark == mark || (mark.hasSameDate(as: known.mark) && (known.copy == nil || Stamp(Disk.join(root, path))?.isElsewhere == true)) { return nil }
            if isSame(path, mark, known) { file?.mark = mark; isTidier = true; return nil }
            return change(path, .modified, known.copy, mark, .sinceRound)
        }
        if var round = list.round {
            var changes = look.changes.filter { round[$0.path] == nil }.map { ChangedFile(path: $0.path, original: nil, kind: $0.kind, section: .sinceRound, kept: $0.kept) }
            for path in round.keys { if let change = compare(path, &round[path]!.file) { changes.append(change) } }
            list.round = round
            look.round = changes.sorted { $0.path < $1.path }
        }
        for id in (list.asked ?? [:]).keys {
            guard var asked = list.asked?[id], let known = UUID(uuidString: id) else { continue }
            look.asked[known] = compare(asked.path, &asked.file).map(Asked.changed) ?? .same
            list.asked?[id] = asked
        }
        return isTidier
    }

    private func change(_ path: String, _ kind: ChangeKind, _ copy: Int?, _ now: FileMark?, _ section: ChangeSection? = nil) -> ChangedFile {
        let section: ChangeSection = section ?? (kind == .added ? .newSince : kind == .deleted ? .goneSince : .changedSince)
        return ChangedFile(path: path, original: nil, kind: kind, section: section, kept: KeptState(copy: copy.map(place), now: now))
    }

    private func isGone(_ path: String) -> Bool {
        var info = stat()
        return lstat(Disk.join(root, path), &info) != 0 && (errno == ENOENT || errno == ENOTDIR)
    }

    /// Also when a folder has taken its place.
    private func isFileGone(_ path: String) -> Bool {
        if isGone(path) { return true }
        var info = stat()
        return lstat(Disk.join(root, path), &info) == 0 && FileMark(info) == nil
    }

    /// Most disks don't tell `a.txt` from `A.txt`. A file whose name, or whose folder's name, only changed that way is the same one,
    /// and goes on under its new name. Otherwise it would show as new, and putting that back would take away the only file.
    private func followCase(_ list: inout List, _ found: Scan) -> Bool {
        var candidates: [UInt64: [String]]?, isChanged = false
        let known = Set(list.seen.keys).union((list.round ?? [:]).filter { $0.value.file != nil }.keys).union((list.asked ?? [:]).values.map(\.path))
        for old in known where found.files[old] == nil {
            guard let mark = FileMark(at: Disk.join(root, old)) else { continue }
            if candidates == nil {
                candidates = [:]
                for (path, mark) in found.files where !known.contains(path) { candidates![mark.inode, default: []].append(path) }
            }
            guard let new = candidates?[mark.inode]?.first(where: { $0.compare(old, options: .caseInsensitive) == .orderedSame }) else { continue }
            if let file = list.seen.removeValue(forKey: old) { list.seen[new] = file }
            if let earlier = list.round?.removeValue(forKey: old) { list.round?[new] = earlier }
            for (id, asked) in list.asked ?? [:] where asked.path == old { list.asked?[id]?.path = new }
            if list.earlier[new] == nil, let earlier = list.earlier.removeValue(forKey: old) { list.earlier[new] = earlier }
            isChanged = true
        }
        return isChanged
    }

    /// One at a time, and without fetching anything from iCloud.
    private func reading<T>(_ work: () throws -> T) rethrows -> T { try lock.withLock { try Disk.withoutDownloads(work) } }

    private func isSame(_ path: String, _ mark: FileMark, _ file: File) -> Bool {
        guard let copy = file.copy, mark.isLink == file.mark.isLink, mark.size == file.mark.size else { return false }
        let path = Disk.join(root, path)
        if mark.isLink { return (try? FileManager.default.destinationOfSymbolicLink(atPath: path)) == (try? FileManager.default.destinationOfSymbolicLink(atPath: place(copy))) }
        return Self.haveSameContents(path, place(copy)) && FileMark(at: path) == mark
    }

    /// Nothing may be fetched meanwhile: `reading` sees to it.
    static func haveSameContents(_ a: String, _ b: String) -> Bool {
        let files = [a, b].map { (path: String) in open(path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC) }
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

    // MARK: Seen

    /// Takes these as seen, in the state in which they were found. What changed again since then stays in the list.
    /// Returns how many were taken, or nil when nothing could be saved.
    public func markSeen(_ changes: [ChangedFile]) -> Int? {
        reading {
            guard let old = loaded() else { return nil }
            var new = old
            new.earlier = [:]
            for change in changes {
                guard let kept = change.kept, new.earlier[change.path] == nil else { continue }
                if let mark = kept.now {
                    guard let file = try? keep(change.path, mark, &new.next) else { continue }
                    new.holdRound(change.path)
                    new.seen[change.path] = file
                } else {
                    guard isFileGone(change.path) else { continue }
                    new.holdRound(change.path)
                    new.seen[change.path] = nil
                }
                new.earlier[change.path] = Earlier(file: old.seen[change.path])
            }
            guard !new.earlier.isEmpty else { return 0 }
            do { try save(new) } catch {
                // The list still says what it said, so these copies are nobody's.
                clear(new, for: old)
                return nil
            }
            // The copies from before this mark stay until the next one, to take it back.
            clear(old, for: new)
            return new.earlier.count
        }
    }

    /// As it was before the last mark.
    public func takeBackMark() -> Bool {
        reading {
            guard let old = loaded(), !old.earlier.isEmpty else { return false }
            var new = old
            new.earlier = [:]
            for (path, earlier) in old.earlier { new.holdRound(path); new.seen[path] = earlier.file }
            guard (try? save(new)) != nil else { return false }
            clear(old, for: new)
            return true
        }
    }

    // MARK: Rounds

    /// Notes how everything is at this moment, beside what was seen, which stays as it is. Only what differs from that is copied.
    /// - Parameter asked: the files that comments are about, by the id of each comment.
    public func beginRound(_ asked: [UUID: String]) -> Bool {
        reading {
            guard let old = loaded(), let found = scan({ false }) else { return false }
            var new = old, round: [String: Earlier] = [:]
            _ = followCase(&new, found)
            do {
                for (path, mark) in found.files {
                    if let file = new.seen[path] {
                        if file.mark == mark { continue }
                        if isSame(path, mark, file) { new.seen[path]?.mark = mark; continue }
                    } else if new.wasLeftOut(path) { continue } // The next look takes it into `seen`.
                    // Unchanged since the round before, whose copy will do.
                    if let before = new.round?[path]?.file, before.mark == mark { round[path] = Earlier(file: before); continue }
                    round[path] = Earlier(file: try keepNow(path, mark, &new.next))
                }
                for path in new.seen.keys where found.files[path] == nil && isFileGone(path) { round[path] = Earlier(file: nil) }
                new.round = round
                var files = new.asked ?? [:]
                for (id, path) in asked {
                    let file = (round[path] ?? Earlier(file: new.seen[path])).file
                    // One that is there, but among those that FXer leaves out. Better to know nothing about it than to say it never changes.
                    files[id.uuidString] = file == nil && !isFileGone(path) ? nil : AskedFile(path: path, file: file)
                }
                new.asked = files
                try save(new)
            } catch {
                new.round = round
                clear(new, for: old)
                return false
            }
            clear(old, for: new)
            return true
        }
    }

    /// Somebody settled a comment that shows how these files changed, so the round goes on from how they are now. Otherwise they would show up as changed without a comment.
    public func settle(_ paths: Set<String>) -> Bool {
        reading {
            guard let old = loaded(), old.round != nil else { return false }
            var new = old
            do {
                for path in paths {
                    if let mark = FileMark(at: Disk.join(root, path)) { new.round?[path] = Earlier(file: try keepNow(path, mark, &new.next)) } else if isFileGone(path) { new.round?[path] = Earlier(file: nil) }
                }
                try save(new)
            } catch {
                clear(new, for: old)
                return false
            }
            clear(old, for: new)
            return true
        }
    }

    /// These comments are settled or gone.
    /// - Parameter ends: whether the round is over, too.
    public func forget(asked ids: Set<UUID>, ends: Bool) {
        reading {
            guard let old = loaded() else { return }
            var new = old
            for id in ids { new.asked?[id.uuidString] = nil }
            if ends { new.round = nil }
            guard (try? save(new)) != nil else { return }
            clear(old, for: new)
        }
    }

    /// One that changes at this moment gets another chance. After that it is known without a copy:
    /// it was here, so it must never show as new. Nil when it is gone.
    private func keepNow(_ path: String, _ mark: FileMark, _ next: inout Int) throws -> File? {
        var last: File?
        for mark in [mark, nil, nil] {
            guard let mark = mark ?? FileMark(at: Disk.join(root, path)) else { return nil }
            if let file = try keep(path, mark, &next) { return file }
            last = File(mark: mark, copy: nil)
        }
        return last
    }

    // MARK: Files

    private struct Scan {
        var files: [String: FileMark] = [:]
        /// Folders that were looked into, and those that were not.
        var read: Set<String> = [], leftOut: Set<String> = []
        var isCut = false
    }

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
                    found.leftOut.insert(relative)
                    continue
                }
                if !relative.isEmpty, names.contains(".git"), Worktree.isOne(folder) { found.leftOut.insert(relative); continue }
                found.read.insert(relative)
                let isProject = TreeWalker.isProject(names)
                for name in names where name != ".DS_Store" && !name.hasPrefix(Disk.temporaryPrefix) {
                    let path = relative.isEmpty ? name : relative + "/" + name
                    var info = stat()
                    guard lstat(Disk.join(folder, name), &info) == 0 else { continue }
                    if info.st_mode & S_IFMT == S_IFDIR {
                        if info.st_dev == disk, !TreeWalker.isMade(name, inProject: isProject) { next.append(path) } else { found.leftOut.insert(path) }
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
        if mark.size > Self.sizeLimit || Stamp(source)?.isElsewhere == true { return File(mark: mark, copy: nil) }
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

    /// Deletes the copies that only `one` knows. Several places of a list can share a copy.
    private func clear(_ one: List, for other: List) {
        for copy in one.copies.subtracting(other.copies) { remove(copy) }
    }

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
        let known = found.copies
        for group in (try? Disk.children(of: folder + "/files")) ?? [] {
            for name in (try? Disk.children(of: folder + "/files/" + group)) ?? [] {
                if let copy = Int(name), !known.contains(copy) { remove(copy) }
            }
        }
        list = found
        return found
    }
}
