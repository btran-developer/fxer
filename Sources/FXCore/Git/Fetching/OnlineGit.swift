import Foundation
import Synchronization

/// Somebody can change their mind while git is fetching.
public final class FetchStop: Sendable {
    private let state = Mutex<(isStopped: Bool, group: pid_t?)>((false, nil))
    public init() {}
    public var isStopped: Bool { state.withLock { $0.isStopped } }
    /// Tells git at once, because FXer may be about to quit.
    public func stop() {
        state.withLock {
            $0.isStopped = true
            if let group = $0.group { kill(-group, SIGTERM) }
        }
    }

    /// What runs now, and nil before anything else can get its number.
    func holds(_ group: pid_t?) { state.withLock { $0.group = group } }
}

#if DEBUG || FXER_TOOLS
/// For the app's own checks and pictures: folders below this one are servers, by the name of the folder. Nothing goes online then.
public enum PretendServers {
    public static func use(_ folder: String?) { OnlineGit.pretendServers.withLock { $0 = folder } }
}
#endif

/// The one way in which FXer lets git go online. Only `ReviewStore` uses it, and that only when somebody asks to fetch.
///
/// It works in a repository of FXer's own, never in the person's, so nothing that a project's config says is read here.
/// Whatever signs in is the person's own: the settings for this Mac and this person, and ssh. Nobody is asked for a password.
struct OnlineGit: Sendable {
    /// FXer's own repository.
    let store: String
    /// The person's own settings that hold only in the project's folder.
    let settings: [RemoteSettings.Entry]
    /// Where the person's shell finds commands, such as a helper that signs in.
    let path: [String]
    let stop: FetchStop

    struct Answer: Sendable { let status: Int32, output: String, errors: String }

    static let safety = [
        "--no-pager", "-c", "core.hooksPath=/dev/null", "-c", "core.fsmonitor=false", "-c", "core.alternateRefsCommand=/usr/bin/true", "-c", "core.editor=/usr/bin/false",
        "-c", "gc.auto=0", "-c", "maintenance.auto=false", "-c", "submodule.recurse=false", "-c", "fetch.recurseSubmodules=false", "-c", "fetch.writeCommitGraph=false",
        // As one file, and never by touching the objects of the person's repository again.
        "-c", "fetch.unpackLimit=1", "-c", "transfer.unpackLimit=1", "-c", "transfer.bundleURI=false",
        // A server that says nothing for a minute has gone.
        "-c", "http.lowSpeedLimit=1", "-c", "http.lowSpeedTime=60",
    ]

    #if DEBUG || FXER_TOOLS
    /// A folder whose repositories may be remotes, for the checks. An app for use doesn't have this.
    static let pretendServers = Mutex<String?>(nil)
    #endif

    /// Names both ways that git may take. This counts more than any config, where somebody may have allowed others.
    static var protocols: String {
        #if DEBUG || FXER_TOOLS
        if pretendServers.withLock({ $0 }) != nil { return "https:ssh:file" }
        #endif
        return "https:ssh"
    }

    static func environment(_ store: String, _ settings: [RemoteSettings.Entry], path: [String], outer: [String: String] = ProcessInfo.processInfo.environment) -> [String: String] {
        var made = [
            "PATH": (["/usr/bin", "/bin", "/usr/sbin", "/sbin"] + path.filter { $0.hasPrefix("/") && !$0.contains(":") }).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }.joined(separator: ":"),
            "HOME": NSHomeDirectory(), "USER": NSUserName(), "LOGNAME": NSUserName(), "TMPDIR": NSTemporaryDirectory(), "LC_ALL": "C", "GIT_DIR": store,
            "GIT_TERMINAL_PROMPT": "0", "GIT_ASKPASS": "/usr/bin/false", "SSH_ASKPASS_REQUIRE": "never", "GIT_ALLOW_PROTOCOL": protocols, "GIT_NO_LAZY_FETCH": "1", "GIT_EDITOR": "/usr/bin/false",
        ]
        if let agent = outer["SSH_AUTH_SOCK"] { made["SSH_AUTH_SOCK"] = agent }
        for (index, entry) in settings.enumerated() { (made["GIT_CONFIG_KEY_\(index)"], made["GIT_CONFIG_VALUE_\(index)"]) = (entry.key, entry.value) }
        if !settings.isEmpty { made["GIT_CONFIG_COUNT"] = "\(settings.count)" }
        return made
    }

    /// ssh that never asks and doesn't wait for ever. Somebody's own command stays as it is, unless it is ssh itself.
    /// - Parameter own: `core.sshCommand` of this person or this Mac.
    static func secureShell(_ own: String?) -> String {
        let options = " -oBatchMode=yes -oConnectTimeout=20"
        guard let own, !own.isEmpty else { return "ssh" + options }
        let first = own.split(separator: " ").first.map(String.init) ?? ""
        return PathTools.name(of: first) == "ssh" ? own + options : own
    }

    /// Blocking, until git is done or `stop` says so. Nil when it was stopped or git can't be started.
    /// - Parameter progress: a part of a hundred, while something comes in.
    func run(_ arguments: [String], shell: String, progress: (@Sendable (Int) -> Void)? = nil) -> Answer? {
        guard let tool = Git.executable, !stop.isStopped else { return nil }
        var environment = Self.environment(store, settings, path: path)
        environment["GIT_SSH_COMMAND"] = shell
        var out: [Int32] = [-1, -1], err: [Int32] = [-1, -1]
        guard pipe(&out) == 0 else { return nil }
        guard pipe(&err) == 0 else { out.forEach { close($0) }; return nil }
        defer { close(out[0]); close(err[0]) }
        guard let pid = start(tool, Self.safety + arguments, environment, out[1], err[1]) else { close(out[1]); close(err[1]); return nil }
        stop.holds(pid)
        close(out[1])
        close(err[1])
        for end in [out[0], err[0]] { _ = fcntl(end, F_SETFL, O_NONBLOCK) }

        var output = Data(), errors = Data(), status: Int32 = 0, asked: ContinuousClock.Instant?, told = -1, hasEnded = false
        while true {
            var ends = [pollfd(fd: out[0], events: Int16(POLLIN), revents: 0), pollfd(fd: err[0], events: Int16(POLLIN), revents: 0)]
            if !hasEnded { _ = poll(&ends, 2, 100) }
            Self.take(out[0], into: &output, keeping: 8_000_000)
            // Progress is written over and over. What went wrong is at the end.
            Self.take(err[0], into: &errors, keeping: 100_000)
            if let progress, let now = Self.percent(errors), now != told { told = now; progress(now) }
            if hasEnded { break }
            if waitpid(pid, &status, WNOHANG) == pid { hasEnded = true; continue }
            if stop.isStopped {
                // First so that git can take its unfinished files away.
                if asked == nil { asked = .now; kill(-pid, SIGTERM) } else if let asked, asked + .seconds(2) < .now { kill(-pid, SIGKILL) }
            }
        }
        stop.holds(nil)
        // A helper that it left behind has no business any more.
        kill(-pid, SIGKILL)
        guard !stop.isStopped else { return nil }
        return Answer(status: status & 0x7f == 0 ? (status >> 8) & 0xff : -1, output: String(decoding: output, as: UTF8.self), errors: String(decoding: errors, as: UTF8.self))
    }

    /// In a session of its own, without a terminal in which ssh or a helper could ask something.
    private func start(_ tool: String, _ arguments: [String], _ environment: [String: String], _ output: Int32, _ errors: Int32) -> pid_t? {
        var actions: posix_spawn_file_actions_t?, attributes: posix_spawnattr_t?
        posix_spawn_file_actions_init(&actions)
        posix_spawnattr_init(&attributes)
        defer { posix_spawn_file_actions_destroy(&actions); posix_spawnattr_destroy(&attributes) }
        posix_spawn_file_actions_addopen(&actions, 0, "/dev/null", O_RDONLY, 0)
        posix_spawn_file_actions_adddup2(&actions, output, 1)
        posix_spawn_file_actions_adddup2(&actions, errors, 2)
        posix_spawn_file_actions_addchdir(&actions, store)
        // The threads that macOS lends for work in the background hold signals back, and whatever is started there would, too:
        // git could then not be asked to stop, and would itself wait for ever for a helper that it told to.
        var none = sigset_t(), all = sigset_t()
        sigemptyset(&none)
        sigfillset(&all)
        posix_spawnattr_setsigmask(&attributes, &none)
        posix_spawnattr_setsigdefault(&attributes, &all)
        posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_SETSID | POSIX_SPAWN_CLOEXEC_DEFAULT | POSIX_SPAWN_SETSIGMASK | POSIX_SPAWN_SETSIGDEF))
        var words = ([tool] + arguments).map { strdup($0) } + [nil], variables = environment.map { strdup("\($0.key)=\($0.value)") } + [nil]
        defer { (words + variables).forEach { free($0) } }
        var pid: pid_t = 0
        return posix_spawn(&pid, tool, &actions, &attributes, &words, &variables) == 0 ? pid : nil
    }

    private static func take(_ end: Int32, into data: inout Data, keeping most: Int) {
        var buffer = [UInt8](repeating: 0, count: 65_536)
        while true {
            let count = read(end, &buffer, buffer.count)
            guard count > 0 else { return }
            data.append(contentsOf: buffer[0..<count])
            if data.count > most { data = Data(data.suffix(most)) }
        }
    }

    /// `Receiving objects:  45% (45/100)`, the last one said.
    static func percent(_ errors: Data) -> Int? {
        let text = String(decoding: errors.suffix(400), as: UTF8.self)
        return text.matches(of: /Receiving objects:\s+([0-9]{1,3})%/).last.flatMap { Int($0.1) }
    }
}
