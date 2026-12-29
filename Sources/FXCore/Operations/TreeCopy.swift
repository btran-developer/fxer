import Foundation

/// Copies one item, with everything in it, to a temporary name beside its destination.
///
/// Until `commit` nobody sees it. Unless it is committed it is deleted again.
final class TreeCopy {
    private struct Entry { let relative: String; let stamp: Stamp }

    let source: String
    let temporary: String
    private let folder: String
    private let control: OperationControl
    private var entries: [Entry] = []
    private var isCommitted = false

    /// Makes the copy. On any error, or when cancelled, nothing is left behind.
    init(of source: String, in folder: String, control: OperationControl) throws {
        self.source = source
        self.folder = folder
        self.control = control
        temporary = Disk.temporaryPath(in: folder)
        do { try copy("") } catch {
            Disk.removeOwn(temporary)
            throw error
        }
    }

    func discard() { if !isCommitted { Disk.removeOwn(temporary) } }

    /// Gives a copied file other contents, before anybody sees it.
    func write(_ content: [UInt8]) throws {
        let file = open(temporary, O_WRONLY | O_TRUNC | O_NOFOLLOW | O_CLOEXEC)
        guard file >= 0 else { throw OperationError(errno: errno, path: source) }
        defer { close(file) }
        var done = 0
        while done < content.count {
            let count = content.withUnsafeBytes { Darwin.write(file, $0.baseAddress! + done, content.count - done) }
            if count < 0, errno == EINTR { continue }
            guard count > 0 else { throw OperationError(errno: errno, path: source) }
            done += count
        }
    }

    /// Gives the copy its real name, if that is free.
    func commit(to target: String) throws {
        try Disk.rename(temporary, to: target)
        isCommitted = true
        guard entries.first?.stamp.type != S_IFIFO else { return }
        // These two can forbid renaming, so the item itself gets them last.
        copyfile(source, target, nil, copyfile_flags_t(COPYFILE_ACL | COPYFILE_NOFOLLOW))
        // Only the lock: the other flags describe how this copy is stored, not how the original was.
        if let lock = entries.first.map({ $0.stamp.flags & Self.lockFlags }), lock != 0, let made = Stamp(target) {
            lchflags(target, made.flags | lock)
        }
    }

    private static let lockFlags = UInt32(UF_IMMUTABLE | UF_APPEND)

    private func original(_ relative: String) -> String { source + relative }
    private func copied(_ relative: String) -> String { temporary + relative }

    // MARK: Copying

    private func copy(_ relative: String) throws {
        try control.checkCancelled()
        let from = original(relative), to = copied(relative)
        guard let stamp = Stamp(from) else { throw OperationError.vanished(PathTools.name(of: from)) }
        entries.append(Entry(relative: relative, stamp: stamp))
        let isTop = relative.isEmpty

        switch stamp.type {
        case S_IFREG: try copyFile(from, to, stamp)
        case S_IFDIR:
            try checkMade(mkdir(to, 0o700))
            for name in try Disk.children(of: from) { try copy(relative + "/" + name) }
            // After the children: they would change the date, and a read-only folder would refuse them.
            try checkMade(copyfile(from, to, nil, copyfile_flags_t(COPYFILE_STAT | COPYFILE_XATTR | COPYFILE_NOFOLLOW)))
        case S_IFLNK:
            try checkMade(symlink(try Self.linkTarget(from), to))
            copyfile(from, to, nil, copyfile_flags_t(COPYFILE_STAT | COPYFILE_XATTR | COPYFILE_NOFOLLOW))
        case S_IFIFO:
            // Nothing more: copying its attributes would open the pipe and wait for a writer.
            return try checkMade(mkfifo(to, 0o600))
        default: throw OperationError.unsupported(PathTools.name(of: from))
        }

        copyCreationDate(from, to)
        if isTop {
            if let made = Stamp(to), made.flags & Self.lockFlags != 0 { lchflags(to, made.flags & ~Self.lockFlags) }
        } else {
            copyfile(from, to, nil, copyfile_flags_t(COPYFILE_ACL | COPYFILE_NOFOLLOW))
        }
    }

    /// Blames the destination folder: nobody knows the temporary name.
    private func checkMade(_ result: Int32) throws { try Disk.check(result, folder) }

    private func copyFile(_ from: String, _ to: String, _ stamp: Stamp) throws {
        control.update { $0.current = PathTools.name(of: from) }
        let before = control.progress.done
        // Instant and free on the same APFS disk.
        if clonefile(from, to, UInt32(CLONE_NOFOLLOW)) != 0 {
            unlink(to)
            guard let state = copyfile_state_alloc() else { throw OperationError.system(name: PathTools.name(of: from), code: ENOMEM) }
            defer { copyfile_state_free(state) }
            let context = CallbackContext(control: control, before: before)
            let callback: copyfile_callback_t = { what, stage, state, _, _, info in
                let code = errno
                guard let info else { return COPYFILE_QUIT }
                let context = Unmanaged<CallbackContext>.fromOpaque(info).takeUnretainedValue()
                // "Continue" after an error means "try again", which on a full disk is forever.
                if stage == COPYFILE_ERR { context.errorCode = code; return COPYFILE_QUIT }
                guard what == COPYFILE_COPY_DATA, stage == COPYFILE_PROGRESS else { return COPYFILE_CONTINUE }
                if context.control.isCancelled { return COPYFILE_QUIT }
                var copied: off_t = 0
                copyfile_state_get(state, UInt32(COPYFILE_STATE_COPIED), &copied)
                context.control.update { $0.done = context.before + Int64(copied) }
                return COPYFILE_CONTINUE
            }
            copyfile_state_set(state, UInt32(COPYFILE_STATE_STATUS_CB), unsafeBitCast(callback, to: UnsafeRawPointer.self))
            copyfile_state_set(state, UInt32(COPYFILE_STATE_STATUS_CTX), Unmanaged.passUnretained(context).toOpaque())
            let flags = COPYFILE_DATA | COPYFILE_STAT | COPYFILE_XATTR | COPYFILE_EXCL | COPYFILE_NOFOLLOW
            let result = withExtendedLifetime(context) { copyfile(from, to, state, copyfile_flags_t(flags)) }
            if result != 0 {
                let code = context.errorCode ?? errno
                try control.checkCancelled()
                // Blame the file that cannot be read, else the place that cannot be written.
                let isUnreadable = code == EACCES && access(from, R_OK) != 0
                throw OperationError(errno: code, path: isUnreadable || code == ENOENT ? from : folder)
            }
        }
        control.update { $0.done = before + stamp.size }
    }

    private final class CallbackContext {
        let control: OperationControl
        let before: Int64
        var errorCode: Int32?
        init(control: OperationControl, before: Int64) { self.control = control; self.before = before }
    }

    private func copyCreationDate(_ from: String, _ to: String) {
        var info = stat()
        guard lstat(from, &info) == 0 else { return }
        var list = attrlist()
        list.bitmapcount = u_short(ATTR_BIT_MAP_COUNT)
        list.commonattr = attrgroup_t(ATTR_CMN_CRTIME)
        var created = info.st_birthtimespec
        setattrlist(to, &list, &created, MemoryLayout<timespec>.size, UInt32(FSOPT_NOFOLLOW))
    }

    static func linkTarget(_ path: String) throws -> String {
        var buffer = [UInt8](repeating: 0, count: Int(PATH_MAX) + 1)
        let length = buffer.withUnsafeMutableBytes { readlink(path, $0.baseAddress!.assumingMemoryBound(to: CChar.self), Int(PATH_MAX)) }
        guard length >= 0 else { throw OperationError(errno: errno, path: path) }
        return String(decoding: buffer.prefix(length), as: UTF8.self)
    }

    // MARK: Moving across disks

    /// Compares the copy with the original, byte for byte, and makes sure it has reached the disk.
    func verify() throws {
        for entry in entries {
            try control.checkCancelled()
            let from = original(entry.relative), to = copied(entry.relative)
            let failure = OperationError.notVerified(PathTools.name(of: from))
            guard entry.stamp.isUnchanged(from: Stamp(from)), let made = Stamp(to), made.type == entry.stamp.type else { throw failure }
            switch entry.stamp.type {
            case S_IFREG:
                guard made.size == entry.stamp.size, try Self.sameBytes(from, to, control) else { throw failure }
            case S_IFLNK:
                guard try Self.linkTarget(from) == Self.linkTarget(to) else { throw failure }
            case S_IFDIR:
                guard try Disk.children(of: from) == Disk.children(of: to).filter({ !$0.hasPrefix("._") || Disk.exists(from + "/" + $0) })
                else { throw failure }
            default: break
            }
            guard Self.attributes(from).isSubset(of: Self.attributes(to)) else { throw failure }
        }
    }

    /// Tags, comments and the like. The system keeps a few of its own that never travel.
    private static func attributes(_ path: String) -> Set<String> {
        let length = listxattr(path, nil, 0, XATTR_NOFOLLOW)
        guard length > 0 else { return [] }
        var buffer = [CChar](repeating: 0, count: length)
        let used = listxattr(path, &buffer, length, XATTR_NOFOLLOW)
        guard used > 0 else { return [] }
        let names = buffer.prefix(used).split(separator: 0).map { String(decoding: $0.map(UInt8.init(bitPattern:)), as: UTF8.self) }
        let travelling = names.filter { !["com.apple.provenance", "com.apple.quarantine", "com.apple.lastuseddate#PS"].contains($0) }
        return Set(travelling.map { "\($0) \(getxattr(path, $0, nil, 0, 0, XATTR_NOFOLLOW))" })
    }

    private static func sameBytes(_ a: String, _ b: String, _ control: OperationControl) throws -> Bool {
        let first = open(a, O_RDONLY | O_NOFOLLOW), second = open(b, O_RDONLY | O_NOFOLLOW)
        defer { if first >= 0 { close(first) }; if second >= 0 { close(second) } }
        guard first >= 0, second >= 0 else { return false }
        // Write it out, then read what the disk has rather than what memory remembers.
        guard fsync(second) == 0 else { return false }
        _ = fcntl(second, F_NOCACHE, 1)
        let size = 1 << 20
        let x = UnsafeMutableRawPointer.allocate(byteCount: size, alignment: 16384)
        let y = UnsafeMutableRawPointer.allocate(byteCount: size, alignment: 16384)
        defer { x.deallocate(); y.deallocate() }
        func fill(_ fd: Int32, _ buffer: UnsafeMutableRawPointer) -> Int {
            var total = 0
            while total < size {
                let count = read(fd, buffer + total, size - total)
                if count < 0 { return -1 }
                if count == 0 { break }
                total += count
            }
            return total
        }
        while true {
            try control.checkCancelled()
            let count = fill(first, x)
            guard count >= 0, count == fill(second, y), memcmp(x, y, count) == 0 else { return false }
            if count < size { return true }
        }
    }

    /// True when nothing stands in the way of removing the original. Checked before anything is removed.
    static func canRemove(_ path: String) throws {
        guard let stamp = Stamp(path) else { throw OperationError.vanished(PathTools.name(of: path)) }
        // Emptying another disk is not what moving a folder means.
        if Disk.isMountPoint(path, stamp) { throw OperationError.isDisk(PathTools.name(of: path)) }
        if stamp.isLocked { throw OperationError.locked(PathTools.name(of: path)) }
        guard let parent = PathTools.parent(of: path), access(parent, W_OK) == 0 else {
            throw OperationError(errno: errno == EROFS ? EROFS : EACCES, path: path)
        }
        if stamp.isFolder {
            for name in try Disk.children(of: path) { try canRemove(Disk.join(path, name)) }
        }
    }

    /// Removes exactly what was copied, item by item. Anything new or changed stays.
    func removeOriginal() throws {
        var isComplete = true
        for entry in entries.reversed() {
            let path = original(entry.relative)
            guard let now = Stamp(path) else { continue }
            if entry.stamp.isFolder {
                // Fails, as it should, when something appeared inside meanwhile.
                if !now.isSameItem(as: entry.stamp) || rmdir(path) != 0 { isComplete = false }
            } else if !now.isUnchanged(from: entry.stamp) || unlink(path) != 0 {
                isComplete = false
            }
        }
        if !isComplete { throw OperationError.originalKept(PathTools.name(of: source)) }
    }
}
