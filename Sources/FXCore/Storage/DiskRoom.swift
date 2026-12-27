import Foundation

/// How full a disk is.
public struct DiskRoom: Sendable, Equatable {
    public let capacity: Int64
    public let used: Int64
    /// Without what macOS could still clear away by itself, so Finder may say more.
    public let free: Int64
    /// Of what is used, what macOS has on volumes of its own beside the startup disk: what it starts from, and memory it put on the disk.
    public let system: Int64

    public init(capacity: Int64, used: Int64, free: Int64, system: Int64 = 0) {
        self.capacity = capacity
        self.used = used
        self.free = free
        self.system = system
    }

    /// Nil when the path is a folder on a disk and not the disk itself. Blocking.
    public static func of(_ path: String) -> DiskRoom? {
        var info = statfs()
        guard statfs(path, &info) == 0 else { return nil }
        let mount = withUnsafeBytes(of: &info.f_mntonname) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        guard mount == path else { return nil }
        let block = Int64(info.f_bsize), capacity = Int64(clamping: info.f_blocks) * block, free = Int64(clamping: info.f_bfree) * block
        var used = capacity - free
        // Volumes share the room of their disk. The startup disk is several that belong together; any other shows only its own.
        if path != "/", let own = ownRoom(path), own < used { used = own }
        return DiskRoom(capacity: capacity, used: max(0, used), free: free, system: path == "/" ? systemRoom(info) : 0)
    }

    /// The volumes in `/System/Volumes` that share the room of the startup disk. Data is the disk that people know.
    private static func systemRoom(_ startup: statfs) -> Int64 {
        func text<T>(_ field: T) -> String { withUnsafeBytes(of: field) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) } }
        // `/dev/disk3` of `/dev/disk3s1s1`.
        func disk(_ info: statfs) -> Substring { text(info.f_mntfromname).dropFirst(5).drop { !$0.isNumber }.prefix { $0.isNumber } }
        var all = Array(repeating: startup, count: 64)
        let count = Int(getfsstat(&all, Int32(all.count * MemoryLayout<statfs>.stride), MNT_NOWAIT)), own = disk(startup)
        return all.prefix(max(0, count)).reduce(0) { sum, info in
            let path = text(info.f_mntonname)
            guard path.hasPrefix("/System/Volumes/"), path != "/System/Volumes/Data", disk(info) == own, let room = ownRoom(path) else { return sum }
            return sum + room
        }
    }

    private static func ownRoom(_ path: String) -> Int64? {
        var wanted = attrlist()
        wanted.bitmapcount = u_short(ATTR_BIT_MAP_COUNT)
        wanted.volattr = attrgroup_t(ATTR_VOL_INFO) | attrgroup_t(ATTR_VOL_SPACEUSED)
        var answer = [UInt32](repeating: 0, count: 8)
        guard getattrlist(path, &wanted, &answer, answer.count * 4, 0) == 0, answer[0] == 12 else { return nil }
        return answer.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 4, as: Int64.self) }
    }
}
