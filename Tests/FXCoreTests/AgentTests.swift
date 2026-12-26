import Foundation
import Synchronization
import Testing
@testable import FXCore

@Suite struct AgentTests {
    /// Programs that leave a mark if anybody starts them.
    private func home(_ programs: [String]) throws -> TempFolder {
        let temp = try TempFolder()
        for program in programs {
            try FileManager.default.createDirectory(atPath: PathTools.parent(of: temp.path + "/" + program)!, withIntermediateDirectories: true)
            try Data("#!/bin/sh\ntouch '\(temp.path)/RAN'\n".utf8).write(to: URL(filePath: temp.path + "/" + program))
            chmod(temp.path + "/" + program, 0o755)
        }
        return temp
    }

    @Test func foundByLookingOnly() throws {
        let temp = try home(["shell/codex", ".local/bin/claude", ".local/bin/codex", ".nvm/versions/node/v9.1.0/bin/gemini", ".nvm/versions/node/v24.0.0/bin/gemini", ".local/bin/amp"])
        chmod(temp.path + "/.local/bin/amp", 0o644)
        try temp.folder(".local/bin/aider")
        try temp.link(".local/bin/goose", to: "nowhere")
        let usual = Agent.usualFolders(temp.path).filter { $0.hasPrefix(temp.path) }
        let found = Agent.installed(path: [temp.path + "/shell", "relative", ""], home: temp.path, usual: usual)
        #expect(found.map(\.agent.name) == ["Claude Code", "Codex", "Gemini"])
        // The shell's own choice comes first, then the newest.
        #expect(found.map(\.path) == ["/.local/bin/claude", "/shell/codex", "/.nvm/versions/node/v24.0.0/bin/gemini"].map { temp.path + $0 })
        let own = [Agent("Mine", "~/shell/codex", ["a b"]), Agent("Gone", "/none/x")]
        #expect(Agent.installed(own, path: [], home: temp.path, usual: []).map(\.path) == [temp.path + "/shell/codex"])
        #expect(!Disk.exists(temp.path + "/RAN"))
    }

    @Test func theListIsSound() {
        #expect(Set(Agent.known.map(\.command)).count == Agent.known.count && Agent.known.count >= 9)
        for agent in Agent.known { #expect(Agent.problem(name: agent.name, command: agent.command, arguments: agent.arguments) == nil, "\(agent.name)") }
    }

    @Test(arguments: ["--dangerously-skip-permissions", "--allow-dangerously-skip-permissions", "--dangerously-bypass-approvals-and-sandbox", "--YOLO", "--yes-always",
                      "--dangerously-allow-all", "--allow-all-tools", "--permission-mode=bypassPermissions", "bypassPermissions", "--approval-mode=yolo", "yolo",
                      "--sandbox=danger-full-access", "--auto-approve", "--auto-approve=true", "--always-approve", "--force", "-y", "--yes",
                      "--ask-for-approval=never", "-anever", "approval_policy=\"never\""])
    func neverWithoutQuestions(_ flag: String) {
        #expect(Agent.own(name: "A", command: "a", arguments: ["x", flag]) == nil)
    }

    @Test func onesOwn() {
        #expect(Agent.own(name: " Mine ", command: "mine", arguments: ["--model", "big one"]) == Agent("Mine", "mine", ["--model", "big one"]))
        for (name, command) in [("", "a"), ("A", ""), ("A", "-x"), ("A", "../a"), ("A\u{202E}", "a"), ("A", "a\nb")] { #expect(Agent.own(name: name, command: command, arguments: []) == nil) }
        #expect(Agent.own(name: "A", command: "a", arguments: ["-a", "never"]) == nil && Agent.own(name: "A", command: "a", arguments: ["--ask-for-approval", "Never"]) == nil)
        #expect(Agent.own(name: "A", command: "a", arguments: ["-a", "on-request", "--color", "never"]) != nil)
        #expect(Agent.own(name: "A", command: "a", arguments: ["--auto-approve", "false"]) != nil && Agent.own(name: "A", command: "a", arguments: ["--auto-approve", "x"]) == nil)
        #expect(Agent.words(#"run "a b" c\ d '$(x)' "" e"f"g"#) == ["run", "a b", "c d", "$(x)", "", "efg"])
        #expect(Agent.words("") == [] && Agent.words("a 'b") == nil && Agent.words(#"a\"#) == nil)
    }

    @Test func theExactRequest() throws {
        let temp = try TempFolder(), installed = Agent.Installed(agent: Agent("Cline", "cline", ["--auto-approve", "false"]), path: "/opt/it's/cline")
        func start(_ id: String, shell: String? = "/bin/zsh") throws -> Agent.Start {
            try installed.start(in: "/work/a b", terminal: #require(KnownApp.all.first { $0.id == id }), app: "/Applications/T.app", shell: shell, temporary: temp.path)
        }
        guard case .launch(.open(let paths, let app)) = try start("com.mitchellh.ghostty"), let script = paths.first else { Issue.record("not opened"); return }
        #expect(paths.count == 1 && app == "/Applications/T.app" && Stamp.mode(script) == 0o700)
        let text = try String(contentsOfFile: script, encoding: .utf8)
        #expect(text.hasPrefix("#!/bin/zsh -li\n"))
        #expect(text.contains("\ncd -- '/work/a b' || exit 1\n") && text.contains("\n'/opt/it'\\''s/cline' --auto-approve false\nexec /bin/zsh -l\n"))
        guard case .launch(.run(let tool, let arguments)) = try start("com.github.wez.wezterm") else { Issue.record("not run"); return }
        #expect(tool == "/Applications/T.app/Contents/MacOS/wezterm" && arguments.dropLast() == ["start", "--"] && arguments.last!.hasSuffix("/run.command"))
        // No dependable way: a command to paste.
        #expect(try start("dev.warp.Warp-Stable") == .copy("'/opt/it'\\''s/cline' --auto-approve false"))
        #expect(try start("com.mitchellh.ghostty", shell: "/opt/homebrew/bin/fish") == .copy(installed.line))
    }

    /// Through a real shell, with a program that only writes down what it was given.
    @Test func itStartsWhereItShould() throws {
        let temp = try TempFolder(), folder = temp.path + "/it's $(touch RAN)"
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        try temp.folder("home")
        try Data("#!/bin/sh\nfor a; do printf '%s|' \"$a\"; done > '\(temp.path)/given'\npwd >> '\(temp.path)/given'\n".utf8).write(to: URL(filePath: temp.path + "/agent"))
        chmod(temp.path + "/agent", 0o755)
        let installed = Agent.Installed(agent: Agent("A", "agent", ["$HOME", "a b"]), path: temp.path + "/agent")
        guard case .launch(.open(let paths, _)) = try installed.start(in: folder, terminal: KnownApp.all.last!, app: "/T.app", shell: "/bin/bash", temporary: temp.path) else { Issue.record("no script"); return }
        let script = try String(contentsOfFile: paths[0], encoding: .utf8).replacing("exec /bin/bash -l\n", with: "")
        try Data(script.utf8).write(to: URL(filePath: paths[0]))
        try shell(["/usr/bin/env", "-i", "HOME=\(temp.path)/home", "PATH=/usr/bin:/bin", "BASH_SILENCE_DEPRECATION_WARNING=1", "/bin/bash", paths[0]])
        #expect(try String(contentsOfFile: temp.path + "/given", encoding: .utf8).hasSuffix("/it's $(touch RAN)\n"))
        #expect(try String(contentsOfFile: temp.path + "/given", encoding: .utf8).hasPrefix("$HOME|a b|"))
        #expect(!Disk.exists(folder + "/RAN") && !Disk.exists(paths[0]))
    }

    /// `fxer` without any setup, and after everything that is on the person's own PATH.
    @Test(arguments: [("/bin/zsh", ".zprofile"), ("/bin/bash", ".bash_profile")]) func itFindsFXersCommand(_ shell: String, _ file: String) throws {
        let temp = try TempFolder(), tools = temp.path + "/it's FXer.app/$(touch RAN)"
        for folder in [tools, temp.path + "/home/bin"] { try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true) }
        try Data("export PATH=\"$HOME/bin:$PATH\"\n".utf8).write(to: URL(filePath: temp.path + "/home/" + file))
        for (path, word) in [(tools + "/fxer", "from-app"), (tools + "/both", "from-app"), (temp.path + "/home/bin/both", "own")] {
            try Data("#!/bin/sh\necho \(word)\n".utf8).write(to: URL(filePath: path))
            chmod(path, 0o755)
        }
        func run(_ tools: String?) throws -> String {
            let script = try #require(RunPlan.script(line: "fxer; both", folder: temp.path, shell: shell, tools: tools)).replacing("exec \(shell) -l\n", with: "")
            let path = try RunPlan.write(script, in: temp.path)
            return try FXCoreTests.shell(["/usr/bin/env", "-i", "HOME=\(temp.path)/home", "PATH=/usr/bin:/bin", "BASH_SILENCE_DEPRECATION_WARNING=1", shell, "-li", path]).output
        }
        #expect(try run(tools).contains("from-app\nown\n"))
        #expect(try !run(nil).contains("from-app"))
        #expect(!Disk.exists(temp.path + "/RAN"))
        // Two folders to a shell, so neither.
        #expect(RunPlan.script(line: "x", folder: "/", shell: shell, tools: "/a:b")?.contains("PATH") == false)
    }

    @Test(arguments: [("/bin/zsh", ".zshrc"), ("/bin/bash", ".bash_profile")]) func whereTheShellLooks(_ shell: String, _ file: String) throws {
        let temp = try TempFolder()
        try Data("echo hello\nexport PATH=\"/mine/bin:$PATH\"\necho more\n".utf8).write(to: URL(filePath: temp.path + "/" + file))
        let path = try #require(LoginPath.read(shell: shell, home: temp.path))
        #expect(path.first == "/mine/bin" && path.contains("/usr/bin"))
    }

    @Test func aShellThatHangsIsGivenUp() throws {
        let temp = try TempFolder(), start = ContinuousClock.now
        try Data("sleep 60\n".utf8).write(to: URL(filePath: temp.path + "/.zshrc"))
        #expect(LoginPath.read(shell: "/bin/zsh", home: temp.path, timeout: 0.7) == nil)
        #expect(ContinuousClock.now - start < .seconds(5))
        #expect(LoginPath.read(shell: "/bin/sh") == nil && LoginPath.read(shell: nil) == nil && LoginPath.read(shell: "/none/zsh") == nil)
    }

    /// What is on this Mac: `FXER_REAL_AGENTS=1 scripts/test.sh --filter onThisMac`. Starts the login shell, and no agent.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["FXER_REAL_AGENTS"] != nil)) func onThisMac() throws {
        let shell = getpwuid(getuid()).flatMap { $0.pointee.pw_shell.map { String(cString: $0) } }
        let start = ContinuousClock.now, path = LoginPath.read(shell: shell)
        print("AGENTS shell answered: \(path != nil) after \(ContinuousClock.now - start), folders: \(path?.count ?? 0)")
        for found in Agent.installed(path: path ?? []) { print("AGENTS \(found.agent.name): \(found.path.replacing(NSHomeDirectory(), with: "~"))") }
        print("AGENTS without the shell: \(Agent.installed(path: []).map(\.agent.name))")
    }
}

/// Finder, played by a folder. The real Trash is never asked about, counted or touched.
private final class PretendFinder: Sendable {
    let folder: String
    let asks: Bool
    /// Whether it says what is in there, item by item.
    let tells: Bool
    let scripts = Mutex<[String]>([])
    /// Happens between two scripts.
    let meanwhile: @Sendable (String) -> Void

    init(_ folder: String, asks: Bool = false, tells: Bool = false, meanwhile: @escaping @Sendable (String) -> Void = { _ in }) {
        self.folder = folder
        self.asks = asks
        self.tells = tells
        self.meanwhile = meanwhile
    }

    var trash: EmptyTrash {
        EmptyTrash { script in
            self.scripts.withLock { $0.append(script) }
            self.meanwhile(script)
            let names = try Disk.children(of: self.folder)
            switch script {
            case EmptyTrash.lookScript:
                let sizes = names.compactMap { Stamp(self.folder + "/" + $0) }
                let known = sizes.filter { !$0.isFolder }.reduce(0) { $0 + $1.size }
                return .init(status: 0, output: "\(names.count)\n\(self.asks)\n\(Double(known) / 1024)\n\(sizes.count(where: \.isFolder))\n" + (self.tells ? names.map { name in
                    Stamp(self.folder + "/" + name).map { $0.isFolder ? "missing value" : "\($0.size)" } ?? "?"
                }.joined(separator: "\n") + "\n" + names.map { "file:///trash/\($0)" }.joined(separator: "\n") : ""), errors: "")
            case EmptyTrash.emptyScript:
                for name in names where Stamp(self.folder + "/" + name)?.isLocked == false { try FileManager.default.removeItem(atPath: self.folder + "/" + name) }
                return .init(status: 0, output: "", errors: "")
            case EmptyTrash.namesScript:
                return .init(status: 0, output: ([String(names.count)] + names.prefix(5)).joined(separator: "\n") + "\n", errors: "")
            default: return .init(status: 1, output: "", errors: "unknown script")
            }
        }
    }
}

@Suite struct EmptyTrashTests {
    private func filled() throws -> TempFolder {
        let temp = try TempFolder()
        try temp.folder("trash/folder")
        try temp.file("trash/a", bytes: 2048)
        try temp.file("trash/folder/b", bytes: 10)
        return temp
    }

    @Test func askedThenEmptied() throws {
        let temp = try filled(), finder = PretendFinder(temp.path + "/trash"), trash = finder.trash
        let contents = try trash.look()
        #expect(contents == .init(count: 2, size: 2048, isSizeComplete: false, finderAsksToo: false))
        let question = try #require(trash.question(about: contents))
        #expect(question.defaultButton == .cancel)
        #expect(question.message.hasPrefix("2 items (at least 2 kB) will be deleted for good. This can’t be undone"))
        // No is no, and nothing has happened by asking.
        #expect(question.answered(.cancel) == nil)
        #expect(try Disk.children(of: temp.path + "/trash").count == 2)
        #expect(!finder.scripts.withLock { $0 }.contains(EmptyTrash.emptyScript))
        #expect(try trash.empty(#require(question.answered(.empty))) == .empty)
        #expect(try Disk.children(of: temp.path + "/trash").isEmpty)
        #expect(trash.question(about: try trash.look()) == nil)
    }

    @Test func whatStaysIsSaid() throws {
        let temp = try filled(), trash = PretendFinder(temp.path + "/trash", asks: true).trash
        chflags(temp.path + "/trash/a", UInt32(UF_IMMUTABLE))
        let question = try #require(trash.question(about: try trash.look()))
        #expect(question.message.hasSuffix("Finder will ask once more."))
        let outcome = try trash.empty(#require(question.answered(.empty)))
        #expect(outcome == .stayed(count: 1, names: ["a"]))
        #expect(outcome.message == "1 item is still in the Trash: “a”. They may be locked or in use.")
        #expect(EmptyTrash.Outcome.empty.message == nil)
    }

    @Test func whatCameLaterWasNotAgreedTo() throws {
        let temp = try filled(), path = temp.path + "/trash", trash = PretendFinder(path).trash
        let consent = try #require(trash.question(about: try trash.look())?.answered(.empty))
        try temp.file("trash/later")
        #expect(throws: EmptyTrash.Failure.changed(.init(count: 3, size: 2048, isSizeComplete: false, finderAsksToo: false))) { try trash.empty(consent) }
        #expect(try Disk.children(of: path).count == 3)
    }

    /// As many as before, and still not the same.
    @Test(arguments: [true, false]) func oneForAnotherWasNotAgreedTo(_ tells: Bool) throws {
        let temp = try filled(), path = temp.path + "/trash", finder = PretendFinder(path, tells: tells), trash = finder.trash
        let consent = try #require(trash.question(about: try trash.look())?.answered(.empty))
        try FileManager.default.removeItem(atPath: path + "/a")
        try temp.file("trash/other", bytes: tells ? 2048 : 2049)
        #expect { try trash.empty(consent) } throws: { if case .changed(let now) = $0 as? EmptyTrash.Failure { now.count == 2 } else { false } }
        #expect(try Disk.children(of: path) .sorted() == ["folder", "other"] && !finder.scripts.withLock { $0 }.contains(EmptyTrash.emptyScript))
        // The next question says why it comes, and its answer counts.
        let second = try #require(trash.question(about: try trash.look(), again: true))
        #expect(second.message.hasPrefix("Something else is in the Trash now. 2 items"))
        #expect(try trash.empty(#require(second.answered(.empty))) == .empty)
    }

    @Test func aFileOfTheSameNameIsAnother() throws {
        let temp = try filled(), path = temp.path + "/trash", trash = PretendFinder(path, tells: true).trash
        let consent = try #require(trash.question(about: try trash.look())?.answered(.empty))
        try FileManager.default.removeItem(atPath: path + "/a")
        try temp.file("trash/a", bytes: 5)
        #expect(throws: EmptyTrash.Failure.self) { try trash.empty(consent) }
        #expect(try Disk.children(of: path).count == 2)
    }

    @Test func whatIsGoneNeedsNoQuestion() throws {
        let temp = try filled(), path = temp.path + "/trash", trash = PretendFinder(path, tells: true).trash
        let consent = try #require(trash.question(about: try trash.look())?.answered(.empty))
        try FileManager.default.removeItem(atPath: path + "/a")
        #expect(try trash.empty(consent) == .empty)
    }

    /// Neither may an answer that was cut short or names one item twice pass for a full one.
    @Test func whatFinderSaysOfTheItems() throws {
        func look(_ output: String) throws -> EmptyTrash.Contents { try EmptyTrash { _ in .init(status: 0, output: output, errors: "") }.look() }
        #expect(try look("2\ntrue\n1\n1\n1024\nmissing value\nfile:///a\nfile:///b%0A/\n").items == ["file:///a": "1024", "file:///b%0A/": "missing value"])
        #expect(try look("2\ntrue\n1\n1\n1024\nmissing value\nfile:///a\n").items == nil)
        #expect(try look("2\ntrue\n1\n1\n1024\n5\nfile:///a\nfile:///a\n").items == nil)
    }

    @Test func refusals() throws {
        func failure(_ errors: String) -> EmptyTrash.Failure? {
            do { _ = try EmptyTrash { _ in .init(status: 1, output: "", errors: errors) }.look(); return nil } catch { return error as? EmptyTrash.Failure }
        }
        #expect(failure("execution error: Not authorized to send Apple events to Finder. (-1743)") == .notAllowed)
        #expect(failure("execution error: User canceled. (-128)") == .cancelled)
        #expect(failure("execution error: Odd.\n") == .failed("execution error: Odd."))
        func look(_ output: String) throws -> EmptyTrash.Contents { try EmptyTrash { _ in .init(status: 0, output: output, errors: "") }.look() }
        // As a German Mac writes it.
        #expect(try look("3\ntrue\n1,5E+3\n0\n") == .init(count: 3, size: 1_536_000 / 1024 * 1024, isSizeComplete: true, finderAsksToo: true))
        for nonsense in ["", "x\ntrue\n1\n0", "1\ntrue\n-5\n0", "1\ntrue\ninf\n0"] { #expect(throws: EmptyTrash.Failure.self) { try look(nonsense) } }
    }

    /// Compiled, not run: that asks nobody anything.
    @Test(arguments: [EmptyTrash.lookScript, EmptyTrash.emptyScript, EmptyTrash.namesScript]) func theScriptsAreValid(_ script: String) throws {
        let temp = try TempFolder()
        #expect(try shell(["/usr/bin/osacompile", "-o", temp.path + "/x.scpt", "-e", script]).status == 0)
    }
}
