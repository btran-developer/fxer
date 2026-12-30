import Foundation
import Synchronization

public enum ListingError: Error, Equatable, Sendable {
    case notFound
    case notAFolder
    /// `byPrivacySettings` is true when macOS itself refused, not the file permissions.
    case noPermission(byPrivacySettings: Bool)
    case other(code: Int32)

    init(errno code: Int32) {
        switch code {
        case ENOENT: self = .notFound
        case ENOTDIR: self = .notAFolder
        case EACCES: self = .noPermission(byPrivacySettings: false)
        case EPERM: self = .noPermission(byPrivacySettings: true)
        default: self = .other(code: code)
        }
    }

    public var systemMessage: String {
        if case .other(let code) = self { String(cString: strerror(code)) } else { "" }
    }
}

public enum FolderReader {
    private static let queue = DispatchQueue(label: "dev.btran.fxer.reader", qos: .userInitiated, attributes: .concurrent)

    /// Reads and sorts a folder on a background queue, hidden items included.
    ///
    /// Cancelling returns at once, even when the disk (say, a lost network
    /// volume) never answers; the abandoned read stops at its next step.
    public static func load(_ path: String, order: ItemOrder) async throws -> [FileItem] {
        try await run { stop in
            try order.sorted(read(path, isCancelled: stop))
        }
    }

    public static func sort(_ items: [FileItem], order: ItemOrder) async throws -> [FileItem] {
        try await run { _ in order.sorted(items) }
    }

    /// The blocking read. Throws `ListingError` or `CancellationError`.
    public static func read(_ path: String, isCancelled: () -> Bool = { false }) throws -> [FileItem] {
        let fd = open(path, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
        guard fd >= 0 else { throw ListingError(errno: errno) }
        guard let dir = fdopendir(fd) else {
            let code = errno
            close(fd)
            throw ListingError(errno: code)
        }
        defer { closedir(dir) }

        let prefix = path.hasSuffix("/") ? path : path + "/"
        let nameOffset = MemoryLayout<dirent>.offset(of: \.d_name)!
        var items: [FileItem] = []
        var count = 0
        while true {
            errno = 0
            guard let entry = readdir(dir) else {
                if errno != 0 { throw ListingError(errno: errno) }
                break
            }
            count += 1
            if count % 128 == 0, isCancelled() { throw CancellationError() }

            // Read the name in place: a dirent is shorter than its declared size.
            let cName = (UnsafeRawPointer(entry) + nameOffset).assumingMemoryBound(to: CChar.self)
            let name = String(cString: cName)
            if name == "." || name == ".." { continue }
            var info = stat()
            // It can vanish between the two calls. Then it is simply not there any more.
            guard fstatat(fd, cName, &info, AT_SYMLINK_NOFOLLOW) == 0 else { continue }
            items.append(makeItem(name: name, path: prefix + name, info: info, folder: fd, cName: cName))
        }
        if isCancelled() { throw CancellationError() }
        return items
    }

    /// One row for a path found some other way, or nil when it is gone.
    public static func item(at path: String) -> FileItem? {
        var info = stat()
        guard lstat(path, &info) == 0 else { return nil }
        return path.withCString { makeItem(name: PathTools.name(of: path), path: path, info: info, folder: AT_FDCWD, cName: $0) }
    }

    /// Blocking. A name from a repository, which anybody can have written, never leads out of the folder.
    public static func isThere(_ path: String, in root: String) -> Bool {
        !path.hasPrefix("/") && !path.split(separator: "/", omittingEmptySubsequences: false).contains { $0 == ".." || $0 == "." || $0.isEmpty } && Disk.exists(Disk.join(root, path))
    }

    private static func makeItem(
        name: String, path: String, info: stat, folder: Int32, cName: UnsafePointer<CChar>
    ) -> FileItem {
        let ext = FileKind.fileExtension(of: name)
        var type = info.st_mode & S_IFMT
        var link = FileItem.Link.none
        var size = Int64(info.st_size)
        var mode = info.st_mode

        if type == S_IFLNK {
            var buffer = [UInt8](repeating: 0, count: Int(PATH_MAX))
            let length = buffer.withUnsafeMutableBytes {
                readlinkat(folder, cName, $0.baseAddress!.assumingMemoryBound(to: CChar.self), $0.count)
            }
            let target = String(decoding: buffer.prefix(max(0, length)), as: UTF8.self)
            var pointee = stat()
            if fstatat(folder, cName, &pointee, 0) == 0 {
                link = .valid(target: target)
                type = pointee.st_mode & S_IFMT
                mode = pointee.st_mode
                size = Int64(pointee.st_size)
            } else {
                link = .broken(target: target)
            }
        }
        let isBroken = if case .broken = link { true } else { false }

        let isDirectory = type == S_IFDIR
        // Only a directory with an extension can be a package, so only those pay for the question.
        let isPackage = isDirectory && !ext.isEmpty && isPackage(path, resolvingLink: link != .none)
        let isExecutable = type == S_IFREG && mode & 0o111 != 0

        let kind = switch (link, isDirectory, isPackage) {
        case (.broken, _, _): "Broken link"
        case (.valid, true, false): "Link to folder"
        case (.valid, _, _): "Link to file"
        case (.none, true, true): FileKind.describePackage(extension: ext)
        case (.none, true, false): "Folder"
        case (.none, false, _): FileKind.describeFile(extension: ext, isExecutable: isExecutable)
        }

        let time = info.st_mtimespec
        return FileItem(
            path: path, name: name,
            isFolder: isDirectory && !isPackage,
            isPackage: isPackage,
            isHidden: name.utf8.first == UInt8(ascii: ".") || info.st_flags & UInt32(UF_HIDDEN) != 0,
            isExecutable: isExecutable,
            link: link,
            size: isDirectory || isBroken ? nil : size,
            modified: Date(timeIntervalSince1970: Double(time.tv_sec) + Double(time.tv_nsec) / 1e9),
            kind: kind
        )
    }

    static func isPackage(_ path: String, resolvingLink: Bool = false) -> Bool {
        let real = resolvingLink ? (PathTools.realPath(path) ?? path) : path
        let values = try? URL(filePath: real, directoryHint: .isDirectory).resourceValues(forKeys: [.isPackageKey])
        return values?.isPackage ?? false
    }

    // MARK: Running blocking work with prompt cancellation

    private final class Job<T: Sendable>: Sendable {
        private struct State {
            var continuation: CheckedContinuation<T, any Error>?
            var cancelled = false
        }
        private let state = Mutex(State())

        var isCancelled: Bool { state.withLock { $0.cancelled } }

        /// False when the job was cancelled before it began.
        func begin(_ continuation: CheckedContinuation<T, any Error>) -> Bool {
            state.withLock {
                if $0.cancelled { return false }
                $0.continuation = continuation
                return true
            }
        }

        func finish(_ result: Result<T, any Error>) { take()?.resume(with: result) }

        func cancel() {
            state.withLock { $0.cancelled = true }
            take()?.resume(throwing: CancellationError())
        }

        private func take() -> CheckedContinuation<T, any Error>? {
            state.withLock { state in
                defer { state.continuation = nil }
                return state.continuation
            }
        }
    }

    /// `queue` can be one that does only so much at a time.
    static func run<T: Sendable>(
        on limited: OperationQueue? = nil,
        _ work: @escaping @Sendable (_ isCancelled: () -> Bool) throws -> T
    ) async throws -> T {
        let job = Job<T>()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                guard job.begin(continuation) else {
                    continuation.resume(throwing: CancellationError())
                    return
                }
                let step: @Sendable () -> Void = {
                    // Nobody waits for it any more.
                    if job.isCancelled { return }
                    job.finish(Result { try work { job.isCancelled } })
                }
                if let limited { limited.addOperation(step) } else { queue.async(execute: step) }
            }
        } onCancel: {
            job.cancel()
        }
    }
}
