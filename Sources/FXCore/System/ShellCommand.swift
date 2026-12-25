import Foundation

/// Puts `fxer` where the shell finds it: one link to the script inside the app, and nothing else.
public struct ShellCommand: Sendable {
    public enum State: Equatable, Sendable {
        case installed(String)
        /// Where the link would go.
        case ready(String)
        /// Something else is called `fxer` already.
        case taken(String)
        case noFolder
    }

    public static let name = "fxer"
    /// What it was called until 0.5.0.
    public static let oldName = "fx"
    private let script: String
    private let home: String
    /// How a link into this app ends, wherever the app is. One into another copy, with another name, is not ours.
    private var ending: String { "/" + script.split(separator: "/").suffix(4).joined(separator: "/") }

    /// - Parameter script: inside the app, as in `FXer.app/Contents/Resources/fxer`.
    public init(script: String, home: String = NSHomeDirectory()) {
        self.script = script
        self.home = home
    }

    /// Blocking. Looks at the folders in the order the shell does.
    public func state(path: [String]) -> State {
        var seen: Set<String> = []
        let folders = path.filter { $0.hasPrefix("/") && seen.insert($0).inserted }
        for folder in folders {
            let candidate = Disk.join(folder, Self.name)
            // Also a broken link counts: its name is taken.
            if Stamp(candidate) != nil { return isOurs(candidate) ? .installed(candidate) : .taken(candidate) }
        }
        guard let folder = folders.filter(isSuitable).min(by: { rank($0) < rank($1) }) else { return .noFolder }
        return .ready(Disk.join(folder, Self.name))
    }

    /// Returns what went wrong. The link is made only if nothing has that name, which the system checks in the same step.
    public func install(at link: String) -> String? {
        guard symlink(script, link) != 0 else { return nil }
        return errno == EEXIST ? "Something else has that name already." : String(cString: strerror(errno))
    }

    public func uninstall(_ link: String) -> String? {
        guard isOurs(link) else { return "That is no longer FXer’s link, so it was left alone." }
        return unlink(link) == 0 ? nil : String(cString: strerror(errno))
    }

    /// A link into this app, here or where it was before it was moved.
    private func isOurs(_ path: String) -> Bool {
        guard let target = try? FileManager.default.destinationOfSymbolicLink(atPath: path) else { return false }
        return target == script || target.hasSuffix(ending)
    }

    /// A link called `fx` that an earlier FXer made to this very app. Any other `fx` is somebody else's.
    public func oldLink(in folders: [String]) -> String? {
        guard let resources = PathTools.parent(of: script) else { return nil }
        return folders.map { Disk.join($0, Self.oldName) }.first { isOld($0, resources) }
    }

    private func isOld(_ link: String, _ resources: String) -> Bool {
        (try? FileManager.default.destinationOfSymbolicLink(atPath: link)) == Disk.join(resources, Self.oldName)
    }

    /// The new link first, and only then the old one goes. Returns what went wrong.
    public func replaceOld(_ link: String) -> String? {
        guard let resources = PathTools.parent(of: script), let folder = PathTools.parent(of: link), isOld(link, resources) else { return "That is no longer FXer’s link, so it was left alone." }
        let new = Disk.join(folder, Self.name)
        if !isOurs(new), let problem = install(at: new) { return problem }
        return unlink(link) == 0 ? nil : String(cString: strerror(errno))
    }

    private func isSuitable(_ folder: String) -> Bool {
        guard PathTools.isFolder(folder), access(folder, W_OK) == 0 else { return false }
        // Folders that belong to a tool, which may empty or replace them.
        let inHome = folder.hasPrefix(home + "/") ? String(folder.dropFirst(home.count + 1)) : nil
        if let inHome { return ["bin", ".local/bin", ".bin"].contains(inHome) }
        return ["/usr/local/bin", "/opt/homebrew/bin"].contains(folder)
    }

    private func rank(_ folder: String) -> Int {
        [home + "/.local/bin", home + "/bin", home + "/.bin", "/usr/local/bin"].firstIndex(of: folder) ?? 9
    }

    /// Blocking, up to three seconds. The folders of a new terminal window: only the shell knows what its files add.
    public static func searchPath(shell: String) -> [String]? {
        let process = Process(), pipe = Pipe(), done = DispatchSemaphore(value: 0)
        process.executableURL = URL(filePath: shell)
        process.arguments = ["-l", "-i", "-c", "printf '\\n<fxer>%s</fxer>\\n' \"$(printenv PATH)\""]
        process.environment = ["HOME": NSHomeDirectory(), "USER": NSUserName(), "LOGNAME": NSUserName(), "SHELL": shell, "TERM": "dumb", "PATH": "/usr/bin:/bin:/usr/sbin:/sbin"]
        process.standardInput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        process.standardOutput = pipe
        let found = LockedText()
        pipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            // Something the shell started may keep the pipe open, so the closing mark is enough.
            if data.isEmpty || found.add(data) { handle.readabilityHandler = nil; done.signal() }
        }
        guard (try? process.run()) != nil else { return nil }
        _ = done.wait(timeout: .now() + 3)
        pipe.fileHandleForReading.readabilityHandler = nil
        if process.isRunning { process.terminate() }
        guard let match = found.text.firstMatch(of: /<fxer>(.*?)<\/fxer>/) else { return nil }
        return match.1.split(separator: ":").map(String.init)
    }

    private final class LockedText: @unchecked Sendable {
        private let lock = NSLock()
        private var data = Data()
        var text: String { lock.withLock { String(decoding: data, as: UTF8.self) } }
        /// True once the closing mark is there.
        func add(_ more: Data) -> Bool { lock.withLock { data.append(more); return data.range(of: Data("</fxer>".utf8)) != nil } }
    }
}
