import Foundation
import Testing
@testable import FXCore

@Suite struct FuzzyTests {
    private func best(_ query: String, _ names: [String]) -> [String] { FuzzyIndex(names).search(query).map { names[$0.index] } }

    @Test func order() {
        #expect(best("date", ["src/update.ts", "src/date.ts", "date/readme.md", "src/dates.ts"]) == ["src/date.ts", "src/dates.ts", "src/update.ts", "date/readme.md"])
        #expect(best("bwc", ["Sources/BrowserWindowController.swift", "abwxc.txt"]).first == "Sources/BrowserWindowController.swift")
        #expect(best("fo", ["a/very/long/folder/foo", "foo"]).first == "foo")
    }

    @Test func wordsInAnyOrderAndPaths() {
        let names = ["src/utils/date.ts", "test/utils/date.ts", "src/date.ts"]
        #expect(best("date test", names) == ["test/utils/date.ts"])
        #expect(best("src/ut", names).first == "src/utils/date.ts")
    }

    @Test func accentsCaseAndMisses() {
        #expect(best("da nang", ["Đà Nẵng.txt"]) == ["Đà Nẵng.txt"])
        #expect(best("ÉCLAIR", ["eclair"]) == ["eclair"])
        #expect(best("xyz", ["abc", "xy"]).isEmpty)
        #expect(best("", ["abc"]).isEmpty && best("  ", ["abc"]).isEmpty && best("a", []).isEmpty)
    }

    @Test func limitKeepsTheBest() {
        let names = (0..<10_000).map { "file\($0).txt" } + ["exact"]
        let index = FuzzyIndex(names)
        #expect(index.search("exact", limit: 3).first?.index == 10_000)
        #expect(index.search("file", limit: 7).count == 7)
        #expect(index.search("file", isCancelled: { true }).isEmpty)
    }

    @Test func habits() {
        var habits = FolderHabits()
        let now = Date(timeIntervalSince1970: 1_000_000_000)
        for _ in 0..<5 { habits.visit("/old/project", at: now.addingTimeInterval(-60 * 86_400)) }
        habits.visit("/new/project", at: now)
        habits.visit("/new/project", at: now)
        habits.visit("/new/other", at: now)
        #expect(habits.ranked(at: now) == ["/new/project", "/new/other", "/old/project"])
        #expect(habits.search("project", at: now) == ["/new/project", "/old/project"])
        // Letters scattered over a whole path are not a match.
        habits.visit("/private/tmp/ui-test.x/files/work", at: now)
        #expect(habits.search("utils", at: now).isEmpty)
        #expect(habits.search("work", at: now) == ["/private/tmp/ui-test.x/files/work"])
        for i in 0..<400 { habits.visit("/x/\(i)", at: now) }
        #expect(habits.habits.count <= 300 && habits.habits["/new/project"] != nil)
    }
}

@Suite struct WalkerTests {
    private func walk(_ root: String, hidden: Bool = false, personal: Bool = false, home: String = "/nobody") -> (paths: [String], summary: TreeWalker.Summary) {
        var paths: [String] = []
        let summary = TreeWalker(root: root, includesHidden: hidden, skipsPersonal: personal, home: home).walk { paths += $0.map(\.path); return true }
        return (paths, summary)
    }

    @Test func skipsGeneratedAndSaysSo() throws {
        let temp = try TempFolder()
        for folder in ["src/deep", ".git/objects", "node_modules/left-pad", "build/out", "plain/build", "App.app/Contents"] { try temp.folder(folder) }
        for file in ["package.json", "src/deep/a.ts", "node_modules/left-pad/b", "build/out/c", "plain/build/d", ".env", "App.app/Contents/x"] { try temp.file(file) }
        try temp.link("loop", to: ".")
        let (paths, summary) = walk(temp.path)
        #expect(paths == ["App.app", "loop", "package.json", "plain", "src", "plain/build", "src/deep", "plain/build/d", "src/deep/a.ts"])
        #expect(summary.skipped == [".git", "node_modules", "build"] && summary.isComplete)
        #expect(walk(temp.path, hidden: true).paths.contains(".env"))
    }

    @Test func leavesPersonalFoldersAlone() throws {
        let temp = try TempFolder()
        for folder in ["Library/x", "Documents/y", "code/z"] { try temp.folder(folder) }
        #expect(walk(temp.path, personal: true, home: temp.path).paths == ["code", "code/z"])
        #expect(walk(temp.path, home: temp.path).paths == ["Documents", "code", "Documents/y", "code/z"])
    }

    @Test func stops() throws {
        let temp = try TempFolder()
        try temp.folder("a/b/c")
        var count = 0
        let summary = TreeWalker(root: temp.path, includesHidden: false, skipsPersonal: false).walk { _ in count += 1; return false }
        #expect(count == 1 && !summary.isComplete)
    }

    @Test func projectRoots() throws {
        let temp = try TempFolder()
        for folder in ["repo/.git", "repo/pkg/src", "loose/src", "none"] { try temp.folder(folder) }
        try temp.file("repo/pkg/package.json")
        try temp.file("loose/go.mod")
        #expect(Project.root(of: temp.path + "/repo/pkg/src") == temp.path + "/repo")
        #expect(Project.root(of: temp.path + "/loose/src") == temp.path + "/loose")
        #expect(Project.root(of: temp.path + "/loose/src", home: temp.path + "/loose") == nil)
    }
}

@Suite struct FormatTests {
    static let nasty = [
        "/a/plain.txt", "/a b/c", "/it's/here", "/a\nb", "/tab\there", "-rf", "/$(touch x)/`id`", "/ünï/日本", "/a\\b", "/\"q\"", "/a;b&c|d",
        "/*?[x]", "/~x", "/esc\u{1b}[31m", "/'\n'", "/!bang", "/\u{85}next",
    ]

    /// The shells themselves are the judges.
    @Test(arguments: nasty) func shellReadsBackTheSamePath(path: String) throws {
        for shell in ["/bin/zsh", "/bin/bash"] {
            let escaped = PathFormats.shell(path)
            let output = try FXCoreTests.shell([shell, "-fc".replacingOccurrences(of: "f", with: shell == "/bin/zsh" ? "f" : ""), "printf %s \(escaped)"]).output
            #expect(output == (path.hasPrefix("-") ? "./" + path : path), "\(shell): \(escaped)")
            #expect(!escaped.contains("\n") && !escaped.contains("\u{1b}"))
        }
    }

    @Test func plainPathsStayPlain() {
        #expect(PathFormats.shell("/usr/local/bin") == "/usr/local/bin")
        #expect(PathFormats.shell("") == "''")
    }

    @Test func markdownAndRelative() {
        #expect(PathFormats.markdown(name: "a [b]_c.md", destination: "docs/a [b] (1).md") == "[a \\[b\\]\\_c.md](docs/a%20%5Bb%5D%20%281%29.md)")
        #expect(PathFormats.markdown(name: "a\nb", destination: "a\nb") == "[a b](a%0Ab)")
        #expect(PathFormats.relative("/a/b/c", to: "/a") == "b/c")
        #expect(PathFormats.relative("/ab", to: "/a") == nil)
        #expect(PathFormats.relative("/a", to: "/a") == ".")
        #expect(PathFormats.relative("/a", to: "/") == "a")
    }

    @Test(arguments: [
        ("src/a.swift:12:5", "/w/src/a.swift", 12, 5), ("/x/a.swift:7", "/x/a.swift", 7, nil), ("~/a b.c:3", "/me/a b.c", 3, nil),
        ("\"/a b/c.ts\":9", "/a b/c.ts", 9, nil), ("a.swift:12:5:", "/w/a.swift", 12, 5), ("file:///a%20b.c:4", "/a b.c", 4, nil), ("/a\\ b.c:4:1", "/a b.c", 4, 1),
    ] as [(String, String, Int, Int?)])
    func lines(input: String, path: String, line: Int, column: Int?) {
        #expect(FileLocation.readings(of: input, relativeTo: "/w", home: "/me").last == FileLocation(path: path, line: line, column: column))
    }

    @Test func literalColonsComeFirst() {
        #expect(FileLocation.readings(of: "/a:12", relativeTo: "/").map(\.path) == ["/a:12", "/a"])
        #expect(FileLocation.readings(of: "/a", relativeTo: "/") == [FileLocation(path: "/a")])
        #expect(FileLocation.readings(of: "/a:0", relativeTo: "/").count == 1)
        #expect(FileLocation.readings(of: " ", relativeTo: "/").isEmpty)
    }

    @Test func pathOrSearch() {
        for text in ["/a", "~", "~/x", "src/a", "..", "'a b'", "main.swift:12", "file:///x"] { #expect(FileLocation.looksLikePath(text), "\(text)") }
        for text in ["date", "new folder", "main.swift", "a:b"] { #expect(!FileLocation.looksLikePath(text), "\(text)") }
    }
}

@Suite struct GitTests {
    private func repository(remote: String? = "git@github.com:me/proj.git") throws -> TempFolder {
        let temp = try TempFolder()
        try git(temp.path, "init", "-q")
        try temp.folder("src dir")
        try temp.file("src dir/ä #1?.txt")
        try temp.file(":(top)odd")
        try git(temp.path, "add", ".")
        try git(temp.path, "commit", "-qm", "x")
        if let remote { try git(temp.path, "remote", "add", "origin", remote) }
        return temp
    }

    @Test(arguments: [
        "git@github.com:me/proj.git", "ssh://git@github.com/me/proj.git", "ssh://git@github.com:22/me/proj", "https://github.com/me/proj.git",
        "https://github.com/me/proj/", "https://user:ghp_secret@github.com/me/proj.git", "https://ghp_secret@GitHub.com/me/proj", "git://github.com/me/proj.git",
        "github.com:me/proj.git", "ssh://git@ssh.github.com:443/me/proj.git",
    ]) func remotes(address: String) {
        #expect(GitHubLink.repository(fromRemote: address) == .init(owner: "me", name: "proj"))
    }

    @Test(arguments: [
        "git@gitlab.com:me/proj.git", "https://github.com.evil.com/me/proj", "https://evil.com/github.com/me/proj", "https://evil.com/@github.com/me/proj",
        "https://github.com/me", "https://github.com/me/proj/extra", "/local/github.com:me/proj", "https://github.com/me/..", "ext::sh -c x", "",
        "https://github.com/me/pr oj",
    ]) func notGitHub(address: String) { #expect(GitHubLink.repository(fromRemote: address) == nil) }

    @Test func links() throws {
        let temp = try repository(remote: "https://user:ghp_secret@github.com/me/proj.git")
        #expect(GitHubLink.make(for: temp.path + "/src dir/ä #1?.txt", isFolder: false).map { $0.precomposedStringWithCanonicalMapping }
            == .success("https://github.com/me/proj/blob/main/src%20dir/\(PathFormats.urlPath("ä"))%20%231%3F.txt"))
        #expect(GitHubLink.make(for: temp.path + "/src dir", isFolder: true) == .success("https://github.com/me/proj/tree/main/src%20dir"))
        #expect(GitHubLink.make(for: temp.path, isFolder: true) == .success("https://github.com/me/proj/tree/main"))
        #expect(GitHubLink.make(for: temp.path + "/:(top)odd", isFolder: false) == .success("https://github.com/me/proj/blob/main/%3A%28top%29odd"))
        try git(temp.path, "checkout", "-qb", "feature/x#1")
        #expect(GitHubLink.make(for: temp.path, isFolder: true) == .success("https://github.com/me/proj/tree/feature/x%231"))
        try git(temp.path, "checkout", "-q", "--detach")
        let commit = try git(temp.path, "rev-parse", "HEAD").output.trimmingCharacters(in: .newlines)
        #expect(GitHubLink.make(for: temp.path, isFolder: true) == .success("https://github.com/me/proj/tree/\(commit)"))
    }

    @Test func reasons() throws {
        let temp = try repository()
        try temp.file("new.txt")
        try temp.folder("empty")
        #expect(GitHubLink.make(for: temp.path + "/new.txt", isFolder: false) == .failure(.untracked))
        #expect(GitHubLink.make(for: temp.path + "/empty", isFolder: true) == .failure(.untracked))
        // Kept in names: a temporary folder goes away with its last use.
        let local = try repository(remote: nil), elsewhere = try repository(remote: "git@gitlab.com:me/x.git"), plain = try TempFolder()
        #expect(GitHubLink.make(for: local.path, isFolder: true) == .failure(.noRemote))
        #expect(GitHubLink.make(for: elsewhere.path, isFolder: true) == .failure(.noRemote))
        #expect(GitHubLink.make(for: plain.path, isFolder: true) == .failure(.noRepository))
        withExtendedLifetime((local, elsewhere, plain)) {}
        let fresh = try TempFolder()
        try git(fresh.path, "init", "-q")
        try git(fresh.path, "remote", "add", "origin", "git@github.com:me/proj.git")
        #expect(GitHubLink.make(for: fresh.path, isFolder: true) == .failure(.noCommits))
    }

    /// Every way a repository's config can name a program, all pointing at one that leaves a mark.
    @Test func aHostileRepositoryRunsNothing() throws {
        let temp = try repository()
        let outside = try TempFolder(), mark = outside.path + "/RAN", trap = outside.path + "/trap"
        try Data("#!/bin/sh\necho \"$0 $*\" >> '\(mark)'\nexit 0\n".utf8).write(to: URL(filePath: trap))
        chmod(trap, 0o755)
        for key in ["core.fsmonitor", "core.pager", "core.sshCommand", "core.askPass", "core.editor", "credential.helper", "diff.external", "gpg.program",
                    "filter.evil.clean", "filter.evil.smudge", "filter.evil.process", "diff.evil.textconv", "diff.evil.command", "merge.evil.driver",
                    "uploadpack.packObjectsHook", "gpg.ssh.program", "gpg.x509.program", "sequence.editor", "interactive.diffFilter"] {
            try git(temp.path, "config", key, trap)
        }
        for alias in ["ls-files", "check-ignore", "log", "rev-parse", "symbolic-ref", "remote", "config"] { try git(temp.path, "config", "alias.\(alias)", "!\(trap)") }
        try git(temp.path, "config", "core.hooksPath", outside.path + "/hooks")
        try git(temp.path, "config", "log.showSignature", "true")
        try git(temp.path, "config", "remote.evil.url", "ext::\(trap)")
        try git(temp.path, "config", "remote.evil.promisor", "true")
        try outside.folder("hooks")
        for hook in ["post-index-change", "pre-commit", "post-checkout", "reference-transaction", "fsmonitor-watchman"] {
            try FileManager.default.copyItem(atPath: trap, toPath: outside.path + "/hooks/" + hook)
        }
        try Data("* filter=evil diff=evil merge=evil\n".utf8).write(to: URL(filePath: temp.path + "/.gitattributes"))
        try temp.file("src dir/ä #1?.txt", bytes: 9)
        try? FileManager.default.removeItem(atPath: mark)

        // Ordinary git does fall for it, or this test would prove nothing.
        try git(temp.path, "status")
        #expect(Disk.exists(mark))
        try FileManager.default.removeItem(atPath: mark)

        #expect(GitHubLink.make(for: temp.path + "/src dir/ä #1?.txt", isFolder: false).map { _ in true } == .success(true))
        _ = GitHubLink.make(for: temp.path, isFolder: true)
        _ = Git(in: temp.path).run(["ls-files", "--others", "--exclude-standard"])
        #expect(LastCommit.of("src dir/ä #1?.txt", in: temp.path) != nil && LastCommit.of("", in: temp.path) != nil)
        try temp.folder("src dir/build")
        #expect(StorageRepository(root: temp.path).status(ignoring: ["src dir/build"])?.isIgnored("src dir/build") == false)
        try outside.file("copy", bytes: 3)
        #expect(Diff.load(from: outside.path + "/copy", to: temp.path + "/src dir/ä #1?.txt") != nil)
        // What a branch changes.
        try git(temp.path, "-c", "core.hooksPath=/dev/null", "-c", "core.fsmonitor=false", "-c", "filter.evil.clean=", "-c", "filter.evil.process=", "commit", "--allow-empty", "-qm", "more")
        try? FileManager.default.removeItem(atPath: mark)
        #expect(Branches.load(temp.path)?.all.count == 1)
        let tree = try BranchChanges.load("HEAD", into: "HEAD~1", in: temp.path).get(), first = try git(temp.path, "rev-list", "--max-parents=0", "HEAD").output.trimmingCharacters(in: .whitespacesAndNewlines)
        #expect(tree.commits == 1 && tree.authors == ["T"])
        let range = BranchRange(folder: temp.path, isStore: false, base: "4b825dc642cb6eb9a060e54bf8d69288fbee4904", tip: first)
        var file = ChangedFile(path: "src dir/ä #1?.txt", original: nil, kind: .added, section: .onBranch)
        file.branch = BranchFile(range: range, old: nil, new: try git(temp.path, "rev-parse", "\(first):src dir/ä #1?.txt").output.trimmingCharacters(in: .whitespacesAndNewlines))
        #expect(Diff.load(file, in: temp.path) != nil && file.branch?.contents() != nil)
        #expect(!Disk.exists(mark), "\((try? String(contentsOfFile: mark, encoding: .utf8)) ?? "")")
    }

    @Test func slowGitIsGivenUp() throws {
        let temp = try repository(), start = ContinuousClock.now
        // Waits for input that never comes to an end, if stdin were not empty; an instant timeout stands in for a stuck disk.
        #expect(Git(in: temp.path, timeout: 0).run(["rev-parse", "HEAD"]) == nil)
        #expect(ContinuousClock.now - start < .seconds(2))
    }
}

@Suite struct LaunchTests {
    private func plan(_ id: String, _ locations: [FileLocation]) -> LaunchPlan {
        KnownApp.all.first { $0.id == id }!.plan(for: locations, app: "/Apps/X.app", mainExecutable: "/Apps/X.app/Contents/MacOS/x")
    }
    private let nasty = "/a b/$(id)/it's;x.ts"

    @Test func argumentsStayWhole() {
        let there = [FileLocation(path: nasty, line: 12, column: 5)]
        #expect(plan("com.microsoft.VSCode", there) == .run(executable: "/Apps/X.app/Contents/Resources/app/bin/code", arguments: ["--goto", nasty + ":12:5"]))
        #expect(plan("dev.zed.Zed", there) == .run(executable: "/Apps/X.app/Contents/MacOS/cli", arguments: [nasty + ":12:5"]))
        #expect(plan("com.jetbrains.goland", there) == .run(executable: "/Apps/X.app/Contents/MacOS/x", arguments: ["--line", "12", "--column", "5", nasty]))
        #expect(plan("com.apple.dt.Xcode", there) == .run(executable: "/usr/bin/xed", arguments: ["--line", "12", nasty]))
        #expect(plan("com.apple.TextEdit", there) == .open(paths: [nasty], app: "/Apps/X.app"))
        #expect(plan("net.kovidgoyal.kitty", [FileLocation(path: nasty)]) == .run(executable: "/Apps/X.app/Contents/MacOS/kitty", arguments: ["--directory", nasty]))
    }

    @Test func withoutALineItIsAnOrdinaryOpen() {
        for app in KnownApp.all where app.style == .plain || app.role == .editor {
            #expect(plan(app.id, [FileLocation(path: "/a"), FileLocation(path: "/b")]) == .open(paths: ["/a", "/b"], app: "/Apps/X.app"))
        }
        #expect(Set(KnownApp.all.map(\.id)).count == KnownApp.all.count)
    }
}
