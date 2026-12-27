import Foundation
import Testing
@testable import FXCore

@Suite struct WorktreeChoiceTests {
    private func tree(_ path: String, _ branch: String?, isMain: Bool = false, isCurrent: Bool = false) -> Worktree {
        Worktree(path: path, branch: branch, commit: branch == nil ? String(repeating: "a", count: 40) : nil, location: path, isMain: isMain, isCurrent: isCurrent)
    }

    private func git(_ folder: String, _ arguments: String...) throws {
        let process = Process()
        process.executableURL = URL(filePath: try #require(Git.executable))
        process.arguments = ["-C", folder, "-c", "user.name=Sam", "-c", "user.email=sam@example.com", "-c", "commit.gpgsign=false", "-c", "maintenance.auto=false"] + arguments
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        #expect(process.terminationStatus == 0)
    }

    private func repository(at path: String) throws {
        try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
        try "x".write(toFile: path + "/a.txt", atomically: false, encoding: .utf8)
        try git(path, "init", "-q")
        try git(path, "add", ".")
        try git(path, "commit", "-qm", "x")
    }

    private func many(_ count: Int, current: Int = 0) -> [Worktree] {
        (0..<count).map { tree("/w/\($0)", "agent/\($0)", isMain: $0 == 0, isCurrent: $0 == current) }
    }

    @Test func aFewKeepTheirPlacesAndOfManyTheLastOnesShow() {
        let used = Dictionary(uniqueKeysWithValues: (0..<200).map { ("/w/\($0)", Date(timeIntervalSince1970: Double($0))) })
        for count in [0, 2, 5] { #expect(WorktreeChoice.forMenu(many(count), used: used) == many(count)) }
        #expect(WorktreeChoice.forMenu(many(6, current: 5), used: used).map(\.path) == ["/w/5", "/w/4", "/w/3", "/w/2", "/w/1"])
        // The one somebody is in was used long ago.
        for count in [6, 38, 200] {
            let shown = WorktreeChoice.forMenu(many(count), used: used)
            #expect(shown.count == 5 && shown.last?.isCurrent == true && shown.first?.path == "/w/\(count - 1)")
        }
        // Nobody knows when: as they were.
        #expect(WorktreeChoice.forMenu(many(38), used: [:]).map(\.path) == ["/w/0", "/w/1", "/w/2", "/w/3", "/w/4"])
    }

    @Test func noTwoAreCalledTheSame() {
        let trees = [
            tree("/dev/hangar", "main", isMain: true), tree("/x/.codex/worktrees/ab12/hangar", nil), tree("/x/.codex/worktrees/cd34/hangar", nil),
            tree("/dev/one/fix", "fix"), tree("/dev/other", "Fix"), tree("/dev/loose", nil),
            tree("/dev/a", "feature/a-very-long-name-that-goes-on-and-on-1-and-then-it-ends-in-the-same-way"), tree("/dev/b", "feature/a-very-long-name-that-goes-on-and-on-2-and-then-it-ends-in-the-same-way"),
        ]
        let labels = WorktreeChoice.labels(trees)
        #expect(Set(labels.values).count == trees.count)
        #expect(labels["/dev/hangar"] == "main" && labels["/dev/loose"] == "loose")
        #expect(labels["/x/.codex/worktrees/ab12/hangar"] == "ab12/hangar" && labels["/x/.codex/worktrees/cd34/hangar"] == "cd34/hangar")
        #expect(labels["/dev/one/fix"] == "fix  ·  fix" && labels["/dev/other"] == "Fix  ·  other")
        #expect(labels["/dev/a"]?.hasPrefix("feature/a-very-lon") == true && labels["/dev/a"]?.hasSuffix("same-way  ·  a") == true)
        // A folder named like another one's branch.
        #expect(Set(WorktreeChoice.labels([tree("/dev/fix", nil), tree("/dev/two", "fix")]).values).count == 2)
    }

    @Test func theMiddleGoesFirst() {
        #expect(PathFormats.shortened("short", to: 20) == "short")
        let made = PathFormats.shortened("feature/" + String(repeating: "x", count: 200) + "/login-page", to: 30)
        #expect(made.count == 30 && made.hasPrefix("feature/") && made.hasSuffix("/login-page"))
        #expect(PathFormats.shortened(String(repeating: "👩‍👩‍👧", count: 50), to: 10).count == 10)
    }

    @Test func aLongNameKeepsItsEnding() {
        #expect(SmallFile.displayable("a\nb.txt") == "a b.txt")
        let shown = SmallFile.displayable(String(repeating: "report", count: 60) + ".tar.gz")
        #expect(shown.count == 160 && shown.hasPrefix("reportreport") && shown.hasSuffix(".tar.gz") && shown.contains("…"))
        #expect(SmallFile.displayable(String(repeating: "x", count: 100), limit: 10) == "xxxxxxxxxx…")
    }

    @Test func usedLastIsAVisitOrWhatGitNoted() throws {
        let temp = try TempFolder(), main = temp.path + "/main"
        try repository(at: main)
        for name in ["old", "new", "seen"] { try git(main, "worktree", "add", "-q", main + "/.claude/worktrees/" + name, "-b", name) }
        let long = Date(timeIntervalSince1970: 1_000_000)
        for note in ["", "/worktrees/old", "/worktrees/seen"] { for file in ["index", "HEAD", "logs/HEAD"] { try FileManager.default.setAttributes([.modificationDate: long], ofItemAtPath: main + "/.git\(note)/" + file) } }
        let project = try #require(ProjectInfo.detect(at: main)), all = Worktree.all(of: project)
        var habits = FolderHabits()
        let visit = Date(timeIntervalSince1970: 2_000_000)
        habits.visit(PathTools.realPath(main)! + "/.claude/worktrees/seen/deep/down", at: visit)
        let used = WorktreeChoice.used(all, noted: WorktreeChoice.noted(all), habits: habits)
        func when(_ name: String) -> Date? { all.first { $0.name == name }.flatMap { used[$0.path] } }
        // A visit to one inside the main folder is none to that.
        #expect(when("main") == long && when("old") == long && when("seen") == visit && abs(when("new")!.timeIntervalSinceNow) < 100)
        #expect(WorktreeChoice.byUse(all, used: used).map(\.name) == ["new", "seen", "main", "old"])
    }

    @Test func twoHundredAndMoreAreCounted() throws {
        let temp = try TempFolder(), main = temp.path + "/main"
        try repository(at: main)
        // As git writes them, without running it so often.
        for number in 0..<230 {
            let note = main + "/.git/worktrees/w\(number)", path = temp.path + "/trees/w\(number)"
            for folder in [note, path] { try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true) }
            try (path + "/.git\n").write(toFile: note + "/gitdir", atomically: false, encoding: .utf8)
            try "ref: refs/heads/w\(number)\n".write(toFile: note + "/HEAD", atomically: false, encoding: .utf8)
            try "gitdir: \(note)\n".write(toFile: path + "/.git", atomically: false, encoding: .utf8)
        }
        let project = try #require(ProjectInfo.detect(at: main)), found = Worktree.all(of: project)
        let missing = Set((0..<230).map { "w\($0)" }).subtracting(found.map(\.name))
        #expect(found.count == 231 && missing.isEmpty, "\(found.count) found, without \(missing.sorted()), of which are on the disk: \(missing.filter { FileManager.default.fileExists(atPath: main + "/.git/worktrees/" + $0) })")
    }
}
