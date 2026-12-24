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
    }

    let folder: String
    private let timeout: TimeInterval

    public init(in folder: String, timeout: TimeInterval = 3) {
        self.folder = folder
        self.timeout = timeout
    }

    /// Apple's `/usr/bin/git` offers to install developer tools when they are missing, so real ones only.
    static let executable: String? = [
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
    func run(_ arguments: [String]) -> Output? {
        guard let executable = Self.executable else { return nil }
        let process = Process(), pipe = Pipe()
        process.executableURL = URL(filePath: executable)
        process.arguments = Self.safety + arguments
        process.environment = Self.environment
        process.currentDirectoryURL = URL(filePath: folder, directoryHint: .isDirectory)
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice

        let sink = Sink()
        pipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty { handle.readabilityHandler = nil; sink.done.signal() } else { sink.data.withLock { $0.append(data) } }
        }
        process.terminationHandler = { _ in sink.exited.signal() }
        do { try process.run() } catch {
            pipe.fileHandleForReading.readabilityHandler = nil
            return nil
        }
        let deadline = DispatchTime.now() + timeout
        guard sink.exited.wait(timeout: deadline) == .success, sink.done.wait(timeout: deadline) == .success else {
            pipe.fileHandleForReading.readabilityHandler = nil
            if process.isRunning { kill(process.processIdentifier, SIGKILL) }
            return nil
        }
        return Output(status: process.terminationStatus, text: String(decoding: sink.data.withLock { $0 }, as: UTF8.self))
    }

    private final class Sink: Sendable {
        let data = Mutex(Data())
        let done = DispatchSemaphore(value: 0), exited = DispatchSemaphore(value: 0)
    }

    /// One line of output, or nil when the command failed or said nothing.
    func line(_ arguments: [String]) -> String? {
        guard let output = run(arguments), output.status == 0 else { return nil }
        let text = output.text.hasSuffix("\n") ? String(output.text.dropLast()) : output.text
        return text.isEmpty ? nil : text
    }
}
