import Foundation

/// The comments on each project, in a file that `fxer review` reads. A file, for the same reason as `SharedSelection`, and only while FXer is open.
///
/// Four lines come first: the format, FXer's process, this start of the Mac, and the folder for requests. Then for each project a line with `=` and its
/// folder, one with `new`, `given` or `none`, one with the numbers of all comments that an agent has, and the message, each of its lines after a `|`.
///
/// The script can't tell FXer that somebody read them, so it leaves a request, which is a file with the project's folder in it. FXer takes it, notes how all files are, and
/// only then writes `given`. What an agent says about a comment comes the same way: `answer`, the number, and the words below. That folder is a temporary one, because agents that may write nowhere else can still write there.
public struct SharedComments: Sendable {
    public struct Entry: Equatable, Sendable {
        public let root: String
        public let isNew: Bool
        /// Empty when there is nothing to read, only comments that still wait.
        public let message: String
        public let waiting: [Int]

        public init(root: String, isNew: Bool, message: String, waiting: [Int] = []) { (self.root, self.isNew, self.message, self.waiting) = (root, isNew, message, waiting) }
    }

    /// What a script asks for: the comments on a folder, or that an agent's words are shown with one of them.
    public struct Request: Equatable, Sendable {
        public let root: String
        public let answer: Words?
        public struct Words: Equatable, Sendable {
            public let number: Int
            public let text: String
            public init(number: Int, text: String) { (self.number, self.text) = (number, text) }
        }
        public init(root: String, answer: Words? = nil) { (self.root, self.answer) = (root, answer) }

        /// Nil when it says something else, which nobody may take for a wish to read the comments.
        init?(_ text: String) {
            let lines = text.split(separator: "\n", maxSplits: 2, omittingEmptySubsequences: false)
            guard let root = lines.first, !root.isEmpty else { return nil }
            if lines.count < 2 || (lines.count == 2 && lines[1].isEmpty) { self.init(root: String(root)); return }
            guard lines.count == 3, lines[1].hasPrefix("answer "), let number = Int(lines[1].dropFirst(7)) else { return nil }
            self.init(root: String(root), answer: Words(number: number, text: String(lines[2])))
        }
    }

    static let format = "fxer comments 2"
    public let path: String
    public let requests: String

    /// - Parameter folder: FXer's own in Application Support. The script knows it, too.
    public init(in folder: String, requests: String) { (path, self.requests) = (Disk.join(folder, "comments"), requests) }

    /// Blocking.
    public func write(_ entries: [Entry], process: Int32 = getpid(), session: String = UndoStore.bootSession) {
        var lines = [Self.format, String(process), session, requests]
        for entry in entries {
            // As the script sees it, which goes by the real folder.
            lines += ["=" + SharedSelection.line(PathTools.realPath(entry.root) ?? entry.root), entry.message.isEmpty ? "none" : entry.isNew ? "new" : "given",
                      entry.waiting.map(String.init).joined(separator: " ")]
            guard !entry.message.isEmpty else { continue }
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

    /// Blocking. Other programs can write there, too. So the folders in them are only compared with those that have comments, words are only shown,
    /// links are never followed, neither in place of a request nor of the whole folder, and a request counts only while the script that left it still runs.
    public func takeRequests() -> [Request] {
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
            guard unlinkat(folder, name, 0) == 0, let handle, fstat(file, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_uid == getuid(), info.st_size < 20_000,
                  abs(Date().timeIntervalSince1970 - Double(info.st_mtimespec.tv_sec) - Double(info.st_mtimespec.tv_nsec) / 1e9) < Self.patience,
                  kill(process, 0) == 0 || errno == EPERM,
                  let data = try? handle.read(upToCount: 20_000) else { return nil }
            return Request(String(decoding: data, as: UTF8.self))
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
