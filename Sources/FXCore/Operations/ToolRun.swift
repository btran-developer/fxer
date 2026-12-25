import Foundation

/// Runs one of macOS's own tools for as long as it takes, and stops it at once when asked.
///
/// Arguments go one by one and no shell reads them. The surroundings are a short fixed list.
enum ToolRun {
    struct Result { let status: Int32; let errors: String }

    /// UTF-8, or names that aren't English could not be written. An app started from the Dock has no language of its own.
    static let environment = ["LC_ALL": "en_US.UTF-8", "PATH": "/usr/bin:/bin"]

    /// Blocking. `line` gets what the tool says while it says it; `tick` is called about ten times a second.
    /// When either throws, or somebody cancels, the tool is killed and gone before this returns.
    static func run(
        _ tool: String, _ arguments: [String], in folder: String? = nil, input: Int32? = nil, output: Int32? = nil,
        control: OperationControl, tick: (pid_t) throws -> Void = { _ in }, line: (String) -> Void = { _ in }
    ) throws -> Result {
        let process = Process(), pipe = Pipe(), exited = DispatchSemaphore(value: 0)
        process.executableURL = URL(filePath: tool)
        process.arguments = arguments
        process.environment = environment
        if let folder { process.currentDirectoryURL = URL(filePath: folder, directoryHint: .isDirectory) }
        process.standardInput = input.map { FileHandle(fileDescriptor: $0, closeOnDealloc: false) } ?? FileHandle.nullDevice
        process.standardOutput = output.map { FileHandle(fileDescriptor: $0, closeOnDealloc: false) } ?? FileHandle.nullDevice
        process.standardError = pipe
        process.terminationHandler = { _ in exited.signal() }
        try control.checkCancelled()
        do { try process.run() } catch { throw OperationError.system(name: PathTools.name(of: tool), code: ENOENT) }
        let pid = process.processIdentifier, fd = pipe.fileHandleForReading.fileDescriptor

        var isDone = false
        defer { if !isDone { kill(pid, SIGKILL); exited.wait() } }
        var pending: [UInt8] = [], errors: [String] = []
        func take(_ bytes: ArraySlice<UInt8>) {
            let text = String(decoding: bytes, as: UTF8.self)
            line(text)
            // The last words are the ones that explain.
            errors.append(text)
            if errors.count > 40 { errors.removeFirst(20) }
        }
        var buffer = [UInt8](repeating: 0, count: 1 << 16), lastTick = ContinuousClock.now
        while true {
            var wait = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
            let ready = poll(&wait, 1, 100)
            try control.checkCancelled()
            if ContinuousClock.now - lastTick >= .milliseconds(100) { lastTick = .now; try tick(pid) }
            guard ready > 0 else { continue }
            let count = read(fd, &buffer, buffer.count)
            if count < 0, errno == EINTR { continue }
            if count <= 0 { break }
            pending += buffer[..<count]
            var start = pending.startIndex
            while let end = pending[start...].firstIndex(of: UInt8(ascii: "\n")) {
                take(pending[start..<end])
                start = end + 1
            }
            pending.removeFirst(start)
        }
        if !pending.isEmpty { take(pending[...]) }
        // It has nothing more to say, but may still be at work.
        while exited.wait(timeout: .now() + .milliseconds(100)) == .timedOut {
            try control.checkCancelled()
            try tick(pid)
        }
        isDone = true
        return Result(status: process.terminationReason == .exit ? process.terminationStatus : -1, errors: errors.joined(separator: "\n"))
    }

    /// The first bytes a tool writes. Then it is stopped.
    static func head(_ tool: String, _ arguments: [String], input: Int32, count: Int) -> [UInt8] {
        head(tool, arguments, input: input, count: count, timeout: nil).bytes
    }

    /// Also stopped once `timeout` is over. `isWhole` when it said all it had to say.
    static func head(_ tool: String, _ arguments: [String], input: Int32, count: Int, timeout: TimeInterval?) -> (bytes: [UInt8], isWhole: Bool) {
        let process = Process(), pipe = Pipe(), exited = DispatchSemaphore(value: 0)
        process.executableURL = URL(filePath: tool)
        process.arguments = arguments
        process.environment = environment
        process.standardInput = FileHandle(fileDescriptor: input, closeOnDealloc: false)
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        process.terminationHandler = { _ in exited.signal() }
        guard (try? process.run()) != nil else { return ([], false) }
        let fd = pipe.fileHandleForReading.fileDescriptor, begin = ContinuousClock.now
        var bytes: [UInt8] = [], isWhole = false, buffer = [UInt8](repeating: 0, count: min(count, 1 << 16))
        while bytes.count < count {
            if let timeout, ContinuousClock.now - begin > .seconds(timeout) { break }
            var wait = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
            guard poll(&wait, 1, 100) > 0 else { continue }
            let got = Darwin.read(fd, &buffer, min(buffer.count, count - bytes.count))
            if got < 0, errno == EINTR { continue }
            if got <= 0 { isWhole = got == 0; break }
            bytes += buffer[..<got]
        }
        kill(process.processIdentifier, SIGKILL)
        exited.wait()
        return (bytes, isWhole)
    }
}
