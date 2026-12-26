import Foundation

/// A coding agent that runs in a terminal.
public struct Agent: Sendable, Hashable, Codable {
    public let name: String
    /// What a person would type: `claude`. Or a whole path, for one of their own.
    public let command: String
    /// Word by word.
    public let arguments: [String]
    /// Something to know before starting it.
    public let note: String?

    init(_ name: String, _ command: String, _ arguments: [String] = [], note: String? = nil) {
        self.name = name
        self.command = command
        self.arguments = arguments
        self.note = note
    }

    /// Only data. Every command comes from the agent's own documentation, looked up in December 2026, and starts an
    /// interactive session. None is given anything that makes it ask less; Cline is told to ask, because it doesn't by itself.
    public static let known = [
        Agent("Claude Code", "claude"),                         // code.claude.com/docs/en/cli-reference
        Agent("Codex", "codex"),                                // developers.openai.com/codex/cli/reference
        Agent("Cursor", "cursor-agent"),                        // cursor.com/docs/cli. Also `agent`, which could be anything.
        Agent("Amp", "amp", note: asksLittle("Amp")),           // ampcode.com/docs/cli, ampcode.com/news/neo
        Agent("Grok Build", "grok"),                            // docs.x.ai/build/overview
        Agent("Gemini", "gemini"),                              // github.com/google-gemini/gemini-cli
        Agent("OpenCode", "opencode", note: asksLittle("OpenCode")), // opencode.ai/docs/cli, opencode.ai/docs/permissions
        Agent("GitHub Copilot", "copilot"),                     // docs.github.com, copilot-cli-reference
        Agent("Cline", "cline", ["--auto-approve", "false"]),   // github.com/cline/cline, apps/cli
        Agent("Aider", "aider"),                                // aider.chat/docs
        Agent("Goose", "goose", ["session"]),                   // github.com/block/goose, goose-cli-commands
        Agent("Qwen Code", "qwen"),                             // github.com/QwenLM/qwen-code
    ]

    private static func asksLittle(_ name: String) -> String { "\(name) acts without asking first, unless its own settings say otherwise." }

    // MARK: One of one's own

    /// Nil when it can be added, or why not.
    public static func problem(name: String, command: String, arguments: [String]) -> String? {
        if name.trimmingCharacters(in: .whitespaces).isEmpty { return "Give it a name." }
        if command.isEmpty { return "Type the command, such as “claude”." }
        if command.hasPrefix("-") || command.contains("/") && !command.hasPrefix("/") && !command.hasPrefix("~/") { return "Type a command’s name, or its whole path." }
        for word in [name, command] + arguments where word.unicodeScalars.contains(where: SmallFile.isTricky) || word.unicodeScalars.count > 1000 {
            return "That contains characters that can’t be shown."
        }
        // Followed by a no, this one makes it ask.
        let asks = arguments.indices.filter { arguments[$0].lowercased() == "--auto-approve" && arguments.dropFirst($0 + 1).first?.lowercased() == "false" }
        if let flag = arguments.indices.first(where: { !asks.contains($0) && skipsQuestions(arguments[$0]) }).map({ arguments[$0] }) { return "“\(flag)” would let it act without asking. FXer doesn’t start agents that way." }
        // Codex: harmless words one by one.
        if let flag = zip(arguments, arguments.dropFirst()).first(where: { ["-a", "--ask-for-approval"].contains($0.lowercased()) && $1.lowercased() == "never" }) {
            return "“\(flag.0) \(flag.1)” would let it act without asking. FXer doesn’t start agents that way."
        }
        return nil
    }

    /// Nil when there is a `problem`.
    public static func own(name: String, command: String, arguments: [String]) -> Agent? {
        problem(name: name, command: command, arguments: arguments) == nil ? Agent(name.trimmingCharacters(in: .whitespaces), command, arguments) : nil
    }

    /// The known ways to switch off an agent's questions, and what looks like one.
    static func skipsQuestions(_ word: String) -> Bool {
        let word = word.lowercased(), flag = word.split(separator: "=").first.map(String.init) ?? word
        return flag.hasPrefix("--dangerously") || flag.hasPrefix("--allow-dangerously") || word.hasPrefix("--allow-all")
            || ["--yolo", "--yes", "--yes-always", "--always-approve", "--full-auto", "--force", "--approve-for-me", "--not-so-yolo", "-y", "-f"].contains(flag)
            || ["bypasspermissions", "dontask", "yolo", "danger-full-access"].contains(word.split(separator: "=").last.map(String.init) ?? word)
            || word == "--auto-approve" || word == "--auto-approve=true"
            || ["--ask-for-approval=never", "-a=never", "-anever", "approval_policy=never"].contains(word.replacing("\"", with: ""))
    }

    /// Splits what somebody typed into words, as a shell would, but nothing in it is ever carried out. Nil when a quote stays open.
    public static func words(_ text: String) -> [String]? {
        var words: [String] = [], current: String?, quote: Character?, isEscaped = false
        for character in text {
            if isEscaped { current = (current ?? "") + String(character); isEscaped = false; continue }
            if let open = quote {
                if character == open { quote = nil } else if character == "\\", open == "\"" { isEscaped = true } else { current = (current ?? "") + String(character) }
                continue
            }
            switch character {
            case "\\": isEscaped = true; current = current ?? ""
            case "\"", "'": quote = character; current = current ?? ""
            case _ where character.isWhitespace: if let word = current { words.append(word); current = nil }
            default: current = (current ?? "") + String(character)
            }
        }
        guard quote == nil, !isEscaped else { return nil }
        if let word = current { words.append(word) }
        return words
    }

    // MARK: Finding

    public struct Installed: Sendable, Hashable {
        public let agent: Agent
        /// The program itself, so that it is this one that starts.
        public let path: String
        package init(agent: Agent, path: String) { (self.agent, self.path) = (agent, path) }
    }

    /// Blocking. Those of `agents` that are there, by looking only: nothing is started.
    /// - Parameter path: the folders of the login shell, see `LoginPath`. The usual ones are searched after them.
    public static func installed(_ agents: [Agent] = known, path: [String], home: String = NSHomeDirectory(), usual: [String]? = nil) -> [Installed] {
        var seen: Set<String> = []
        let folders = (path + (usual ?? usualFolders(home))).filter { $0.hasPrefix("/") && seen.insert($0).inserted }
        return agents.compactMap { agent in
            let command = agent.command.hasPrefix("~/") ? home + agent.command.dropFirst() : agent.command
            let candidates = command.hasPrefix("/") ? [command] : folders.map { Disk.join($0, command) }
            return candidates.first(where: isProgram).map { Installed(agent: agent, path: $0) }
        }
    }

    private static func isProgram(_ path: String) -> Bool {
        Stamp(path, followingLink: true)?.type == S_IFREG && access(path, X_OK) == 0
    }

    /// Where installers put things, also when the shell was never told.
    static func usualFolders(_ home: String) -> [String] {
        let own = [".local/bin", "bin", ".claude/local", ".opencode/bin", ".amp/bin", ".grok/bin", ".npm-global/bin", ".bun/bin", ".volta/bin", ".cargo/bin",
                   ".deno/bin", "go/bin", "Library/pnpm", ".local/share/mise/shims", ".asdf/shims"].map { home + "/" + $0 }
        // One folder for each version of Node, newest first.
        let versions = home + "/.nvm/versions/node"
        let node = ((try? Disk.children(of: versions)) ?? []).sorted { $0.compare($1, options: .numeric) == .orderedDescending }.map { versions + "/" + $0 + "/bin" }
        return own + ["/opt/homebrew/bin", "/usr/local/bin"] + node
    }

    // MARK: Starting

    public enum Start: Sendable, Equatable {
        case launch(LaunchPlan)
        /// This terminal, or this shell, has no dependable way. Open the folder, and give the person the command to paste.
        case copy(String)
    }
}

extension Agent.Installed {
    /// What is run, every word quoted.
    public var line: String { ([path] + agent.arguments).map(PathFormats.quote).joined(separator: " ") }

    /// Writes the script and says how to give it to the terminal. Starts nothing.
    ///
    /// The script runs in the person's own login shell, so that the agent finds what it would find in any other window.
    /// - Parameters:
    ///   - app: where the terminal is installed.
    ///   - tools: a folder of commands it should find, too, such as `fxer`.
    public func start(in folder: String, terminal: KnownApp, app: String, shell: String?, tools: String? = nil, temporary: String = NSTemporaryDirectory()) throws -> Agent.Start {
        guard terminal.runPlan != .copyInstead, let shell = RunPlan.shell(shell), let script = RunPlan.script(line: line, folder: folder, shell: shell, tools: tools) else { return .copy(line) }
        guard let plan = terminal.plan(forScript: try RunPlan.write(script, in: temporary), app: app) else { return .copy(line) }
        return .launch(plan)
    }
}
