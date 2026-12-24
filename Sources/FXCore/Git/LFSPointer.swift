import CryptoKit
import Foundation
import Synchronization

/// What git keeps in place of a large file: its size and checksum. Enough to tell whether the file changed, without running Git LFS.
struct LFSPointer: Equatable, Sendable {
    let checksum: String
    let size: Int64

    init?(_ text: String) {
        var checksum: String?, size: Int64?
        let lines = text.split(separator: "\n")
        guard lines.first == "version https://git-lfs.github.com/spec/v1" else { return nil }
        for line in lines.dropFirst() {
            if line.hasPrefix("oid sha256:") { checksum = String(line.dropFirst(11)) }
            if line.hasPrefix("size ") { size = Int64(line.dropFirst(5)) }
        }
        guard let checksum, checksum.count == 64, let size, size >= 0 else { return nil }
        self.checksum = checksum
        self.size = size
    }

    /// Reading a lot takes a while, so there is a limit for each look, and what was read is remembered.
    struct Budget { var bytes: Int64 = 1_000_000_000 }

    private struct Known { let stamp: Stamp; let changed: Int64; let checksum: String }
    private static let known = Mutex<[String: Known]>([:])

    /// Nil when that can't be said now.
    func matches(_ path: String, budget: inout Budget) -> Bool? {
        var info = stat()
        guard lstat(path, &info) == 0, info.st_mode & S_IFMT == S_IFREG, let stamp = Stamp(path) else { return nil }
        if stamp.size != size { return false }
        // Reading it would fetch it from iCloud.
        if info.st_flags & UInt32(SF_DATALESS) != 0 { return nil }
        let changed = Int64(info.st_ctimespec.tv_sec) * 1_000_000_000 + Int64(info.st_ctimespec.tv_nsec)
        if let known = Self.known.withLock({ $0[path] }), known.stamp == stamp, known.changed == changed { return known.checksum == checksum }
        guard size <= budget.bytes else { return nil }
        budget.bytes -= size
        guard let found = Self.checksum(of: path) else { return nil }
        Self.known.withLock {
            if $0.count > 5_000 { $0 = [:] }
            $0[path] = Known(stamp: stamp, changed: changed, checksum: found)
        }
        return found == checksum
    }

    private static func checksum(of path: String) -> String? {
        let fd = open(path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        var hash = SHA256()
        let size = 1 << 20, buffer = UnsafeMutableRawPointer.allocate(byteCount: size, alignment: 16)
        defer { buffer.deallocate() }
        while true {
            let count = read(fd, buffer, size)
            if count < 0 { return nil }
            if count == 0 { break }
            hash.update(bufferPointer: UnsafeRawBufferPointer(start: buffer, count: count))
        }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
