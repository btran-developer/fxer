import Foundation
import Synchronization

/// Runs git to read a repository, without letting the repository run anything.
///
/// A repository's own config can name programs: a file system monitor, hooks, a pager,
/// credential and ssh helpers. Merely looking at a downloaded folder must not start them.
public struct Git: Sendable {
    public struct Output: Sendable, Equatable {
        public let status: Int32
        public let text: String
        /// The same, byte for byte.
        public var data = Data()
        /// There was more than asked for, and git was stopped.
        public var isTruncated = false
    }

    let folder: String
    private let timeout: TimeInterval
    /// A repository's config can claim a working folder anywhere on the disk. This says which one is meant.
    private let workTree: String?
    /// Where git keeps the repository, for one without files. Otherwise git looks for it, from `folder` upwards.
    private let directory: String?
    private var overrides: [(key: String, value: String)] = []
    /// The names of the filters that were switched off.
    private(set) var drivers: Set<String> = []

    public init(in folder: String, timeout: TimeInterval = 5, workTree: String? = nil, directory: String? = nil) {
        self.folder = folder
        self.timeout = timeout
        self.workTree = workTree
        self.directory = directory
    }

    /// Comparing files can send them through "filters", programs the config names. This switches off every one there is,
    /// including Git LFS, which would in turn follow the repository's own settings. Nil when the config can't be read.
    func withoutFilters() -> Git? {
        // Status 1 means that there are none.
        guard let found = run(["config", "--null", "--name-only", "--get-regexp", "^filter\\."]), found.status <= 1, !found.isTruncated else { return nil }
        var copy = self
        var drivers: Set<String> = []
        for key in found.text.split(separator: "\0") {
            guard let dot = key.lastIndex(of: ".") else { continue }
            drivers.insert(String(key[..<dot]))
        }
        copy.drivers = Set(drivers.map { String($0.dropFirst("filter.".count)) })
        for driver in drivers.sorted() {
            copy.overrides += [(driver + ".clean", ""), (driver + ".smudge", ""), (driver + ".process", ""), (driver + ".required", "false")]
        }
        return copy
    }

    /// Apple's `/usr/bin/git` offers to install developer tools when they are missing, so real ones only.
    public static let executable: String? = [
        "/Library/Developer/CommandLineTools/usr/bin/git", "/Applications/Xcode.app/Contents/Developer/usr/bin/git",
        "/opt/homebrew/bin/git", "/usr/local/bin/git",
    ].first { access($0, X_OK) == 0 }

    static let safety = [
        "--no-optional-locks", "--no-pager", "--literal-pathspecs",
        "-c", "core.fsmonitor=false", "-c", "core.hooksPath=/dev/null", "-c", "core.sshCommand=/usr/bin/false",
        "-c", "core.askPass=/usr/bin/false", "-c", "credential.helper=", "-c", "protocol.allow=never",
        "-c", "diff.external=", "-c", "gpg.program=/usr/bin/false", "-c", "core.editor=/usr/bin/false",
        "-c", "submodule.recurse=false", "-c", "core.untrackedCache=false",
    ]

    /// A short list, so that nothing from FXer's own surroundings steers git either.
    static let environment: [String: String] = [
        "PATH": "/usr/bin:/bin", "HOME": NSHomeDirectory(), "LC_ALL": "C", "GIT_TERMINAL_PROMPT": "0", "GIT_OPTIONAL_LOCKS": "0",
        "GIT_NO_LAZY_FETCH": "1", "GIT_PAGER": "cat", "GIT_EDITOR": "/usr/bin/false", "GIT_ASKPASS": "/usr/bin/false",
        "GIT_SSH_COMMAND": "/usr/bin/false",
    ]

    /// Blocking, for at most `timeout`. Only for commands that read; nil when git is missing or too slow.
    func run(_ arguments: [String], input: Data? = nil, limit: Int = 64_000_000) -> Output? {
        guard let executable = Self.executable else { return nil }
        let process = Process(), pipe = Pipe()
        process.executableURL = URL(filePath: executable)
        process.arguments = Self.safety + arguments
        var environment = Self.environment
        if let workTree { environment["GIT_WORK_TREE"] = workTree }
        if let directory { environment["GIT_DIR"] = directory }
        // Not as `-c key=value`: a name with an equals sign in it would be read wrongly.
        for (index, override) in overrides.enumerated() {
            environment["GIT_CONFIG_KEY_\(index)"] = override.key
            environment["GIT_CONFIG_VALUE_\(index)"] = override.value
        }
        if !overrides.isEmpty { environment["GIT_CONFIG_COUNT"] = "\(overrides.count)" }
        process.environment = environment
        process.currentDirectoryURL = URL(filePath: folder, directoryHint: .isDirectory)
        let feed = input.map { _ in Pipe() }
        process.standardInput = feed ?? FileHandle.nullDevice
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice

        let sink = Sink()
        pipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty { handle.readabilityHandler = nil; sink.done.signal(); return }
            let isFull = sink.data.withLock { $0.append(data); return $0.count > limit }
            if isFull, sink.isFull.withLock({ was in defer { was = true }; return !was }) { kill(process.processIdentifier, SIGKILL) }
        }
        process.terminationHandler = { _ in sink.exited.signal() }
        do { try process.run() } catch {
            pipe.fileHandleForReading.readabilityHandler = nil
            return nil
        }
        if let feed, let input {
            // On a thread of its own: git may not read on before its answers are taken.
            let fd = dup(feed.fileHandleForWriting.fileDescriptor)
            try? feed.fileHandleForWriting.close()
            _ = fcntl(fd, F_SETNOSIGPIPE, 1)
            DispatchQueue.global(qos: .userInitiated).async {
                input.withUnsafeBytes { bytes in
                    var done = 0
                    while done < bytes.count {
                        let count = write(fd, bytes.baseAddress! + done, bytes.count - done)
                        if count <= 0 { break }
                        done += count
                    }
                }
                close(fd)
            }
        }
        let deadline = DispatchTime.now() + timeout
        guard sink.exited.wait(timeout: deadline) == .success, sink.done.wait(timeout: deadline) == .success else {
            pipe.fileHandleForReading.readabilityHandler = nil
            if process.isRunning { kill(process.processIdentifier, SIGKILL) }
            return nil
        }
        let data = sink.data.withLock { $0 }
        return Output(status: process.terminationStatus, text: String(decoding: data, as: UTF8.self), data: data,
                      isTruncated: sink.isFull.withLock { $0 })
    }

    private final class Sink: Sendable {
        let data = Mutex(Data())
        let isFull = Mutex(false)
        let done = DispatchSemaphore(value: 0), exited = DispatchSemaphore(value: 0)
    }

    /// One line of output, or nil when the command failed or said nothing.
    func line(_ arguments: [String]) -> String? {
        guard let output = run(arguments), output.status == 0 else { return nil }
        let text = output.text.hasSuffix("\n") ? String(output.text.dropLast()) : output.text
        return text.isEmpty ? nil : text
    }
}
