import Foundation

/// Where a remote is, as far as FXer goes there: by https or ssh, and nothing else. Only `host` and `path` are ever shown, because the address can hold a password.
struct RemoteAddress: Equatable, Sendable {
    let host: String
    /// `group/subgroup/name`, without `.git`.
    let path: String
    /// `git@git.example.com`, for a command to try. Nil for https.
    let login: String?
    let port: String?

    var isGitHub: Bool { host.contains("github") }

    /// `https://`, `ssh://` and `git@host:path`. Nil for everything else: `ext::` and `fd::` run programs, a folder can be anybody's, and `http` and `git` can be read and changed on the way.
    init?(_ text: String) {
        guard Self.isHarmless(text) else { return nil }
        let host: Substring, path: Substring
        if let match = text.wholeMatch(of: /(?i)(https|ssh):\/\/(?:([^\/@]*)@)?(\[[0-9a-f:.]+\]|[a-z0-9][a-z0-9._-]*)(?::([0-9]{1,5}))?\/(.+)/) {
            let isSecureShell = match.1.lowercased() == "ssh", user = match.2.map { $0.prefix { $0 != ":" } }
            if isSecureShell, let user, !Self.isUser(user) { return nil }
            (host, path) = (match.3, match.5)
            login = isSecureShell ? (user.map { $0 + "@" } ?? "") + match.3 : nil
            port = match.4.map(String.init)
        } else if let match = text.wholeMatch(of: /(?i)(?:([^\/@:]+)@)?([a-z0-9][a-z0-9._-]*):([^:].*)/), !match.3.hasPrefix("//") {
            if let user = match.1, !Self.isUser(user) { return nil }
            (host, path) = (match.2, match.3)
            login = (match.1.map { $0 + "@" } ?? "") + match.2
            port = nil
        } else {
            return nil
        }
        guard !path.hasPrefix("-") else { return nil }
        self.host = host.lowercased()
        self.path = Self.plain(path)
        if self.path.isEmpty { return nil }
    }

    private static func isUser(_ text: Substring) -> Bool { text.wholeMatch(of: /[A-Za-z0-9._~+][A-Za-z0-9._~+-]*/) != nil }

    /// Nothing that git, ssh or a terminal could take for something else.
    static func isHarmless(_ text: String) -> Bool {
        !text.isEmpty && !text.hasPrefix("-") && text.utf8.count < 2_000 && !text.contains("::") && !text.unicodeScalars.contains { $0.properties.generalCategory == .control || $0 == " " }
    }

    static func plain(_ path: Substring) -> String {
        var path = path
        while path.hasPrefix("/") || path.hasPrefix("~") { path = path.dropFirst() }
        while path.hasSuffix("/") { path = path.dropLast() }
        if path.hasSuffix(".git") { path = path.dropLast(4) }
        return String(path)
    }

    /// Whether a link to that place means this one. ssh may know the host by another name, such as `github.com-work`, or by the one that answers on the port of https.
    func isMeant(by linkHost: String, _ linkPath: String) -> Bool {
        let other = linkHost.lowercased()
        return path.lowercased() == linkPath.lowercased() && (host == other || login != nil && (host.hasPrefix(other + "-") || host == "ssh." + other || host == "altssh." + other || !host.contains(".")))
    }

    /// The same for all ways to write it, to tell one repository from another.
    var identity: String { host + "/" + path.lowercased() }
}

/// The remotes of a project, and what of the person's own settings git needs to reach them.
struct RemoteSettings: Sendable {
    struct Entry: Equatable, Sendable { let scope: String, key: String, value: String }
    /// As the repository names them, the first address of each.
    private(set) var remotes: [(name: String, address: String)] = []
    /// Set for this person or this Mac, and never by the repository. Any rule that holds only for some folders is followed here already.
    private(set) var own: [Entry] = []
    /// A clone that has only a part of what git would need to build upon it.
    private(set) var isPartial = false

    private static let pattern = "^(credential|url|http|ssh|remote|extensions)\\.|^core\\.(sshcommand|bare)$"

    /// Blocking. Nil when git doesn't answer.
    static func read(_ git: Git) -> RemoteSettings? {
        // Status 1 means that there are none.
        guard let output = git.run(["config", "--null", "--show-scope", "--get-regexp", pattern]), output.status <= 1, !output.isTruncated else { return nil }
        return RemoteSettings(parsing: output.data)
    }

    init(parsing data: Data) {
        // `scope NUL key NEWLINE value NUL`
        let parts = data.split(separator: 0, omittingEmptySubsequences: false).map { String(decoding: $0, as: UTF8.self) }
        for index in stride(from: 0, to: parts.count - 1, by: 2) {
            let (key, value) = parts[index + 1].firstIndex(of: "\n").map { (String(parts[index + 1][..<$0]), String(parts[index + 1][parts[index + 1].index(after: $0)...])) } ?? (parts[index + 1], "true")
            take(Entry(scope: parts[index], key: key, value: value))
        }
    }

    private mutating func take(_ entry: Entry) {
        if entry.key.hasPrefix("remote.") {
            if entry.key.hasSuffix(".promisor"), entry.value != "false" { isPartial = true }
            guard entry.key.hasSuffix(".url") else { return }
            let name = String(entry.key.dropFirst("remote.".count).dropLast(".url".count))
            if !name.isEmpty, !remotes.contains(where: { $0.name == name }) { remotes.append((name, entry.value)) }
        } else if entry.key.hasPrefix("extensions.") {
            if entry.key == "extensions.partialclone" { isPartial = true }
        } else if entry.key != "core.bare", entry.scope == "global" || entry.scope == "system" {
            own.append(entry)
        }
    }

    /// Those that `other`, the settings as seen from FXer's own repository, doesn't have: they hold only for the project's folder.
    func missing(in other: RemoteSettings) -> [Entry] {
        var known = other.own
        return own.filter { entry in
            guard let place = known.firstIndex(of: entry) else { return true }
            known.remove(at: place)
            return false
        }
    }

    /// What git makes of an address by the person's own `url.….insteadOf`. The longest one counts.
    func rewritten(_ address: String) -> String {
        let rules = own.filter { $0.key.hasPrefix("url.") && $0.key.hasSuffix(".insteadof") && !$0.value.isEmpty && address.hasPrefix($0.value) }
        guard let rule = rules.max(by: { $0.value.utf8.count < $1.value.utf8.count }) else { return address }
        return String(rule.key.dropFirst("url.".count).dropLast(".insteadof".count)) + address.dropFirst(rule.value.count)
    }

    /// Nil when it isn't one that FXer goes to.
    func place(of name: String) -> RemoteAddress? {
        guard let address = remotes.first(where: { $0.name == name })?.address, RemoteAddress.isHarmless(address) else { return nil }
        #if DEBUG || FXER_TOOLS
        // `/the/folder/git.example.com/sea/harbor.git` stands for sea/harbor on git.example.com.
        if let folder = OnlineGit.pretendServers.withLock({ $0 }), address.hasPrefix(folder + "/") {
            return RemoteAddress("https://" + address.dropFirst(folder.count + 1))
        }
        #endif
        return RemoteAddress(rewritten(address))
    }
}
