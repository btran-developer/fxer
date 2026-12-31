import Foundation
import Testing
@testable import FXCore

/// The setting is tried in a preferences domain of its own. The shared one, which all apps read, is never touched.
@Suite struct FileViewerTests {
    /// Kept in a temporary folder: preferences also go by a path.
    private final class Domain {
        let temp: TempFolder
        var name: String { temp.path + "/shared" }
        init() throws { temp = try TempFolder() }
        var setting: FileViewerSetting { FileViewerSetting(own: "dev.btran.fxer", notes: UserDefaults(suiteName: temp.path + "/notes")!, domain: name) }
        func set(_ value: Any?) {
            CFPreferencesSetValue("NSFileViewer" as CFString, value as CFPropertyList?, name as CFString, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
            CFPreferencesSynchronize(name as CFString, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        }
    }

    @Test func onAndOffAgain() throws {
        let domain = try Domain(), setting = domain.setting
        #expect(!setting.isOn && setting.current == nil && !setting.wasReset)
        #expect(setting.turnOn() && setting.isOn && !setting.wasReset)
        #expect(domain.setting.isOn) // As another launch sees it.
        setting.turnOff()
        #expect(!setting.isOn && setting.current == nil && !setting.wasReset)
    }

    @Test func restoresAnotherApp() throws {
        let domain = try Domain(), setting = domain.setting
        domain.set("com.example.Commander")
        setting.turnOn()
        setting.turnOn() // Twice must not forget what was there first.
        #expect(setting.isOn)
        setting.turnOff()
        #expect(setting.current == "com.example.Commander")
    }

    @Test func noticesAReset() throws {
        let domain = try Domain(), setting = domain.setting
        setting.turnOn()
        domain.set("com.example.Commander")
        #expect(setting.wasReset && !setting.isOn)
        setting.turnOff() // Somebody else's choice by now.
        #expect(setting.current == "com.example.Commander" && !setting.wasReset)
        setting.turnOn()
        domain.set(nil)
        #expect(setting.wasReset)
        setting.forget()
        #expect(!setting.wasReset)
    }
}

@Suite struct RevealTests {
    @Test func foldersOpenAndFilesAreSelected() throws {
        let temp = try TempFolder()
        for name in ["a/b", "Tool.app/Contents"] { try temp.folder(name) }
        for name in ["a/one", "a/two", "three"] { try temp.file(name) }
        func plan(_ names: String...) -> [RevealPlan] { RevealPlan.make(for: names.map { temp.path + $0 }) }
        #expect(plan("/a/one", "/three", "/a/two") == [.init(folder: temp.path + "/a", names: ["one", "two"]), .init(folder: temp.path, names: ["three"])])
        #expect(plan("/a", "/gone") == [.init(folder: temp.path + "/a", names: [])])
        #expect(plan("/Tool.app") == [.init(folder: temp.path, names: ["Tool.app"])])
        #expect(RevealPlan.make(for: ["/"]) == [.init(folder: "/", names: [])])
    }

    @Test func sessions() throws {
        let temp = try TempFolder()
        try temp.folder("here")
        let tab = SavedSession.Tab(path: temp.path + "/here", style: .columns, selection: ["x"], scroll: 12), saved = SavedSession(windows: [.init(frame: "{{1, 2}, {3, 4}}", tabs: [tab], front: 0)])
        #expect(try JSONDecoder().decode(SavedSession.self, from: JSONEncoder().encode(saved)) == saved)
        #expect(SavedSession.place(for: tab) == tab)
        #expect(SavedSession.place(for: .init(path: temp.path + "/gone/deep", style: .columns, selection: ["x"], scroll: 1)) == .init(path: temp.path, style: .columns, selection: [], scroll: nil))
    }
}

@Suite struct AgentSkillTests {
    private let claude = Agent.known.first { $0.command == "claude" }!
    private let codex = Agent.known.first { $0.command == "codex" }!

    @Test func itGoesWhereTheAgentsLook() throws {
        let temp = try TempFolder(), skill = AgentSkill(home: temp.path)
        let first = temp.path + "/.claude/skills/fxer", second = temp.path + "/.agents/skills/fxer"
        #expect(skill.state(for: [claude]) == .missing)
        #expect(skill.install(for: [claude]) == nil && skill.state(for: [claude]) == .installed([first]) && !Disk.exists(temp.path + "/.agents"))
        // Another agent came later.
        #expect(skill.state(for: [claude, codex]) == .incomplete)
        #expect(skill.install(for: [claude, codex]) == nil && skill.state(for: [claude, codex]) == .installed([first, second]))
        #expect(skill.uninstall() == nil && skill.state(for: [claude, codex]) == .missing && !Disk.exists(first) && !Disk.exists(second))
        // The folders may be somebody else's, too.
        #expect(PathTools.isFolder(temp.path + "/.claude/skills"))
    }

    /// Half a skill would count as somebody else's, for ever.
    @Test func aFullDiskLeavesNothing() throws {
        struct Full: Error {}
        let temp = try TempFolder(), skill = AgentSkill(home: temp.path)
        try temp.folder(".claude")
        let problem = skill.install(for: [claude, codex]) { file in
            try file.write(contentsOf: Data("---".utf8))
            throw Full()
        }
        #expect(problem != nil && skill.state(for: [claude, codex]) == .missing)
        #expect(!Disk.exists(temp.path + "/.agents") && !Disk.exists(temp.path + "/.claude/skills") && Disk.exists(temp.path + "/.claude"))
        #expect(skill.install(for: [claude, codex]) == nil)
    }

    /// Without any agent it is ready for those that come.
    @Test func withoutAgents() throws {
        let temp = try TempFolder(), skill = AgentSkill(home: temp.path)
        #expect(skill.install(for: []) == nil && skill.state(for: []) == .installed([temp.path + "/.agents/skills/fxer"]))
    }

    @Test func leavesOthersAlone() throws {
        let temp = try TempFolder(), skill = AgentSkill(home: temp.path), folder = temp.path + "/.agents/skills/fxer", file = folder + "/SKILL.md"
        func isLeftAlone(_ text: String) -> Bool {
            let isTaken = skill.state(for: [codex]) == .taken(folder), refuses = skill.install(for: [codex]) != nil && skill.uninstall() != nil
            return isTaken && refuses && (try? String(contentsOfFile: file, encoding: .utf8)) == text
        }
        try temp.folder(".agents/skills/fxer")
        try Data("mine".utf8).write(to: URL(filePath: file))
        #expect(isLeftAlone("mine"))
        // Ours, and then changed by a person.
        let changed = AgentSkill.text.replacing("one on each line", with: "one by one")
        try Data(changed.utf8).write(to: URL(filePath: file))
        #expect(isLeftAlone(changed))
        // A link could lead anywhere.
        try FileManager.default.removeItem(atPath: folder)
        try temp.folder("elsewhere")
        try temp.link(".agents/skills/fxer", to: temp.path + "/elsewhere")
        #expect(skill.install(for: [codex]) != nil && skill.uninstall() != nil)
        #expect(try Disk.children(of: temp.path + "/elsewhere").isEmpty)
    }

    @Test func anEarlierFXersIsBroughtUpToDate() throws {
        let temp = try TempFolder(), skill = AgentSkill(home: temp.path), file = temp.path + "/.agents/skills/fxer/SKILL.md"
        try temp.folder(".agents/skills/fxer")
        try Data(AgentSkill.signed("what 0.8 said\n").utf8).write(to: URL(filePath: file))
        try temp.file(".agents/skills/fxer/notes.txt")
        #expect(skill.state(for: [codex]) == .incomplete && skill.install(for: [codex]) == nil)
        #expect(try String(contentsOfFile: file, encoding: .utf8) == AgentSkill.text)
        // What somebody put beside it stays, and so does its folder.
        #expect(skill.uninstall() == nil && !Disk.exists(file) && Disk.exists(temp.path + "/.agents/skills/fxer/notes.txt"))
    }

    /// What every agent's documentation asks for: the name of the folder, and a description on one line.
    @Test func itsHeadIsValid() throws {
        let lines = AgentSkill.text.split(separator: "\n", omittingEmptySubsequences: false)
        #expect(lines[0] == "---" && lines[1] == "name: \(AgentSkill.name)" && lines[3] == "---")
        let description = try #require(lines[2].wholeMatch(of: /description: (.+)/)?.1)
        #expect(description.count < 1024 && !description.contains(": ") && !description.contains(" #") && !description.contains("<"))
    }
}

@Suite struct ShellCommandTests {
    private func place() throws -> (TempFolder, ShellCommand, [String]) {
        let temp = try TempFolder()
        for folder in [".local/bin", ".cargo/bin", "bin", "app/FXer.app/Contents/Resources"] { try temp.folder(folder) }
        let script = temp.path + "/app/FXer.app/Contents/Resources/fxer"
        try FileManager.default.copyItem(atPath: #filePath.replacing("Tests/FXCoreTests/SystemTests.swift", with: "scripts/fxer"), toPath: script)
        return (temp, ShellCommand(script: script, home: temp.path), ["/usr/bin", temp.path + "/.cargo/bin", temp.path + "/bin", temp.path + "/.local/bin", temp.path + "/none"])
    }

    @Test func installAndRemove() throws {
        let (temp, command, path) = try place(), link = temp.path + "/.local/bin/fxer"
        #expect(command.state(path: path) == .ready(link))
        #expect(command.install(at: link) == nil && command.state(path: path) == .installed(link))
        #expect(command.install(at: link) != nil) // Never over something.
        #expect(command.uninstall(link) == nil && command.state(path: path) == .ready(link))
        #expect(command.state(path: ["/usr/bin", temp.path + "/.cargo/bin"]) == .noFolder)
    }

    @Test func leavesOthersAlone() throws {
        let (temp, command, path) = try place(), other = temp.path + "/bin/fxer"
        try temp.file("bin/fxer", bytes: 3)
        #expect(command.state(path: path) == .taken(other))
        #expect(command.uninstall(other) != nil && Disk.exists(other) && command.install(at: other) != nil)
        try FileManager.default.removeItem(atPath: other)
        try temp.link("bin/fxer", to: "/nowhere/fxer")
        #expect(command.state(path: path) == .taken(other) && command.uninstall(other) != nil && Disk.exists(other))
    }

    /// Until 0.5.0 it was called `fx`, which other tools are called too.
    @Test func takesTheOldNameBack() throws {
        let (temp, command, path) = try place(), old = temp.path + "/bin/fx", resources = temp.path + "/app/FXer.app/Contents/Resources"
        #expect(command.oldLink(in: path) == nil)
        try temp.link("bin/fx", to: "/other/FXer.app/Contents/Resources/fx")
        #expect(command.oldLink(in: path) == nil && command.replaceOld(old) != nil && Stamp(old) != nil)
        try FileManager.default.removeItem(atPath: old)
        try temp.file("bin/fx", bytes: 3)
        #expect(command.oldLink(in: path) == nil && command.replaceOld(old) != nil && Disk.exists(old))
        try FileManager.default.removeItem(atPath: old)
        try temp.link("bin/fx", to: resources + "/fx")
        #expect(command.oldLink(in: path) == old)
        // Another program has the new name: nothing changes.
        try temp.file("bin/fxer", bytes: 3)
        #expect(command.replaceOld(old) != nil && Stamp(old) != nil)
        try FileManager.default.removeItem(atPath: temp.path + "/bin/fxer")
        #expect(command.replaceOld(old) == nil && Stamp(old) == nil && command.state(path: path) == .installed(temp.path + "/bin/fxer"))
    }

    @Test func theScript() throws {
        let (temp, command, _) = try place(), link = temp.path + "/bin/fxer"
        _ = command.install(at: link)
        try temp.folder("work/a b")
        try temp.file("work/-n")
        try temp.file("work/it's $(x).txt")
        func run(_ arguments: String...) throws -> (status: Int32, output: String) {
            try shell(["/bin/sh", "-c", #"cd "$1" && shift && FXER_OPEN="printf %s|" exec "$@""#, "sh", temp.path + "/work", link] + arguments)
        }
        let app = PathTools.realPath(temp.path + "/app/FXer.app")!
        let start = "-a|\(app)|", here = PathTools.realPath(temp.path + "/work")!
        func lines(_ output: String) -> String { output.replacing(here, with: "~").replacing(temp.path + "/work", with: "~") }
        #expect(lines(try run().output) == start + "~|")
        #expect(lines(try run(".").output) == start + "~|")
        #expect(lines(try run("a b", "it's $(x).txt").output) == start + "~/a b|~/it's $(x).txt|")
        #expect(lines(try run("--", "-n").output) == start + "~/-n|")
        #expect(lines(try run("/usr").output) == start + "/usr|")
        #expect(lines(try run("show", "a b").output) == start + "~/a b|")
        #expect(lines(try run("show", "--", "-n").output) == start + "~/-n|")
        // A name by itself, and not the word.
        #expect(try run("show").status == 1)
        try temp.folder("work/show")
        try temp.folder("work/selection")
        #expect(lines(try run("show").output) == start + "~/show|")
        #expect(lines(try run("./selection").output) == start + "~/./selection|")
        #expect(lines(try run("./show").output) == start + "~/./show|")
        let missing = try run("nope")
        #expect(missing.status == 1 && missing.output == "")
        #expect(try run("nope", "a b").status == 1 && lines(try run("nope", "a b").output) == start + "~/a b|")
    }

    @Test func theSelection() throws {
        let (temp, command, _) = try place(), link = temp.path + "/bin/fxer", contents = temp.path + "/app/FXer.app/Contents"
        _ = command.install(at: link)
        func about(_ name: String, _ id: String) throws {
            try PropertyListSerialization.data(fromPropertyList: ["CFBundleName": name, "CFBundleIdentifier": id], format: .xml, options: 0).write(to: URL(filePath: contents + "/Info.plist"))
        }
        func run() throws -> (status: Int32, output: String) {
            let answer = try shell(["/bin/sh", "-c", #"HOME="$1" exec "$2" selection 2>&1"#, "sh", temp.path, link])
            return (answer.status, answer.output)
        }
        try about("FXer", "dev.btran.fxer")
        let shared = SharedSelection(in: temp.path + "/Library/Application Support/FXer")
        #expect(try run() == (1, "fxer: FXer is not open\n"))

        shared.write(.init(folder: "/work", paths: ["/work/a b.txt", #"/work/back\slash"#, "/work/ends in space ", "/work/größe"]))
        #expect(try run() == (0, "/work/a b.txt\n/work/back\\slash\n/work/ends in space \n/work/größe\n"))
        #expect(Stamp.mode(shared.path) == 0o600)
        // No name can pass for two.
        shared.write(.init(folder: "/work", paths: ["/work/x\n/etc/passwd"]))
        #expect(try run() == (0, "$'/work/x\\n/etc/passwd'\n"))
        shared.write(.init(folder: "/work", paths: []))
        #expect(try run() == (1, "fxer: nothing is selected in FXer. It shows /work\n"))
        shared.write(.init(folder: nil, paths: []))
        #expect(try run() == (1, "fxer: no window is open in FXer\n"))

        // Left behind by an FXer that crashed. The process is one that has just ended.
        let ended = Process()
        ended.executableURL = URL(filePath: "/usr/bin/true")
        try ended.run()
        ended.waitUntilExit()
        shared.write(.init(folder: "/work", paths: ["/work/old"]), process: ended.processIdentifier)
        #expect(try run() == (1, "fxer: FXer is not open\n"))

        // Or before the Mac was restarted, and its number belongs to another program now.
        shared.write(.init(folder: "/work", paths: ["/work/old"]), session: "another")
        #expect(try run() == (1, "fxer: FXer is not open\n"))
        shared.write(.init(folder: "/work", paths: ["/work/private"]))
        chmod(shared.path, 0)
        #expect(try run() == (1, "fxer: may not read \(shared.path)\n"))
        chmod(shared.path, 0o600)

        // A debug copy has a selection of its own.
        shared.write(.init(folder: "/work", paths: ["/work/daily"]))
        try about("FXer", "dev.btran.fxer.debug")
        #expect(try run() == (1, "fxer: FXer is not open\n"))
        let debug = SharedSelection(in: temp.path + "/Library/Application Support/FXer Debug")
        debug.write(.init(folder: "/work", paths: ["/work/debug"]))
        #expect(try run() == (0, "/work/debug\n"))
        debug.remove()
        #expect(Stamp(debug.path) == nil)
    }

    /// `fxer manual`, with the real pages, and without FXer.
    @Test func theManual() throws {
        let (temp, command, _) = try place(), link = temp.path + "/bin/fxer", contents = temp.path + "/app/FXer.app/Contents"
        _ = command.install(at: link)
        try PropertyListSerialization.data(fromPropertyList: ["CFBundleShortVersionString": "1.2.3"], format: .xml, options: 0).write(to: URL(filePath: contents + "/Info.plist"))
        func run(_ arguments: String...) throws -> (status: Int32, output: String) {
            let answer = try shell(["/bin/sh", "-c", #"cd "$1" && shift && exec "$@" 2>&1"#, "sh", temp.path, link, "manual"] + arguments)
            return (answer.status, answer.output)
        }
        func pages(_ arguments: String...) throws -> [String] {
            try shell([link, "manual"] + arguments).output.split(separator: "\n").filter { $0.hasPrefix("# ") }.map { String($0.dropFirst(2)) }
        }
        #expect(try run().status == 1 && run().output.hasPrefix("fxer: the manual is missing"))
        let docs = #filePath.replacing("Tests/FXCoreTests/SystemTests.swift", with: "docs"), folder = contents + "/Resources/Manual"
        try FileManager.default.copyItem(atPath: docs + "/manual", toPath: folder)
        try FileManager.default.copyItem(atPath: docs + "/features.md", toPath: folder + "/features.md")

        let list = try run(), manual = Manual.load(from: folder)
        #expect(list.status == 0 && list.output.hasPrefix("The manual of FXer 1.2.3.") && manual.topics.count > 50)
        // An agent gets no more than about 30,000 letters of a command to see.
        #expect(list.output.count < 15_000)
        for topic in manual.topics {
            #expect(list.output.contains("\n- \(topic.title)"), "\(topic.title) is not in the list")
            // By its title and as links write it: this page alone, and all of it.
            for name in [topic.title, topic.anchor] { #expect(try run(name) == (0, "# \(topic.title)\n\n\(topic.text)\n"), "\(name)") }
        }
        #expect(try pages("What FXer can't do yet") == ["What FXer can’t do yet"])
        #expect(try pages("how", "do", "I", "rename", "a", "file?").contains("Rename") && pages("bring back").contains("Undo and redo"))
        // Only in the text, and the search words are never shown.
        #expect(try pages("fingerprint") == ["Get Info"] && !run("fingerprint").output.contains("<!--"))
        #expect(try run("undo").output.contains("Also mentioned in:"))
        let many = try run("files")
        #expect(many.output.hasPrefix("Several pages") && many.output.count < 3_000)
        for nothing in ["bananas", "the", #"$(qqq) \ " ' .*["#] { #expect(try run(nothing).status == 1 && run(nothing).output.hasPrefix("fxer: the manual has no page"), "\(nothing)") }
    }

    private final class Heard: @unchecked Sendable {
        private let lock = NSLock()
        private var list: [SharedComments.Request] = []
        var all: [SharedComments.Request] { lock.withLock { list } }
        func add(_ new: [SharedComments.Request]) { lock.withLock { list += new } }
        /// The script ends as soon as its request is taken, which is a moment before it is read and noted here.
        func all(once count: Int) -> [SharedComments.Request] {
            for _ in 0..<500 where all.count < count { usleep(20_000) }
            return all
        }
    }

    /// `fxer review`, with a stand-in for FXer that hands the comments over.
    @Test func theComments() throws {
        let (temp, command, _) = try place(), link = temp.path + "/bin/fxer", contents = temp.path + "/app/FXer.app/Contents"
        let work = try #require(PathTools.realPath(temp.path)) + "/work"
        _ = command.install(at: link)
        try PropertyListSerialization.data(fromPropertyList: ["CFBundleName": "FXer", "CFBundleIdentifier": "dev.btran.fxer"], format: .xml, options: 0).write(to: URL(filePath: contents + "/Info.plist"))
        for folder in ["work/app/src", "work/app/inner", "work/apple"] { try temp.folder(folder) }
        func run(_ folder: String, _ arguments: String...) throws -> (status: Int32, output: String) {
            try shell(["/bin/sh", "-c", #"cd "$1" && HOME="$2" && export HOME && shift 2 && exec "$@" 2>&1"#, "sh", work + "/" + folder, temp.path, link, "review"] + arguments)
        }
        #expect(try run("app") == (1, "fxer: FXer is not open\n"))
        let shared = SharedComments(in: temp.path + "/Library/Application Support/FXer", requests: temp.path + "/requests"), root = work + "/app"
        let isMade = shared.makeFolder(), isMadeTwice = shared.makeFolder()
        #expect(isMade && !isMadeTwice)
        let also = "\nGive each answer to FXer as well, which shows it with my comment. Run this same command with the number and your words: fxer answer 1 'what you did'. Keep it to a sentence or two. With code or quotes in it, pipe it in: fxer answer 1 <<'END'\n"
        let message = "1. a.ts, line 3\n   > =x\\n|\n\n   Größer.\n"
        shared.write([.init(root: root, isNew: false, message: message), .init(root: root + "/inner", isNew: false, message: "inner\n")])
        #expect(Stamp.mode(shared.path) == 0o600)
        #expect(try run("app/src") == (0, message + also))
        #expect(try run("app/inner") == (0, "inner\n" + also))
        #expect(try run("apple", "../app") == (0, message + also))
        // Its name only begins the same.
        #expect(try run("apple") == (1, "fxer: there are no comments in FXer about the files in \(work)/apple\n"))
        #expect(try run("app", "nowhere") == (1, "fxer: no folder at nowhere\n"))

        // A worktree inside the project, as Claude Code makes them: what is said about the project isn't about the work there. A submodule has such a file, too, but belongs to it.
        for (folder, target) in [("night", "/x/.git/worktrees/night"), ("part", "/x/.git/modules/part")] {
            try temp.folder("work/app/.claude/worktrees/\(folder)/src")
            try Data("gitdir: \(target)\n".utf8).write(to: URL(filePath: root + "/.claude/worktrees/\(folder)/.git"))
        }
        let night = root + "/.claude/worktrees/night"
        #expect(try run("app/.claude/worktrees/night/src") == (1, "fxer: there are no comments in FXer about the files in \(night)/src\n"))
        #expect(try run("app/.claude/worktrees/part/src") == (0, message + also))
        shared.write([.init(root: root, isNew: false, message: message), .init(root: night, isNew: false, message: "night\n")])
        #expect(try run("app/.claude/worktrees/night/src") == (0, "night\n" + also))
        #expect(try run("app/src") == (0, message + also))

        // New ones: the script waits until FXer has noted how the files are.
        shared.write([.init(root: root, isNew: true, message: "Before\n")])
        // One for all that follows: a second one beside it would take some of the requests, now and then.
        let heard = Heard()
        let bell = FolderBell(shared.requests) {
            let requests = shared.takeRequests()
            if requests == [.init(root: root)] { shared.write([.init(root: root, isNew: false, message: "After\n")]) } else { heard.add(requests) }
        }
        #expect(bell != nil)
        #expect(try run("app") == (0, "After\n" + also))
        #expect(try Disk.children(of: shared.requests).isEmpty)

        // What an agent says about one of them. FXer gets it as it is, whatever is in it.
        func say(_ folder: String, _ arguments: String..., piping text: String = "") throws -> (status: Int32, output: String) {
            try shell(["/bin/sh", "-c", #"cd "$1" && HOME="$2" && export HOME && said="$3" && shift 3 && printf '%s' "$said" | "$@" 2>&1"#, "sh", work + "/" + folder, temp.path, text, link, "answer"] + arguments)
        }
        shared.write([.init(root: root, isNew: false, message: message, waiting: [2, 12]), .init(root: root + "/inner", isNew: false, message: "", waiting: [1]), .init(root: night, isNew: true, message: "night\n")])
        #expect(try say("app/src", "2", "It’s `done` $(now)", "\\n") == (0, "FXer shows your answer with comment 2\n"))
        #expect(try say("app", "12", piping: "First\nanswer 2\n") == (0, "FXer shows your answer with comment 12\n"))
        #expect(heard.all(once: 2) == [.init(root: root, answer: .init(number: 2, text: "It’s `done` $(now) \\n\n")), .init(root: root, answer: .init(number: 12, text: "First\nanswer 2\n"))])
        #expect(try say("app", "1", "x") == (1, "fxer: no comment here has the number 1. These wait for an answer: 2 12\n"))
        #expect(try say("app/.claude/worktrees/night", "2", "x") == (1, "fxer: no comment here waits for an answer\n"))
        #expect(try say("apple", "2", "x") == (1, "fxer: there are no comments in FXer about the files in \(work)/apple\n"))
        #expect(try say("app", "src").output.hasPrefix("fxer: which comment?") && say("app", "2", piping: " \n").output.hasPrefix("fxer: what is your answer?"))
        #expect(try say("app", "2", String(repeating: "x", count: 2_001)).output.hasPrefix("fxer: the answer has 2001 characters, and FXer shows up to 2000.") && heard.all.count == 2)
        // Characters and not bytes, in whatever language the shell runs. Code keeps its empty lines, and the room at the beginning of each.
        let code = "  if a {\n\n\tb(\"$x\")\n  }", long = String(repeating: "ß", count: 2_000)
        for answer in [try say("app", "2", long), try say("app", "2", piping: code + "\n\n")] { #expect(answer == (0, "FXer shows your answer with comment 2\n")) }
        #expect(heard.all(once: 4).suffix(2) == [.init(root: root, answer: .init(number: 2, text: long + "\n")), .init(root: root, answer: .init(number: 2, text: code + "\n"))])
        // Settled but for an older one: nothing to read, though that can still be answered.
        #expect(try run("app/inner") == (1, "fxer: there are no comments in FXer about the files in \(root)/inner\n") && say("app/inner", "1", "x").status == 0)
        withExtendedLifetime(bell) {}

        // An agent that may not write there gets them all the same, and hears what is missing.
        shared.write([.init(root: root, isNew: true, message: "Before\n")])
        chmod(shared.requests, 0o500)
        let answer = try run("app").output
        chmod(shared.requests, 0o700)
        #expect(answer.hasPrefix("fxer: FXer could not note") && answer.hasSuffix("\nBefore\n"))
        shared.remove()
        #expect(Stamp(shared.path) == nil)
        withExtendedLifetime(bell) {}

        // Anybody can leave something there. Only a fresh request of a running script counts, and no link is followed.
        let own = SharedComments(in: temp.path, requests: temp.path + "/own"), me = "\(getpid())", request = own.requests + "/" + me
        #expect(own.makeFolder())
        func leave(_ name: String) throws { try Data("\(root)\n".utf8).write(to: URL(filePath: own.requests + "/" + name)) }
        try leave(me)
        #expect(own.takeRequests() == [.init(root: root)] && own.takeRequests() == [])
        try leave("notes")
        try leave("0" + me)
        // No process has this number.
        try leave("99999999")
        #expect(own.takeRequests() == [])
        #expect(try Disk.children(of: own.requests).sorted() == ["0" + me, "notes"].sorted())
        try leave(me)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -10)], ofItemAtPath: request)
        #expect(own.takeRequests() == [] && Stamp(request) == nil)
        symlink(own.requests + "/notes", request)
        #expect(own.takeRequests() == [] && Stamp(request) == nil && Stamp(own.requests + "/notes") != nil)
        // Something else is no wish to read them.
        for text in ["", "\n", "\(root)\nsettle 1\n", "\(root)\nanswer x\ny\n", "\(root)\nanswer 1"] {
            try Data(text.utf8).write(to: URL(filePath: request))
            #expect(own.takeRequests() == [] && Stamp(request) == nil, "\(text)")
        }
        let linked = SharedComments(in: temp.path, requests: temp.path + "/linked")
        try leave(me)
        symlink(own.requests, linked.requests)
        #expect(!linked.makeFolder() && linked.takeRequests() == [] && FolderBell(linked.requests) {} == nil && Stamp(request) != nil)
    }

    @Test func screenshots() throws {
        let temp = try TempFolder()
        #expect(Screenshots.folder(setting: nil, home: temp.path) == temp.path + "/Desktop")
        #expect(Screenshots.folder(setting: "~/gone", home: temp.path) == temp.path + "/Desktop")
        try temp.folder("shots")
        #expect(Screenshots.folder(setting: "~/shots/", home: temp.path) == temp.path + "/shots")
        let folder = temp.path + "/shots"
        #expect(try Screenshots.latest(in: folder) == nil)
        for (age, name) in ["photo.png", "newer.png", "older.png", "screen.mov"].enumerated() {
            try temp.file("shots/" + name)
            if name != "photo.png" { setxattr(folder + "/" + name, "com.apple.metadata:kMDItemIsScreenCapture", "x", 1, 0, 0) }
            try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: Double(-60 * (name == "screen.mov" ? 0 : age + 1)))], ofItemAtPath: folder + "/" + name)
        }
        #expect(try Screenshots.latest(in: folder) == folder + "/newer.png")
        #expect(throws: ListingError.notFound) { try Screenshots.latest(in: temp.path + "/gone") }
    }

    @Test func theShellsOwnPath() throws {
        let temp = try TempFolder(), shell = temp.path + "/shell"
        // A stand-in for a shell with a chatty start, so that nobody's own files run in a test.
        try Data("#!/bin/sh\necho welcome\nPATH=/one:/two:\"$PATH\"; export PATH\neval \"$4\"\n".utf8).write(to: URL(filePath: shell))
        chmod(shell, 0o755)
        #expect(ShellCommand.searchPath(shell: shell)?.prefix(2) == ["/one", "/two"])
        #expect(ShellCommand.searchPath(shell: "/usr/bin/true") == nil)
    }
}
