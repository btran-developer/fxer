import CryptoKit
import Foundation

/// The SHA-256 of a file, only when somebody asks: it reads all of it.
public enum Checksum {
    public enum Failure: Error, Equatable, Sendable {
        case notAFile, onlyInICloud, changedMeanwhile
        case unreadable(code: Int32)

        public var message: String {
            switch self {
            case .notAFile: "Only a file has a checksum."
            case .onlyInICloud: "This file is only in iCloud. Download it first."
            case .changedMeanwhile: "The file changed while it was read. Try again."
            case .unreadable(let code): "The file can’t be read: \(String(cString: strerror(code)))."
            }
        }
    }

    /// In small letters, as `shasum -a 256` writes it. `progress` is from 0 to 1. Cancelling the task stops it.
    public static func sha256(_ path: String, progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws -> String {
        try await FolderReader.run { try read(path, isCancelled: $0, progress: progress) }
    }

    private static func read(_ path: String, isCancelled: () -> Bool, progress: (Double) -> Void) throws -> String {
        guard let before = Stamp(path, followingLink: true) else { throw Failure.unreadable(code: ENOENT) }
        guard before.type == S_IFREG else { throw Failure.notAFile }
        if before.isElsewhere { throw Failure.onlyInICloud }
        return try Disk.withoutDownloads {
            let file = open(path, O_RDONLY | O_NONBLOCK | O_CLOEXEC)
            guard file >= 0 else { throw Failure.unreadable(code: errno) }
            defer { close(file) }
            // A large file should not push everything else out of memory.
            _ = fcntl(file, F_NOCACHE, 1)
            var hash = SHA256(), done: Int64 = 0
            let buffer = UnsafeMutableRawBufferPointer.allocate(byteCount: 1 << 20, alignment: 16384)
            defer { buffer.deallocate() }
            while true {
                if isCancelled() { throw CancellationError() }
                let count = Darwin.read(file, buffer.baseAddress, buffer.count)
                if count < 0 { throw Failure.unreadable(code: errno) }
                if count == 0 { break }
                hash.update(bufferPointer: UnsafeRawBufferPointer(rebasing: buffer[..<count]))
                done += Int64(count)
                if before.size > 0 { progress(min(1, Double(done) / Double(before.size))) }
            }
            guard before.isUnchanged(from: Stamp(path, followingLink: true)) else { throw Failure.changedMeanwhile }
            return hash.finalize().map { String(format: "%02x", $0) }.joined()
        }
    }
}
