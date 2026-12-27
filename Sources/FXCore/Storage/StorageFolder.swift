import Foundation

/// One folder read with `getattrlistbulk`: names and sizes in a few calls, without asking for each file.
/// Keeps its room from one folder to the next.
struct StorageFolder {
    struct Entry {
        fileprivate(set) var name: Range<Int> = 0..<0
        fileprivate(set) var isFolder = false
        /// A disk begins here, or macOS would mount one if somebody looked.
        fileprivate(set) var isMount = false
        /// A folder whose contents are only in iCloud.
        fileprivate(set) var isElsewhere = false
        fileprivate(set) var isUnreadable = false
        fileprivate(set) var id: UInt64 = 0
        fileprivate(set) var links: UInt32 = 1
        /// Room on the disk, not the length.
        fileprivate(set) var size: Int64 = 0
    }

    private(set) var entries: [Entry] = []
    private(set) var disk: Int32 = 0
    /// Reading ended with an error, so there may be more.
    private(set) var isIncomplete = false
    private var names: [UInt8] = []
    private var buffer = [UInt64](repeating: 0, count: 32_768)

    func bytes(of entry: Entry) -> ArraySlice<UInt8> { names[entry.name] }
    func name(of entry: Entry) -> String { String(decoding: names[entry.name], as: UTF8.self) }

    /// Returns the error that kept it from being opened, or 0. `onDisk` is the disk to stay on, if one is known.
    mutating func read(_ path: String, onDisk: Int32?, isCancelled: () -> Bool) -> Int32 {
        entries.removeAll(keepingCapacity: true)
        names.removeAll(keepingCapacity: true)
        isIncomplete = false
        let fd = Self.open(path)
        guard fd >= 0 else { return errno }
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0 else { return errno }
        disk = info.st_dev
        if let onDisk, disk != onDisk { return 0 }

        var wanted = attrlist()
        wanted.bitmapcount = u_short(ATTR_BIT_MAP_COUNT)
        let common = [Int64(ATTR_CMN_NAME), Int64(ATTR_CMN_OBJTYPE), Int64(ATTR_CMN_FLAGS), Int64(ATTR_CMN_FILEID)].reduce(0) { $0 | attrgroup_t($1) }
        wanted.commonattr = attrgroup_t(ATTR_CMN_RETURNED_ATTRS) | attrgroup_t(ATTR_CMN_ERROR) | common
        wanted.dirattr = attrgroup_t(ATTR_DIR_MOUNTSTATUS)
        wanted.fileattr = attrgroup_t(ATTR_FILE_LINKCOUNT) | attrgroup_t(ATTR_FILE_ALLOCSIZE)
        while !isCancelled() {
            let count = buffer.withUnsafeMutableBytes { getattrlistbulk(fd, &wanted, $0.baseAddress!, $0.count, 0) }
            if count == 0 { break }
            if count < 0 {
                if errno == EINTR { continue }
                if entries.isEmpty { return errno }
                isIncomplete = true
                break
            }
            buffer.withUnsafeBytes { bytes in
                var at = 0
                for _ in 0..<count {
                    entries.append(Self.entry(UnsafeRawBufferPointer(rebasing: bytes[at...]), &names))
                    at += Int(bytes.loadUnaligned(fromByteOffset: at, as: UInt32.self))
                }
            }
        }
        return 0
    }

    /// The attributes come in a fixed order, and only those that the disk knows.
    private static func entry(_ bytes: UnsafeRawBufferPointer, _ names: inout [UInt8]) -> Entry {
        var entry = Entry(), at = 4
        func take<T: BitwiseCopyable>(_: T.Type) -> T {
            defer { at += MemoryLayout<T>.size }
            return bytes.loadUnaligned(fromByteOffset: at, as: T.self)
        }
        let has = take(attribute_set_t.self)
        if has.commonattr & attrgroup_t(ATTR_CMN_ERROR) != 0 { entry.isUnreadable = take(UInt32.self) != 0 }
        if has.commonattr & attrgroup_t(ATTR_CMN_NAME) != 0 {
            let start = at, reference = take(attrreference_t.self), first = names.count
            // Its length includes the zero at the end.
            names.append(contentsOf: bytes[(start + Int(reference.attr_dataoffset))...].prefix(max(0, Int(reference.attr_length) - 1)))
            entry.name = first..<names.count
        }
        if has.commonattr & attrgroup_t(ATTR_CMN_OBJTYPE) != 0 { entry.isFolder = take(fsobj_type_t.self) == VDIR.rawValue }
        if has.commonattr & attrgroup_t(ATTR_CMN_FLAGS) != 0 { entry.isElsewhere = take(UInt32.self) & UInt32(SF_DATALESS) != 0 && entry.isFolder }
        if has.commonattr & attrgroup_t(ATTR_CMN_FILEID) != 0 { entry.id = take(UInt64.self) }
        if has.dirattr & attrgroup_t(ATTR_DIR_MOUNTSTATUS) != 0 { entry.isMount = take(UInt32.self) & UInt32(DIR_MNTSTATUS_MNTPOINT | DIR_MNTSTATUS_TRIGGER) != 0 }
        if has.fileattr & attrgroup_t(ATTR_FILE_LINKCOUNT) != 0 { entry.links = take(UInt32.self) }
        if has.fileattr & attrgroup_t(ATTR_FILE_ALLOCSIZE) != 0 { entry.size = take(off_t.self) }
        return entry
    }

    /// Never through a link that took the folder's place. macOS takes no path beyond 1,024 bytes at once, so longer ones are walked in pieces.
    private static func open(_ path: String) -> Int32 {
        let flags = O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK
        if path.utf8.count < Int(PATH_MAX) { return Darwin.open(path, flags) }
        var current: Int32 = -1, piece: [UInt8] = []
        func step() -> Bool {
            let next = piece.withUnsafeBufferPointer { openat(current < 0 ? AT_FDCWD : current, String(decoding: $0, as: UTF8.self), flags) }, code = errno
            if current >= 0 { close(current) }
            current = next
            piece = []
            errno = code
            return next >= 0
        }
        for part in path.utf8.split(separator: UInt8(ascii: "/")) {
            if piece.count + part.count > 900, !step() { return -1 }
            if current < 0 || !piece.isEmpty { piece.append(UInt8(ascii: "/")) }
            piece += part
        }
        return piece.isEmpty || step() ? current : -1
    }
}
