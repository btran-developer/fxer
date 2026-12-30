import Foundation
import Testing
@testable import FXCore

@Suite struct BranchTests {
    /// `main` with three files, and `fix/tide` with two commits by two people. After it was begun, `main` went on.
    private func repository() throws -> TempFolder {
        let temp = try TempFolder()
        try git(temp.path, "init", "-q")
        try write(temp, "keep.txt", "a\nb\nc\nd\ne\nf\n")
        try write(temp, "old name.txt", (1...20).map { "line \($0)\n" }.joined())
        try write(temp, "gone.txt", "x\n")
        try commit(temp, "first")
        try git(temp.path, "checkout", "-q", "-b", "fix/tide")
        try write(temp, "keep.txt", "a\nB\nB2\nc\nd\ne\nf\n")
        try write(temp, "ä new\nname.txt", "one\ntwo\n")
        try commit(temp, "second")
        try git(temp.path, "mv", "old name.txt", "src.txt")
        try git(temp.path, "rm", "-q", "gone.txt")
        try Data([0, 1, 2, 0, 255]).write(to: URL(filePath: temp.path + "/picture.bin"))
        try commit(temp, "third", by: "Mara Lind")
        try git(temp.path, "checkout", "-q", "main")
        try write(temp, "later.txt", "main went on\n")
        try commit(temp, "fourth")
        return temp
    }
    private func write(_ temp: TempFolder, _ name: String, _ text: String) throws { try Data(text.utf8).write(to: URL(filePath: temp.path + "/" + name)) }
    private func commit(_ temp: TempFolder, _ words: String, by author: String = "T") throws {
        try git(temp.path, "add", "-A")
        try git(temp.path, "commit", "-qm", words, "--author=\(author) <a@example.com>")
    }

    @Test func aBranchShowsWhatItWouldChangeAndNothingElse() throws {
        let temp = try repository()
        let changes = try BranchChanges.load("refs/heads/fix/tide", into: "refs/heads/main", in: temp.path).get()
        #expect(changes.commits == 2 && changes.authors == ["Mara Lind", "T"])
        func file(_ name: String) -> ChangedFile? { changes.files.first { $0.path == name } }
        #expect(changes.files.map(\.path).sorted() == ["gone.txt", "keep.txt", "picture.bin", "src.txt", "ä new\nname.txt"])
        #expect(changes.files.allSatisfy { $0.section == .onBranch && $0.branch != nil && !$0.isWhollyNew })
        #expect(file("keep.txt")?.kind == .modified && file("keep.txt")?.branch?.added == 2 && file("keep.txt")?.branch?.removed == 1)
        #expect(file("ä new\nname.txt")?.kind == .added && file("ä new\nname.txt")?.branch?.added == 2 && file("ä new\nname.txt")?.branch?.removed == 0)
        #expect(file("gone.txt")?.kind == .deleted && file("gone.txt")?.branch?.removed == 1)
        #expect(file("src.txt")?.kind == .renamed && file("src.txt")?.original == "old name.txt" && file("src.txt")?.branch?.added == 0)
        #expect(file("picture.bin")?.kind == .added && file("picture.bin")?.branch?.added == nil)

        let main = try #require(file("keep.txt")), diff = try #require(Diff.load(main, in: temp.path))
        #expect(diff.lines.filter { $0.kind == .added }.map(\.text) == ["B", "B2"] && diff.removed == 1)
        #expect(try Diff.load(#require(file("picture.bin")), in: temp.path)?.isBinary == true)
        // As the branch has it, whatever is in the folder.
        #expect(main.branch?.contents() == Data("a\nB\nB2\nc\nd\ne\nf\n".utf8))
        #expect(file("gone.txt")?.branch?.contents() == Data("x\n".utf8))
        #expect(main.branch?.contents(limit: 3) == nil)
    }

    @Test func whatIsNotCommittedIsLeftOut() throws {
        let temp = try repository()
        try git(temp.path, "checkout", "-q", "fix/tide")
        try write(temp, "keep.txt", "not yet\n")
        try write(temp, "fresh.txt", "not yet\n")
        let changes = try BranchChanges.load("refs/heads/fix/tide", into: "refs/heads/main", in: temp.path).get()
        #expect(changes.files.count == 5 && changes.files.first { $0.path == "keep.txt" }?.branch?.added == 2)
        let file = try #require(changes.files.first { $0.path == "keep.txt" }), diff = try #require(Diff.load(file, in: temp.path))
        #expect(!diff.lines.contains { $0.text == "not yet" })
    }

    @Test func thereCanBeNothingToShow() throws {
        let temp = try repository()
        let same = try BranchChanges.load("refs/heads/main", into: "refs/heads/main", in: temp.path).get()
        #expect(same.files.isEmpty && same.commits == 0)
        #expect(BranchChanges.load("refs/heads/none", into: "refs/heads/main", in: temp.path) == .failure(.noBranch))
        #expect(BranchChanges.load("refs/heads/main", into: "refs/heads/none", in: temp.path) == .failure(.noTarget))
        #expect(BranchChanges.load("--output=x", into: "refs/heads/main", in: temp.path) == .failure(.noBranch))
        try git(temp.path, "checkout", "-q", "--orphan", "island")
        try git(temp.path, "commit", "-qm", "alone")
        #expect(BranchChanges.load("refs/heads/island", into: "refs/heads/main", in: temp.path) == .failure(.unrelated))
        let plain = try TempFolder()
        #expect(BranchChanges.load("refs/heads/main", into: "refs/heads/main", in: plain.path) == .failure(.unreadable))
        let clone = try TempFolder()
        #expect(try git(clone.path, "clone", "-q", "--depth=1", "--no-single-branch", "file://" + temp.path, "shallow").status == 0)
        #expect(BranchChanges.load("refs/remotes/origin/fix/tide", into: "refs/remotes/origin/main", in: clone.path + "/shallow") == .failure(.shallow))
    }

    @Test func branchesSayWhoseTheyAre() throws {
        let temp = try repository(), folder = try TempFolder()
        #expect(try git(folder.path, "clone", "-q", temp.path, "clone").status == 0)
        let clone = folder.path + "/clone"
        try git(clone, "remote", "add", "team", "https://example.com/b.git")
        // Git refuses to add this beside the other by now. A config can still have both.
        try git(clone, "config", "remote.team/sea.url", "https://example.com/a.git")
        try git(clone, "update-ref", "refs/remotes/team/sea/main", "HEAD")
        try git(clone, "branch", "origin/main")
        try git(clone, "tag", "main-tag")
        let branches = try #require(Branches.load(clone))
        #expect(branches.remotes == ["origin", "team", "team/sea"])
        #expect(branches.defaults == ["origin": "refs/remotes/origin/main"])
        #expect(Set(branches.local.map(\.title)) == ["main", "origin/main"])
        #expect(Set(branches.of("origin").map(\.name)) == ["main", "fix/tide"] && branches.of("team/sea").map(\.title) == ["team/sea/main"])
        #expect(branches.branch("refs/remotes/origin/fix/tide")?.author == "Mara Lind")
        #expect(branches.all.map(\.date) == branches.all.map(\.date).sorted(by: >))
        #expect(Branch.title(of: "refs/remotes/origin/fix/tide") == "origin/fix/tide" && Branch.title(of: "refs/heads/fix/tide") == "fix/tide" && Branch.title(of: "0123456789abcdef") == "at 0123456")
        #expect(branches.usualTarget == "refs/remotes/origin/main")
    }

    @Test func theTargetIsTheRemotesDefaultBranch() {
        func made(_ references: [String], defaults: [String: String] = [:], remotes: [String] = ["origin"]) -> String? {
            let lines = references.map { "\($0)\0\0commit\0abc\012\0T\n" } + defaults.map { "refs/remotes/\($0.key)/HEAD\0\($0.value)\0commit\0abc\012\0T\n" }
            return Branches.parse(Data(lines.joined().utf8), remotes: remotes).usualTarget
        }
        let all = ["refs/heads/main", "refs/remotes/origin/main", "refs/remotes/origin/master", "refs/remotes/origin/next"]
        #expect(made(all, defaults: ["origin": "refs/remotes/origin/next"]) == "refs/remotes/origin/next")
        #expect(made(all, defaults: ["origin": "refs/remotes/origin/pruned"]) == "refs/remotes/origin/main")
        #expect(made(all.filter { $0 != "refs/remotes/origin/main" }) == "refs/remotes/origin/master")
        #expect(made(["refs/heads/main", "refs/heads/x"], remotes: []) == "refs/heads/main")
        #expect(made(["refs/heads/x"], remotes: []) == nil)
    }

    @Test func aChosenTargetIsRememberedForItsBranch() throws {
        var chosen = ChosenTargets()
        chosen.choose("refs/heads/next", for: "refs/heads/a", in: "/x/.git")
        chosen.choose("refs/heads/main", for: "refs/heads/a", in: "/y/.git")
        #expect(chosen.target(of: "refs/heads/a", in: "/x/.git") == "refs/heads/next" && chosen.target(of: "refs/heads/b", in: "/x/.git") == nil)
        #expect(try JSONDecoder().decode(ChosenTargets.self, from: JSONEncoder().encode(chosen)) == chosen)
        chosen.choose(nil, for: "refs/heads/a", in: "/x/.git")
        #expect(chosen.target(of: "refs/heads/a", in: "/x/.git") == nil && chosen.target(of: "refs/heads/a", in: "/y/.git") != nil)
        for number in 0..<ChosenTargets.most { chosen.choose("t", for: "\(number)", in: "/z") }
        #expect(chosen.target(of: "refs/heads/a", in: "/y/.git") == nil && chosen.target(of: "0", in: "/z") == "t")
    }

    /// A repository with thousands of branches, and a branch that changes thousands of files.
    @Test func largeOnesStayQuick() throws {
        let temp = try repository()
        let commit = try git(temp.path, "rev-parse", "HEAD").output.trimmingCharacters(in: .whitespacesAndNewlines)
        try write(temp, ".git/packed-refs", "# pack-refs with: peeled fully-peeled sorted \n" + (10_000..<15_000).map { "\(commit) refs/remotes/origin/agent/\($0)\n" }.joined())
        try temp.folder("many")
        for number in 0..<4_000 { try write(temp, "many/\(number).txt", "\(number)\n") }
        try git(temp.path, "checkout", "-q", "-b", "many")
        try self.commit(temp, "many")
        let start = ContinuousClock.now
        #expect(Branches.load(temp.path)?.all.count == 5_003)
        let changes = try BranchChanges.load("refs/heads/many", into: "refs/heads/main", in: temp.path).get()
        #expect(changes.files.count == 4_000 && changes.files.allSatisfy { $0.branch?.added == 1 })
        #expect(ContinuousClock.now - start < .seconds(5))
        let cut = try BranchChanges.load("refs/heads/many", into: "refs/heads/main", in: temp.path, limit: 100_000).get()
        #expect(cut.isTruncated && !cut.files.isEmpty && cut.files.count < 4_000)
    }
}

@Suite struct BranchWordsTests {
    private func changes(_ files: Int, _ commits: Int, _ authors: [String]) -> BranchChanges {
        let range = BranchRange(folder: "/r", isStore: false, base: "a", tip: "b")
        let one = ChangedFile(path: "src/a.ts", original: nil, kind: .modified, section: .onBranch, branch: BranchFile(range: range, added: 1, removed: 0, old: nil, new: nil))
        return BranchChanges(range: range, goal: "c", files: Array(repeating: one, count: files), commits: commits, authors: authors)
    }

    @Test func theyAddUp() {
        #expect(changes(1, 1, ["Mara Lind"]).summary(names: true, uncommitted: 0) == "1 commit by Mara Lind.")
        #expect(changes(1, 4, ["Mara", "Jon"]).summary(names: true, uncommitted: 1) == "4 commits by Mara and 1 other. Leaves out 1 file you haven’t committed.")
        #expect(changes(1, 4, ["Mara", "Jon", "Sam"]).commitWords(names: true) == "4 commits by Mara and 2 others")
        #expect(changes(1, 4, []).commitWords(names: true) == "4 commits")
        #expect(changes(BranchChanges.most + 1, 2, ["Mara"]).summary(names: false, uncommitted: 5) == "Too many files to list all. 2 commits. Leaves out the 5 files you haven’t committed.")
    }

    /// What has the same name in the folder is another file, and nothing of it may show.
    @Test func aFileOfAnotherBranchIsNotTheOneInTheFolder() throws {
        let temp = try TempFolder()
        try FileManager.default.createDirectory(atPath: temp.path + "/src", withIntermediateDirectories: true)
        try Data("four".utf8).write(to: URL(filePath: temp.path + "/src/a.ts"))
        var file = changes(1, 1, []).files[0]
        #expect(file.item(in: temp.path).isAway && file.item(in: temp.path).size == nil)
        file.branch?.isHere = true
        #expect(!file.item(in: temp.path).isAway && file.item(in: temp.path).size == 4)
        #expect(FolderReader.isThere("src/a.ts", in: temp.path) && !FolderReader.isThere("src/b.ts", in: temp.path))
        // Names in a commit can be made by anybody.
        for name in ["../" + PathTools.name(of: temp.path) + "/src/a.ts", "/etc/hosts", "src/../src/a.ts", "src//a.ts", ""] { #expect(!FolderReader.isThere(name, in: temp.path)) }
    }

    @Test func onlyWhatHoldsBranchesIsNoted() {
        for path in ["packed-refs", "refs", "refs/heads", "refs/heads/fix/tide", "refs/remotes/origin"] { #expect(Branches.isNoted(at: path)) }
        for path in ["objects/ab", "index", "refs/stash", "logs/refs/heads/main"] { #expect(!Branches.isNoted(at: path)) }
    }
}
