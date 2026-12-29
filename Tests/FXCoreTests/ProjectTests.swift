import Foundation
import Synchronization
import Testing
@testable import FXCore

private func write(_ temp: TempFolder, _ path: String, _ text: String = "x\n") throws {
    if let parent = PathTools.parent(of: "/" + path), parent != "/" { try temp.folder(String(parent.dropFirst())) }
    try Data(text.utf8).write(to: URL(filePath: temp.path + "/" + path))
}

@Suite struct DetectionTests {
    @Test(arguments: [
        (["package.json", "pnpm-lock.yaml"], "Node · pnpm"), (["package.json", "yarn.lock"], "Node · yarn"), (["package.json", "bun.lock"], "Node · bun"),
        (["package.json", "bun.lockb"], "Node · bun"), (["package.json", "package-lock.json"], "Node · npm"), (["Package.swift"], "Swift"), (["App.xcodeproj"], "Swift"),
        (["Cargo.toml"], "Rust"), (["go.mod"], "Go"), (["pyproject.toml"], "Python"), (["requirements.txt"], "Python"), (["pom.xml"], "Java · Maven"),
        (["build.gradle.kts"], "Java · Gradle"), (["Gemfile"], "Ruby"), (["App.csproj"], ".NET"), (["All.sln"], ".NET"), (["compose.yaml"], "Docker"),
        (["Makefile"], "Make"), (["justfile"], "just"),
    ]) func stacks(names: [String], title: String) { #expect(Stack.detect(in: names).map(\.title) == [title]) }

    @Test func severalAndNone() {
        #expect(Stack.detect(in: ["Makefile", "docker-compose.yml", "package.json"]).map(\.family) == [.node, .docker, .make])
        #expect(Stack.detect(in: ["readme.md", "package-lock.json", "packages.json"]).isEmpty)
    }

    @Test func severalLanguagesInOneRepository() throws {
        let temp = try TempFolder()
        for path in ["repo/api/Cargo.toml", "repo/web/package.json", "repo/node_modules/x/go.mod", "repo/go.mod", "repo/.hidden/Gemfile", "loose/api/Cargo.toml"] { try write(temp, path) }
        #expect(Stack.overview(of: temp.path + "/repo").map(\.family) == [.go])
        try git(temp.path + "/repo", "init", "-q")
        #expect(Stack.overview(of: temp.path + "/repo").map(\.family) == [.go, .rust, .node]) // Its own first, and nothing generated or hidden.
        #expect(Stack.overview(of: temp.path + "/loose").isEmpty)
    }

    @Test func monorepo() throws {
        let temp = try TempFolder()
        try write(temp, "repo/pnpm-lock.yaml")
        try write(temp, "repo/package.json", "{}")
        try write(temp, "repo/packages/web/package.json", #"{"scripts": {"dev": "vite"}}"#)
        try temp.folder("repo/packages/web/src/deep")
        try git(temp.path + "/repo", "init", "-q")
        let info = try #require(ProjectInfo.detect(at: temp.path + "/repo/packages/web/src/deep"))
        #expect(info.root == temp.path + "/repo" && info.packagePath == "packages/web" && info.name == "repo")
        #expect(info.stacks == [Stack(.node, tool: "pnpm")] && info.commands.map(\.line) == ["pnpm run dev"])
        #expect(ProjectInfo.detect(at: temp.path + "/repo")?.packagePath == nil)
        #expect(ProjectInfo.detect(at: temp.path + "/repo/.git/refs") == nil)
    }

    @Test func ordinaryFoldersAndHome() throws {
        let temp = try TempFolder()
        try write(temp, "home/package.json", "{}")
        try write(temp, "home/plain/a.txt")
        try temp.folder("home/odd/.git")
        #expect(ProjectInfo.detect(at: temp.path + "/home/plain", home: temp.path + "/home") == nil)
        #expect(ProjectInfo.detect(at: temp.path + "/home", home: temp.path + "/home") == nil)
        #expect(ProjectInfo.detect(at: temp.path + "/home/odd", home: temp.path + "/home") == nil)
        #expect(ProjectInfo.detect(at: temp.path, home: temp.path + "/home") == nil)
    }

    @Test func withoutGit() throws {
        let temp = try TempFolder()
        try write(temp, "app/Cargo.toml")
        try temp.folder("app/src")
        let info = try #require(ProjectInfo.detect(at: temp.path + "/app/src"))
        #expect(!info.isRepository && info.root == temp.path + "/app" && info.stacks.map(\.family) == [.rust])
    }

    @Test func worktreesAndSubmodules() throws {
        let temp = try TempFolder()
        let main = temp.path + "/main", lib = temp.path + "/lib"
        for path in ["main", "lib"] {
            try write(temp, path + "/a.txt")
            try git(temp.path + "/" + path, "init", "-q")
            try git(temp.path + "/" + path, "add", ".")
            try git(temp.path + "/" + path, "commit", "-qm", "x")
        }
        try git(main, "worktree", "add", "-q", temp.path + "/tree", "-b", "side")
        try git(main, "-c", "protocol.file.allow=always", "submodule", "add", "-q", lib, "vendor/lib")
        let tree = try #require(ProjectInfo.detect(at: temp.path + "/tree")), sub = try #require(ProjectInfo.detect(at: main + "/vendor/lib"))
        // The main one first, and one deleted without telling git not at all.
        try git(main, "worktree", "add", "-q", "--detach", temp.path + "/loose")
        try git(main, "worktree", "add", "-q", temp.path + "/lost", "-b", "lost")
        try FileManager.default.removeItem(atPath: temp.path + "/lost")
        // Nor another repository that somebody wrote in.
        try temp.folder("main/.git/worktrees/false")
        try write(temp, "main/.git/worktrees/false/gitdir", lib + "/.git\n")
        try write(temp, "main/.git/worktrees/false/HEAD", "ref: refs/heads/main\n")
        let all = Worktree.all(of: tree)
        #expect(all.map(\.name) == ["main", "loose", "tree"] && all.map(\.branch) == ["main", nil, "side"] && all.map(\.isMain) == [true, false, false])
        let same = Worktree.all(of: try #require(ProjectInfo.detect(at: main)))
        #expect(same.map(\.path) == all.map(\.path) && same.map(\.isCurrent) == [true, false, false] && all.map(\.isCurrent) == [false, false, true] && Worktree.all(of: sub).isEmpty)
        #expect(tree.checkout == .worktree && sub.checkout == .submodule && ProjectInfo.detect(at: main)?.checkout == .ordinary)
        #expect(tree.gitFolders.count == 2 && sub.gitFolders.count == 1 && (tree.gitFolders + sub.gitFolders).allSatisfy(PathTools.isFolder))
        #expect(GitStatus.load(tree.root)?.branch == "side")
        #expect(GitStatus.load(sub.root)?.commit != nil)
    }

    /// Where agents put them, and how they name them.
    @Test func worktreesMadeByAgents() throws {
        let temp = try TempFolder(), home = temp.path, main = home + "/dev/hangar"
        try write(temp, "dev/hangar/a.txt")
        try git(main, "init", "-q", "-b", "main")
        try git(main, "add", ".")
        try git(main, "commit", "-qm", "x")
        let project = try #require(ProjectInfo.detect(at: main, home: home))
        func all() -> [Worktree] { Worktree.all(of: project, home: home) }
        #expect(all().isEmpty)

        try temp.folder(".codex/worktrees/ab12")
        try temp.folder(".codex/worktrees/cd34")
        try git(main, "worktree", "add", "-q", "--detach", home + "/.codex/worktrees/cd34/hangar")
        try git(main, "worktree", "add", "-q", "--detach", home + "/.codex/worktrees/ab12/hangar")
        try git(main, "worktree", "add", "-q", "-b", "agent/fix", ".claude/worktrees/fix")
        try git(main, "worktree", "lock", ".claude/worktrees/fix")
        try git(main, "worktree", "add", "-q", "--detach", home + "/.codex/gone")
        try FileManager.default.removeItem(atPath: home + "/.codex/gone")

        let commit = try #require(GitStatus.load(main)?.commit)
        #expect(all().map(\.name) == ["hangar", "fix", "hangar", "hangar"])
        #expect(all().map(\.location) == ["~/dev/hangar", ".claude/worktrees/fix", "~/.codex/worktrees/ab12/hangar", "~/.codex/worktrees/cd34/hangar"])
        #expect(all().map(\.checkedOut) == ["main", "agent/fix", "at " + commit.prefix(7), "at " + commit.prefix(7)])
        // The same from inside one of them, with the main one still named by its place.
        let inside = try #require(ProjectInfo.detect(at: main + "/.claude/worktrees/fix", home: home))
        #expect(inside.checkout == .worktree && Worktree.all(of: inside, home: home).map(\.location) == all().map(\.location))
        #expect(Worktree.all(of: inside, home: home).map(\.isCurrent) == [false, true, false, false])

        // To the main folder it is one entry, as git has it, however much happens in there.
        for number in 0..<20 { try write(temp, "dev/hangar/.claude/worktrees/fix/new\(number).txt") }
        #expect(GitStatus.load(main)?.changeCount == 1 && GitStatus.load(inside.root)?.changeCount == 20)
        try write(temp, "dev/hangar/.git/info/exclude", ".claude/worktrees/\n")
        #expect(GitStatus.load(main)?.changeCount == 0)
    }

    @Test func longLocationsKeepBothEnds() {
        let long = Worktree(path: "/x", branch: nil, commit: nil, location: "~/" + String(repeating: "deep/", count: 30) + "hangar", isMain: false, isCurrent: false)
        #expect(long.shortLocation.count == 52 && long.shortLocation.hasPrefix("~/deep/") && long.shortLocation.hasSuffix("/hangar") && long.checkedOut == "No branch")
    }

    /// The very first one, while a project is open: its folder appears before it is complete.
    @Test func aNewWorktreeIsNoticed() async throws {
        let temp = try TempFolder(), main = temp.path + "/main"
        try write(temp, "main/a.txt")
        try git(main, "init", "-q")
        try git(main, "add", ".")
        try git(main, "commit", "-qm", "x")
        let project = try #require(ProjectInfo.detect(at: main)), seen = Mutex<[Int]>([])
        let watcher = FolderWatcher(path: main + "/.git", isRelevant: Worktree.isNoted) { _ in
            let count = Worktree.all(of: project).count
            seen.withLock { $0.append(count) }
        }
        try await Task.sleep(for: .milliseconds(400))
        func wait(for count: Int) async throws { for _ in 0..<100 where seen.withLock({ $0.last }) != count { try await Task.sleep(for: .milliseconds(50)) } }
        try git(main, "worktree", "add", "-q", "--detach", temp.path + "/one")
        try await wait(for: 2)
        #expect(seen.withLock { $0.last } == 2)
        try git(main, "worktree", "add", "-q", "--detach", temp.path + "/two")
        try await wait(for: 3)
        #expect(seen.withLock { $0.last } == 3)
        try git(main, "worktree", "remove", temp.path + "/one")
        try await wait(for: 2)
        #expect(seen.withLock { $0.last } == 2)
        withExtendedLifetime(watcher) {}
    }

    @Test func whatIsInsideAnAgentsWorktree() {
        #expect(Worktree.isInsideOne(".claude/worktrees/fix/src/a.txt") && Worktree.isInsideOne("sub/.claude/worktrees/fix/a"))
        #expect(!Worktree.isInsideOne(".claude/worktrees/fix") && !Worktree.isInsideOne(".claude/worktrees") && !Worktree.isInsideOne(".claude/settings.json") && !Worktree.isInsideOne("worktrees/a/b/c"))
        #expect(Worktree.isNoted(at: "worktrees") && Worktree.isNoted(at: "worktrees/fix") && !Worktree.isNoted(at: "worktrees/fix/logs") && !Worktree.isNoted(at: "refs"))
    }

    /// A pipe called package.json would block a careless reader for good.
    @Test func aPipeIsNotRead() throws {
        let temp = try TempFolder()
        #expect(mkfifo(temp.path + "/package.json", 0o644) == 0)
        #expect(ProjectInfo.detect(at: temp.path)?.commands.isEmpty == true)
    }
}

@Suite struct RunTests {
    @Test func scriptsInTheirOrder() {
        let text = #"{"name": "test", "scripts": {"dev": "vite", "build": "tsc && vite build", "a": "x", "n": 5}, "test": "no"}"#
        #expect(RunCommand.scripts(inPackageFile: text).map(\.name) == ["dev", "build", "a"])
        for bad in ["", "[]", "{", #"{"scripts": []}"#] { #expect(RunCommand.scripts(inPackageFile: bad).isEmpty) }
    }

    @Test func makeTargets() {
        let text = """
        CC = gcc
        URL := http://x:80
        .PHONY: all clean
        all: build test
        build test: deps
        \techo hi: there
        %.o: %.c
        out/x.o: x.c
        $(BAD): x
        -rf: x
        clean::
        CFLAGS ?= -O2
        """
        #expect(RunCommand.targets(inMakefile: text) == ["all", "build", "test", "clean"])
    }

    @Test func justRecipes() {
        let text = """
        set shell := ["zsh", "-c"]
        version := "1"
        # builds
        build target="all": deps
          echo {{target}}
        deps:
        deploy where:
        _hidden:
        [private]
        secret:
        @quiet:
        alias b := build
        """
        #expect(RunCommand.recipes(inJustfile: text) == ["build", "deps", "quiet"])
    }

    static let hostile = [
        "a'b", "a\"b", "a;touch RAN", "a && touch RAN", "$(touch RAN)", "`touch RAN`", "a|touch RAN", "a\\", "*", "a b", "~", "!!", "#x", "a>RAN", "é", "'; touch RAN; '", "${IFS}", "a=b", "a\u{27}\u{5c}",
    ]

    /// Runs the very script a terminal would get, with a stand-in for npm that writes down its arguments.
    @Test(arguments: hostile, ["/bin/zsh", "/bin/bash"]) func namesStayNames(name: String, shell: String) throws {
        let temp = try TempFolder(), project = temp.path + "/it's $(touch RAN); here"
        try FileManager.default.createDirectory(atPath: project, withIntermediateDirectories: true)
        try temp.folder("home")
        try temp.folder("bin")
        try Data("#!/bin/sh\nfor a; do printf '%s\\0' \"$a\"; done > '\(temp.path)/arguments'\npwd > '\(temp.path)/folder'\n".utf8).write(to: URL(filePath: temp.path + "/bin/npm"))
        chmod(temp.path + "/bin/npm", 0o755)
        let command = RunCommand(["npm", "run", name], in: project, source: "package.json")
        #expect(command.isSafe)
        // Ends there, where a terminal would show a prompt.
        let script = try #require(RunPlan.script(for: command, shell: shell)).replacing("exec \(shell) -l\n", with: "")
        let path = try RunPlan.write(script, in: temp.path)
        try FXCoreTests.shell(["/usr/bin/env", "-i", "HOME=\(temp.path)/home", "ZDOTDIR=\(temp.path)/home", "PATH=\(temp.path)/bin:/usr/bin:/bin", "BASH_SILENCE_DEPRECATION_WARNING=1", "/bin/sh", "-c",
                               "echo 'export PATH=\(temp.path)/bin:/usr/bin:/bin' | tee $HOME/.zshrc $HOME/.bash_profile > /dev/null; exec \"$0\" -li \"$1\"", shell, path])
        let got = try String(contentsOfFile: temp.path + "/arguments", encoding: .utf8)
        #expect(got == "run\0\(name)\0")
        #expect(try String(contentsOfFile: temp.path + "/folder", encoding: .utf8).hasSuffix("/it's $(touch RAN); here\n"))
        #expect(!Disk.exists(path)) // It removes itself.
        let left = FileManager.default.enumerator(atPath: temp.path)!.compactMap { $0 as? String }
        #expect(!left.contains { PathTools.name(of: $0) == "RAN" }, "\(left)")
    }

    @Test(arguments: ["-rf", "--script-shell=/tmp/x", "", "a\nb", "a\u{1b}[2J", "a\u{202E}b", "a\0b", "a\rb", String(repeating: "x", count: 300)]) func namesThatAreRefused(name: String) {
        let command = RunCommand(["npm", "run", name], in: "/p", source: "package.json")
        #expect(!command.isSafe && RunPlan.script(for: command, shell: "/bin/zsh") == nil)
        #expect(!command.title.unicodeScalars.contains(where: SmallFile.isTricky))
    }

    @Test func terminals() {
        func plan(_ id: String) -> RunPlan? { KnownApp.all.first { $0.id == id }?.runPlan }
        #expect(plan("com.apple.Terminal") == .openScript && plan("com.mitchellh.ghostty") == .openScript)
        #expect(plan("dev.warp.Warp-Stable") == .copyInstead)
        #expect(plan("net.kovidgoyal.kitty") == .run(tool: "Contents/MacOS/kitty", before: []))
        #expect(RunPlan.shell("/opt/homebrew/bin/fish") == nil && RunPlan.shell("/bin/zsh") == "/bin/zsh")
    }
}

@Suite struct StatusTests {
    @Test func parsing() {
        let h = "100644 100644 100644 aaaa bbbb"
        let text = ["# branch.oid abc123", "# branch.head feature/x y", "# branch.upstream origin/x", "# branch.ab +2 -13",
                    "1 .M N... \(h)  lead ing.txt", "1 A. N... \(h) neu\nzeile", "1 AM N... \(h) both", "1 .D N... \(h) gone/deep/x", "2 R. N... \(h) R100 new name", "old name",
                    "u UU N... 1 2 3 4 a b c clash", "? src/\u{301}x", "? nested/", "! node_modules/", "! a.log"].joined(separator: "\0") + "\0"
        let status = GitStatus.parse(text)
        #expect(status.branch == "feature/x y" && status.commit == "abc123" && status.ahead == 2 && status.behind == 13)
        #expect(status.mark(" lead ing.txt") == .modified && status.mark("neu\nzeile") == .added && status.mark("both") == .added)
        #expect(status.mark("gone/deep/x") == .deleted && status.hasChanges(below: "gone") && status.hasChanges(below: "gone/deep") && !status.hasChanges(below: "gon"))
        #expect(status.changes.first { $0.path == "new name" }?.original == "old name")
        #expect(status.mark("clash") == .conflicted && status.mark("src/\u{301}x") == .untracked && status.mark("nested") == .untracked)
        #expect(status.isIgnored("node_modules/a/b") && status.isIgnored("a.log") && !status.isIgnored("node_modules2"))
        #expect(status.changeCount == 8 && status.changes.count == 9)
        #expect(GitStatus.parse("# branch.oid (initial)\0# branch.head (detached)\0").commit == nil)
        #expect(GitStatus.parse("1 broken\0u\0#\0\0").changes.isEmpty)
    }

    private func sample() throws -> TempFolder {
        let temp = try TempFolder()
        try git(temp.path, "init", "-q")
        try write(temp, ".gitignore", "node_modules\n*.log\n")
        for name in ["keep.txt", "edit me.txt", "-dash", "del.txt", "old.txt", "build/tracked.txt", "é/ü.txt"] { try write(temp, name, "one\ntwo\nthree\n") }
        try git(temp.path, "add", ".")
        try git(temp.path, "commit", "-qm", "x")
        try write(temp, "node_modules/p/index.js")
        return temp
    }

    @Test func aRealOne() throws {
        let temp = try sample()
        #expect(GitStatus.load(temp.path)?.changes.isEmpty == true)
        try write(temp, "edit me.txt", "one\n2\nthree\n")
        try write(temp, "-dash", "x\n")
        try write(temp, "é/ü.txt", "x\n")
        try write(temp, "new\nline.txt")
        try FileManager.default.removeItem(atPath: temp.path + "/del.txt")
        try git(temp.path, "mv", "old.txt", "moved.txt")
        let status = try #require(GitStatus.load(temp.path))
        #expect(status.branch == "main" && status.changeCount == 6)
        #expect(status.mark("é/ü.txt") == .modified && status.mark("new\nline.txt") == .untracked && status.mark("moved.txt") == .renamed)
        #expect(status.isIgnored("node_modules") && status.trackedGenerated == ["build"])

        func diff(_ path: String) -> Diff? { status.changes.first { $0.path == path }.flatMap { Diff.load($0, in: temp.path) } }
        #expect(diff("edit me.txt")?.lines.filter { $0.kind != .context }.map(\.text) == ["", "two", "2"])
        #expect(diff("edit me.txt")?.lines.first { $0.kind == .added }?.new == 2)
        #expect(diff("-dash")?.removed == 3 && diff("del.txt")?.removed == 3 && diff("é/ü.txt")?.added == 1)
        #expect(diff("moved.txt")?.lines.isEmpty == true) // Moved, not changed.
        #expect(!Disk.exists(temp.path + "/.git/index.lock"))
    }

    /// Looking must not change anything in .git, or the watcher would never come to rest.
    @Test func leavesNoTrace() throws {
        let temp = try sample()
        try write(temp, "keep.txt", "one\ntwo\nthree\n") // Same content, new date: git would like to refresh its index.
        func stamps() throws -> [String] { try shell(["/usr/bin/find", temp.path + "/.git", "-exec", "/usr/bin/stat", "-f", "%N %m %c %z", "{}", "+"]).output.split(separator: "\n").map(String.init).sorted() }
        let before = try stamps()
        try #require(GitStatus.load(temp.path) != nil)
        #expect(try stamps() == before)
    }

    @Test func oddDiffs() {
        let text = "diff --git a/x b/x\n--- a/x\n+++ b/x\n@@ -1,3 +1,3 @@ func a\n--- gone\n+++ came\n same\r\n-crlf\r\n+@@ -1 +1 @@\n\\ No newline at end of file\n@@ -9 +9,0 @@\n-x\n"
        let lines = Diff.parse(text).lines
        #expect(lines.map(\.text) == ["func a", "-- gone", "++ came", "same", "crlf", "@@ -1 +1 @@", "No newline at end of file", "", "x"])
        #expect(lines.last?.old == 9 && Diff.parse("Binary files a/x and b/x differ\n").isBinary)
    }

    /// Status and diff compare contents, which is where most of git's hooks into other programs are.
    @Test func aHostileRepositoryStillRunsNothing() throws {
        let temp = try sample(), outside = try TempFolder(), mark = outside.path + "/RAN", trap = outside.path + "/trap"
        try Data("#!/bin/sh\necho \"$0 $*\" >> '\(mark)'\ncat\n".utf8).write(to: URL(filePath: trap))
        chmod(trap, 0o755)
        for driver in ["evil", "a=b", "x.y", "Üb \"er"] {
            for key in ["clean", "smudge", "process"] { try git(temp.path, "config", "filter.\(driver).\(key)", trap) }
            try git(temp.path, "config", "filter.\(driver).required", "true")
        }
        for key in ["core.fsmonitor", "diff.external", "diff.evil.textconv", "diff.evil.command", "core.pager", "pager.status", "pager.diff", "core.alternateRefsCommand", "merge.evil.driver"] {
            try git(temp.path, "config", key, trap)
        }
        try git(temp.path, "config", "extensions.partialClone", "evil")
        try git(temp.path, "config", "remote.evil.url", "ext::\(trap)")
        try write(temp, ".gitattributes", "keep.txt filter=evil diff=evil\nedit* filter=a=b diff=evil\ndel.txt filter=x.y diff=evil\n* diff=evil\n")
        try write(temp, "keep.txt", "one\ntwo\nthree\n")
        try write(temp, "edit me.txt", "other\n")
        try write(temp, "del.txt", "other\n")
        try git(temp.path, "status")
        #expect(Disk.exists(mark)) // The traps work on ordinary git.
        try FileManager.default.removeItem(atPath: mark)
        try write(temp, "keep.txt", "one\ntwo\nthree\n")
        try write(temp, "edit me.txt", "again\n")

        let status = try #require(GitStatus.load(temp.path))
        // Its filter is never run, so nobody can say.
        #expect(status.mark("edit me.txt") == .unsure && status.mark("keep.txt") == nil && status.changes.first { $0.path == "edit me.txt" }?.section == .unsure)
        for change in status.changes {
            // Discarding lines reads what is staged.
            if let diff = Diff.load(change, in: temp.path), !diff.lines.isEmpty { _ = LineDiscard.make(.init(change, at: temp.path + "/" + change.path, in: temp.path, diff, rows: 0...diff.lines.count - 1)) }
        }
        #expect(!Disk.exists(mark), "\((try? String(contentsOfFile: mark, encoding: .utf8)) ?? "")")
    }

    /// Large files kept by Git LFS: told apart by their checksum, with the filter named but never run.
    @Test func largeFilesWithoutTheirFilter() throws {
        let temp = try TempFolder(), outside = try TempFolder(), mark = outside.path + "/RAN"
        try git(temp.path, "init", "-q")
        let content = String(repeating: "pixels", count: 1000)
        try write(temp, "same.bin", content)
        let sum = try shell(["/usr/bin/shasum", "-a", "256", temp.path + "/same.bin"]).output.prefix(64)
        let pointer = "version https://git-lfs.github.com/spec/v1\noid sha256:\(sum)\nsize \(content.utf8.count)\n"
        try write(temp, ".gitattributes", "*.bin filter=lfs diff=lfs merge=lfs -text\n*.odd filter=other\n")
        // As a real clone has it: pointers in git, contents on disk.
        for name in ["same.bin", "ed ited\n.bin", "resized.bin", "asis.bin", "x.odd"] { try write(temp, name, pointer) }
        try git(temp.path, "add", ".")
        try git(temp.path, "commit", "-qm", "x")
        for key in ["clean", "smudge", "process"] {
            for driver in ["lfs", "other"] { try git(temp.path, "config", "filter.\(driver).\(key)", "echo ran >> '\(mark)'; cat") }
        }
        try write(temp, "same.bin", content)
        try write(temp, "ed ited\n.bin", "P" + content.dropFirst())
        try write(temp, "resized.bin", content + "x")
        try write(temp, "x.odd", content)
        let status = try #require(GitStatus.load(temp.path))
        #expect(status.mark("same.bin") == nil && status.mark("asis.bin") == nil)
        #expect(status.mark("ed ited\n.bin") == .modified && status.mark("resized.bin") == .modified && status.mark("x.odd") == .unsure)
        #expect(status.changeCount == 2 && status.unsureCount == 1 && !Disk.exists(mark))
        // Known by now, and noticed when it changes.
        try write(temp, "same.bin", "Q" + content.dropFirst())
        #expect(GitStatus.load(temp.path)?.mark("same.bin") == .modified)
        #expect(LFSPointer("version https://git-lfs.github.com/spec/v1\noid sha256:12\nsize 1") == nil && LFSPointer("hello") == nil)
    }

    /// `core.worktree` could point at the home folder and have it listed.
    @Test func aRepositoryCannotLookElsewhere() throws {
        let temp = try sample(), other = try TempFolder()
        try other.file("private.txt")
        try git(temp.path, "config", "core.worktree", other.path)
        let status = try #require(GitStatus.load(temp.path))
        #expect(status.mark("private.txt") == nil && status.changes.isEmpty)
    }
}

@Suite struct QuietTests {
    private func find(_ folders: [String], _ stacks: [Stack], _ git: String? = nil, tracked: Set<String> = [], prefix: String = "") -> Set<String> {
        var status = git.map { GitStatus.parse($0) }
        status?.trackedGenerated = tracked
        return QuietFolders.find(in: folders, stacks: stacks, prefix: prefix, git: status)
    }

    @Test func needsEvidence() {
        #expect(find(["build", "node_modules", "src"], []) == [])
        #expect(find(["build", "node_modules", "src"], [Stack(.node)]) == ["build", "node_modules"])
        #expect(find(["target", "build"], [Stack(.rust)]) == ["target"])
        // Ignored by git, wherever it is. But ignored alone does not make it generated.
        #expect(find(["build", "private"], [], "! a/build/\0! a/private/\0", prefix: "a/") == ["build"])
        // Tracked: someone put it there on purpose.
        #expect(find(["build", "dist"], [Stack(.node)], "", tracked: ["build"]) == ["dist"])
    }

    @Test func usefulDotfiles() {
        for name in [".env", ".env.local", ".github", ".gitignore", ".vscode", ".eslintrc.json"] { #expect(QuietFolders.isUsefulHidden(name)) }
        for name in [".DS_Store", ".git", ".zsh_history", ".Trashes"] { #expect(!QuietFolders.isUsefulHidden(name)) }
    }

    @Test func sizes() throws {
        let temp = try TempFolder()
        try temp.folder("a/b")
        try temp.file("a/one", bytes: 1_000_000)
        try FileManager.default.linkItem(atPath: temp.path + "/a/one", toPath: temp.path + "/a/b/same")
        try temp.link("a/up", to: "..")
        let size = try #require(FolderSize.measure(temp.path + "/a"))
        #expect((1_000_000..<1_100_000).contains(size))
        #expect(FolderSize.measure(temp.path + "/a/none") == 0)
    }
}

@Suite struct PreviewTests {
    private func kinds(_ source: String, _ file: String) -> [String] {
        let units = Array(source.utf16)
        return Highlighter.spans(in: source, language: .of(fileName: file)).map { "\($0.kind) " + String(decoding: units[$0.range], as: UTF16.self) }
    }

    @Test func languages() {
        #expect(kinds("let é = \"a\\\"b\" // c", "a.swift") == ["keyword let", "string \"a\\\"b\"", "comment // c"])
        #expect(kinds("/* 1\n2 */ 3.5 x1 Foo", "a.ts") == ["comment /* 1\n2 */", "number 3.5", "type Foo"])
        #expect(kinds("echo a#b $HOME # c", "a.sh") == ["keyword echo", "sign $HOME", "comment # c"])
        #expect(kinds("{\"a\": \"b\", \"n\": -1}", "a.json") == ["key \"a\"", "string \"b\"", "key \"n\"", "number 1"])
        #expect(kinds("<a href=\"x\">t</a><!-- c -->", "a.html") == ["keyword <a", "key href", "string \"x\"", "keyword </a", "comment <!-- c -->"])
        #expect(kinds("name-x: 1 # c", "a.yml") == ["key name-x", "number 1", "comment # c"])
        #expect(kinds("def f(): # x", "a.py") == ["keyword def", "comment # x"])
        #expect(Language.of(fileName: "Makefile").name == "Makefile" && Language.of(fileName: "x.unknown") == .plain && Language.of(fileName: ".env.local").name == "Configuration")
    }

    /// Unfinished things must neither crash nor run away.
    @Test func brokenSource() {
        for source in ["\"", "\"\\", "/*", "<", "<!--", "<a \"", "${", "$", "@", "'\\", "```"] {
            for file in ["a.swift", "a.sh", "a.html", "a.md", "a.json", "a.rb", "a.css"] {
                let spans = Highlighter.spans(in: source, language: .of(fileName: file))
                #expect(spans.allSatisfy { $0.range.upperBound <= source.utf16.count })
            }
        }
        let long = String(repeating: "\"\\", count: 200_000), begin = ContinuousClock.now
        _ = Highlighter.spans(in: long, language: .of(fileName: "a.swift"))
        #expect(ContinuousClock.now - begin < .seconds(3))
    }

    @Test func text() throws {
        func make(_ bytes: [UInt8], _ name: String = "a.txt", size: Int64? = nil) -> Result<PreviewText, PreviewText.Problem> { PreviewText.make(Data(bytes), name: name, size: size ?? Int64(bytes.count)) }
        #expect(try make(Array("a\r\nb\rc\n".utf8)).get().text == "a\nb\nc")
        #expect(try make([0xEF, 0xBB, 0xBF, 65]).get().text == "A")
        #expect(try make([0xFF, 0xFE, 65, 0]).get().text == "A")
        #expect(try make([65, 0xE2, 0x82], size: 9_000_000).get().text == "A") // Cut inside “€”.
        #expect(try make([0x63, 0xE9]).get().text == "cé")
        #expect(make([1, 0, 2]) == .failure(.binary) && make([65, 0xFF, 1]) == .failure(.binary))
        #expect(try make([]).get().lineCount == 1)
        #expect(try make(Array(String(repeating: "x", count: 9000).utf8)).get().text.count == 2001)
        let temp = try TempFolder()
        try temp.file("big.txt", bytes: 0)
        try Data(repeating: 65, count: 3_000_000).write(to: URL(filePath: temp.path + "/big.txt"))
        #expect(try PreviewText.load(temp.path + "/big.txt").get().notes.count == 1)
        #expect(PreviewText.load(temp.path) == .failure(.binary) && PreviewText.load(temp.path + "/no") == .failure(.missing))
    }

    /// Whoever points at line 5 must mean line 5 of the file.
    @Test func whoseLinesTheyAre() throws {
        func isOwn(_ text: String, _ name: String = "a.json") throws -> Bool { try PreviewText.make(Data(text.utf8), name: name, size: Int64(text.utf8.count)).get().hasOwnLines }
        let one = #"{"a":1,"b":2}"#, laidOut = "{\n  \"a\": 1,\n  \"b\": 2\n}"
        #expect(try !isOwn(one))
        #expect(try isOwn(laidOut + "\n\n"))
        #expect(try isOwn(laidOut.replacing("\n", with: "\r\n")))
        #expect(try !isOwn("\n" + laidOut))
        // Not valid, so it is shown as it is.
        #expect(try isOwn("{\n\"a\":"))
        #expect(try isOwn("a\r\nb\n", "a.txt"))
        #expect(try !isOwn("a\rb", "a.txt"))
    }

    @Test func json() {
        #expect(JSONLayout.format(#"{"b":1.10,"a":[],"c":{ },"d":[1,"x,{\"y"]}"#) == "{\n  \"b\": 1.10,\n  \"a\": [],\n  \"c\": {},\n  \"d\": [\n    1,\n    \"x,{\\\"y\"\n  ]\n}")
        #expect(JSONLayout.format("{a}") == nil && JSONLayout.format("5") == "5")
    }
}

@Suite struct RecentTests {
    @Test func newestFirstWithoutGenerated() throws {
        let temp = try TempFolder()
        for path in ["old.txt", "src/new.txt", "src/newer.txt", "node_modules/x.js"] { try write(temp, path) }
        for (name, age) in [("old.txt", 90_000.0), ("src/new.txt", 600), ("src/newer.txt", 60)] {
            try FileManager.default.setAttributes([.modificationDate: Date.now - age], ofItemAtPath: temp.path + "/" + name)
        }
        #expect(RecentFiles.find(in: temp.path, since: .now - 3600).map(\.path) == ["src/newer.txt", "src/new.txt"])
        #expect(RecentFiles.find(in: temp.path, since: .now - 100_000).count == 3)
        let gone = ChangedFile(path: "a/b.txt", original: nil, kind: .deleted, section: .staged).item(in: temp.path)
        #expect(gone.isDeleted && gone.location == "a" && gone.key == "1:a/b.txt")
    }
}

@Suite struct DiffColourTests {
    @Test func eachLineByItself() {
        let diff = Diff.parse("@@ -1,2 +1,2 @@ func f\n-/* open\n+let a = 1\n same\n")
        let text = Array(diff.lines.map(\.shown).joined(separator: "\n").utf16)
        let found = Highlighter.spans(in: diff, language: .of(fileName: "a.swift")).map { "\($0.kind) " + String(decoding: text[$0.range], as: UTF16.self) }
        #expect(found == ["comment ⋯ func f", "comment /* open", "keyword let", "number 1"])
    }
}
