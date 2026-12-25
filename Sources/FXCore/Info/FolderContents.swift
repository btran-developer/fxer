import Foundation

/// How much is in a folder, counted item by item.
public struct FolderContents: Sendable, Equatable {
    /// Everything below, not the folder itself. Finder's own `.DS_Store` files don't count as items.
    public private(set) var items = 0
    public private(set) var folders = 0
    public private(set) var size: Int64 = 0
    public private(set) var sizeOnDisk: Int64 = 0
    /// Folders nobody let us look into. The numbers are too small by what is in there.
    public private(set) var unreadable = 0

    /// Counts in the background, saying how far it is now and then. Cancelling the task stops it.
    ///
    /// Links are not followed, other disks are not entered, a file with several names counts once, and nothing is fetched from iCloud.
    public static func measure(_ path: String, progress: @escaping @Sendable (FolderContents) -> Void = { _ in }) async throws -> FolderContents {
        try await FolderReader.run { try count(path, isCancelled: $0, progress: progress) }
    }

    /// Blocking.
    static func count(_ path: String, isCancelled: () -> Bool = { false }, progress: (FolderContents) -> Void = { _ in }) throws -> FolderContents {
        try Disk.withoutDownloads {
            guard let name = strdup(path) else { throw ListingError(errno: ENOMEM) }
            defer { free(name) }
            var paths: [UnsafeMutablePointer<CChar>?] = [name, nil]
            guard let walk = fts_open(&paths, FTS_PHYSICAL | FTS_XDEV | FTS_NOCHDIR, nil) else { throw ListingError(errno: errno) }
            defer { fts_close(walk) }
            var result = FolderContents(), seen: Set<UInt64> = [], last = ContinuousClock.now, steps = 0
            while let entry = fts_read(walk) {
                steps += 1
                if steps % 256 == 0 {
                    if isCancelled() { throw CancellationError() }
                    if ContinuousClock.now - last > .milliseconds(150) { last = .now; progress(result) }
                }
                let level = entry.pointee.fts_level, kind = Int32(entry.pointee.fts_info)
                if kind == FTS_DP { continue }
                if kind == FTS_DNR || kind == FTS_ERR || kind == FTS_NS {
                    if level == 0 { throw ListingError(errno: entry.pointee.fts_errno) }
                    result.unreadable += 1
                    continue
                }
                guard let info = entry.pointee.fts_statp?.pointee else { continue }
                if kind == FTS_D {
                    if level > 0 { result.items += 1; result.folders += 1 }
                    continue
                }
                if info.st_nlink > 1, !seen.insert(UInt64(info.st_ino)).inserted { result.items += 1; continue }
                result.size += Int64(info.st_size)
                result.sizeOnDisk += Int64(info.st_blocks) * 512
                if strcmp(entry.pointee.fts_accpath + (strlen(entry.pointee.fts_accpath) - Int(entry.pointee.fts_namelen)), ".DS_Store") != 0 { result.items += 1 }
            }
            return result
        }
    }
}
