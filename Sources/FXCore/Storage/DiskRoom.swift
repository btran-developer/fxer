import Foundation

/// How full a disk is.
public struct DiskRoom: Sendable, Equatable {
    public let capacity: Int64
    public let used: Int64
    /// Without what macOS could still clear away by itself, so Finder may say more.
    public let free: Int64

    public init(capacity: Int64, used: Int64, free: Int64) {
        self.capacity = capacity
        self.used = used
        self.free = free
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
        return DiskRoom(capacity: capacity, used: max(0, used), free: free)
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
