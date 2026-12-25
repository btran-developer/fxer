import Foundation

/// Where this person's shell looks for commands.
///
/// An app started from the Dock knows only macOS's own folders. The rest is set in the shell's files, so the shell is
/// started once, as a new terminal window would, and asked. It gets no terminal and no input, and only so much time.
public enum LoginPath {
    /// Blocking. Nil when it is a shell that isn't known here, or gave no answer in time.
    public static func read(shell: String?, home: String = NSHomeDirectory(), timeout: TimeInterval = 6) -> [String]? {
        guard let shell, ["zsh", "bash", "fish"].contains(PathTools.name(of: shell)), access(shell, X_OK) == 0, let output = try? Disk.unnamedFile() else { return nil }
        defer { close(output) }
        // The shell's files may print things of their own.
        let mark = "fxer-" + UUID().uuidString
        let environment = [
            "HOME": home, "USER": NSUserName(), "LOGNAME": NSUserName(), "SHELL": shell, "TERM": "dumb", "LANG": "en_US.UTF-8",
            "PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "DISABLE_AUTO_UPDATE": "true", "FXER_READS_PATH": "1",
        ]
        guard run(shell, ["-l", "-i", "-c", "echo \(mark); /usr/bin/printenv PATH; echo \(mark)"], environment, home, output, timeout) else { return nil }
        let parts = Disk.text(of: output).components(separatedBy: mark)
        guard parts.count >= 3 else { return nil }
        let folders = parts[parts.count - 2].trimmingCharacters(in: .whitespacesAndNewlines).split(separator: ":").map(String.init).filter { $0.hasPrefix("/") }
        return folders.isEmpty ? nil : folders
    }

    /// In a session of its own: an interactive shell would otherwise reach for the terminal that FXer may have been started from.
    /// Everything it started ends with it when the time is up.
    private static func run(_ tool: String, _ arguments: [String], _ environment: [String: String], _ folder: String, _ output: Int32, _ timeout: TimeInterval) -> Bool {
        var actions: posix_spawn_file_actions_t?, attributes: posix_spawnattr_t?
        posix_spawn_file_actions_init(&actions)
        posix_spawnattr_init(&attributes)
        defer { posix_spawn_file_actions_destroy(&actions); posix_spawnattr_destroy(&attributes) }
        posix_spawn_file_actions_addopen(&actions, 0, "/dev/null", O_RDONLY, 0)
        posix_spawn_file_actions_adddup2(&actions, output, 1)
        posix_spawn_file_actions_addopen(&actions, 2, "/dev/null", O_WRONLY, 0)
        posix_spawn_file_actions_addchdir(&actions, folder)
        posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_SETSID | POSIX_SPAWN_CLOEXEC_DEFAULT))
        var words = ([tool] + arguments).map { strdup($0) } + [nil], variables = environment.map { strdup("\($0.key)=\($0.value)") } + [nil]
        defer { (words + variables).forEach { free($0) } }
        var pid: pid_t = 0
        guard posix_spawn(&pid, tool, &actions, &attributes, &words, &variables) == 0 else { return false }
        let end = ContinuousClock.now + .seconds(timeout)
        var status: Int32 = 0
        while true {
            let done = waitpid(pid, &status, WNOHANG)
            if done == pid { return true }
            if done < 0, errno != EINTR { return false }
            if ContinuousClock.now > end {
                kill(-pid, SIGKILL)
                kill(pid, SIGKILL)
                waitpid(pid, &status, 0)
                return false
            }
            usleep(15_000)
        }
    }
}
