import Foundation

/// The comments on each project, in a file that `fxer review` reads. A file, for the same reason as `SharedSelection`, and only while FXer is open.
///
/// Four lines come first: the format, FXer's process, this start of the Mac, and the folder for requests. Then for each project a line with `=` and its
/// folder, one with `new` or `given`, and the message, each of its lines after a `|`.
///
/// The script can't tell FXer that somebody read them, so it leaves a request, which is a file with the project's folder in it. FXer takes it, notes how all files are, and
/// only then writes `given`. That folder is a temporary one, because agents that may write nowhere else can still write there.
public struct SharedComments: Sendable {
    public struct Entry: Equatable, Sendable {
        public let root: String
        public let isNew: Bool
        public let message: String

        public init(root: String, isNew: Bool, message: String) { (self.root, self.isNew, self.message) = (root, isNew, message) }
    }

    static let format = "fxer comments 1"
    public let path: String
    public let requests: String

    /// - Parameter folder: FXer's own in Application Support. The script knows it, too.
    public init(in folder: String, requests: String) { (path, self.requests) = (Disk.join(folder, "comments"), requests) }

    /// Blocking.
    public func write(_ entries: [Entry], process: Int32 = getpid(), session: String = UndoStore.bootSession) {
        var lines = [Self.format, String(process), session, requests]
        for entry in entries {
            // As the script sees it, which goes by the real folder.
            lines += ["=" + SharedSelection.line(PathTools.realPath(entry.root) ?? entry.root), entry.isNew ? "new" : "given"]
            lines += entry.message.split(separator: "\n", omittingEmptySubsequences: false).map { "|" + $0 }
        }
        Disk.writeOwn(Data((lines.joined(separator: "\n") + "\n").utf8), to: path)
    }

    /// Blocking.
    public func remove() { unlink(path) }

    /// The script waits a little longer for somebody to take its request. An older one has nobody behind it who would hear the answer.
    static let patience = 3.0

    /// Blocking. macOS tidies up temporary folders, so it can be gone. True when it was made anew.
    public func makeFolder() -> Bool { mkdir(requests, 0o700) == 0 }

    /// Blocking. The folders that somebody wants the comments of. Other programs can write there, too. So these are only compared with the folders that have comments,
    /// links are never followed, neither in place of a request nor of the whole folder, and a request counts only while the script that left it still runs.
    public func takeRequests() -> [String] {
        let folder = open(requests, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard folder >= 0 else { return [] }
        defer { close(folder) }
        var info = stat()
        guard fstat(folder, &info) == 0, info.st_uid == getuid() else { return [] }
        return ((try? Disk.children(of: requests)) ?? []).compactMap { name in
            // The script names it after its process.
            guard let process = pid_t(name), process > 0, String(process) == name else { return nil }
            let file = openat(folder, name, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
            let handle = file < 0 ? nil : FileHandle(fileDescriptor: file, closeOnDealloc: true)
            // Always by the folder that was looked at above, whatever is at its path by now. A link goes, not what it leads to.
            guard unlinkat(folder, name, 0) == 0, let handle, fstat(file, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_uid == getuid(), info.st_size < 10_000,
                  abs(Date().timeIntervalSince1970 - Double(info.st_mtimespec.tv_sec) - Double(info.st_mtimespec.tv_nsec) / 1e9) < Self.patience,
                  kill(process, 0) == 0 || errno == EPERM,
                  let data = try? handle.read(upToCount: 10_000) else { return nil }
            return String(decoding: data, as: UTF8.self).split(separator: "\n").first.map(String.init)
        }
    }
}

/// Rings when something comes into a folder or leaves it, at once.
public final class FolderBell: @unchecked Sendable {
    private let source: any DispatchSourceFileSystemObject

    /// Nil when the folder isn't there.
    public init?(_ path: String, onRing: @escaping @Sendable () -> Void) {
        let folder = open(path, O_EVTONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard folder >= 0 else { return nil }
        source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: folder, eventMask: .write, queue: .global(qos: .userInitiated))
        source.setEventHandler { onRing() }
        source.setCancelHandler { close(folder) }
        source.resume()
    }

    deinit { source.cancel() }
}
