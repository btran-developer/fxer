import Foundation
import Synchronization
import Testing
@testable import FXCore

private final class Flag: Sendable {
    private let value = Atomic(false)
    var isSet: Bool { value.load(ordering: .relaxed) }
    func set() { value.store(true, ordering: .relaxed) }
}

/// A folder that is kept, with a Trash of its own.
private final class Shelf {
    let temp: TempFolder
    let folders: KeptFolders
    let entry: KeptFolders.Entry
    var copies: KeptCopies
    let ops: FileOperations
    var root: String { temp.path + "/work" }

    init(_ files: [String: String]) throws {
        temp = try TempFolder()
        for name in ["work", "bin", "support"] { try temp.folder(name) }
        let bin = temp.path + "/bin", root = temp.path + "/work"
        for (path, text) in files { try Shelf.write(root + "/" + path, text) }
        ops = FileOperations(trash: FolderTrash { _ in bin })
        folders = KeptFolders(in: temp.path + "/support")
        entry = try folders.add(root)
        copies = folders.copies(of: entry)
    }

    static func write(_ full: String, _ text: String) throws {
        try FileManager.default.createDirectory(atPath: PathTools.parent(of: full)!, withIntermediateDirectories: true)
        try Data(text.utf8).write(to: URL(filePath: full))
    }

    func write(_ path: String, _ text: String) throws { try Shelf.write(root + "/" + path, text) }
    func read(_ path: String) -> String? { try? String(contentsOfFile: root + "/" + path, encoding: .utf8) }
    func delete(_ path: String) throws { try FileManager.default.removeItem(atPath: root + "/" + path) }
    func look() -> [String] { copies.look()?.changes.map { $0.kind.letter + " " + $0.path } ?? ["nothing"] }
    func change(_ path: String) -> ChangedFile { copies.look()!.changes.first { $0.path == path }! }
    func putBack(_ paths: String...) -> FileOperations.Outcome {
        let changes = copies.look()!.changes.filter { paths.isEmpty || paths.contains($0.path) }
        return ops.perform(.putBack(changes.compactMap { KeptItem($0, in: root) }))
    }
    /// As if FXer had been quit and opened again.
    func startOver() { copies = folders.copies(of: folders.all()[0]) }
    /// Files and links with what is in them.
    func tree() -> [String] {
        (FileManager.default.subpaths(atPath: root) ?? []).sorted().compactMap { path in
            guard let stamp = Stamp(root + "/" + path), !stamp.isFolder else { return nil }
            return path + "=" + (stamp.type == S_IFLNK ? "->" + ((try? FileManager.default.destinationOfSymbolicLink(atPath: root + "/" + path)) ?? "") : read(path) ?? "?")
        }
    }
    func kept() -> Int {
        let files = temp.path + "/support/Kept/" + entry.id + "/files"
        return (FileManager.default.subpaths(atPath: files) ?? []).count { Stamp(files + "/" + $0)?.isFolder == false }
    }
}

@Suite struct KeptTests {
    @Test func findsWhatChanged() throws {
        let shelf = try Shelf(["a.txt": "a", "b.txt": "b", "src/c.txt": "c", ".env": "KEY"])
        #expect(shelf.look() == [])
        try shelf.write("a.txt", "A")
        try shelf.write("src/new/d.txt", "d")
        try shelf.delete(".env")
        // Saved again, as another file even, with nothing new in it.
        try shelf.delete("b.txt")
        try shelf.write("b.txt", "b")
        #expect(shelf.look() == ["A src/new/d.txt", "M a.txt", "D .env"])
        shelf.startOver()
        #expect(shelf.look() == ["A src/new/d.txt", "M a.txt", "D .env"])
        // Only for this user, and not in a backup.
        #expect(Stamp.mode(shelf.temp.path + "/support/Kept/" + shelf.entry.id) == 0o700)
        #expect(Stamp.mode(shelf.temp.path + "/support/Kept/" + shelf.entry.id + "/list.json") == 0o600)
    }

    /// The same size and the old date, as some tools leave it.
    @Test func noticesABackdatedChange() throws {
        let shelf = try Shelf(["a.txt": "one"]), path = shelf.root + "/a.txt"
        var info = stat()
        #expect(lstat(path, &info) == 0)
        let file = open(path, O_WRONLY)
        #expect(pwrite(file, "two", 3, 0) == 3)
        var times = [info.st_atimespec, info.st_mtimespec]
        #expect(futimens(file, &times) == 0)
        close(file)
        #expect(shelf.look() == ["M a.txt"])
    }

    @Test func leavesOutWhatToolsMake() throws {
        let shelf = try Shelf(["package.json": "{}", "a.txt": "a"])
        for path in ["node_modules/x/i.js", "dist/a.js", ".git/HEAD", "docs/build/kept.txt", ".worktrees/w/a.txt", ".DS_Store"] { try shelf.write(path, "x") }
        try shelf.write(".worktrees/w/.git", "gitdir: /somewhere/.git/worktrees/w")
        #expect(shelf.look() == ["A docs/build/kept.txt"])
        #expect(KeptCopies.isLeftOut("web/node_modules/x") && KeptCopies.isLeftOut(".git/index") && !KeptCopies.isLeftOut("build/a"))
    }

    /// A folder that can't be read, or that counts as generated since, has not lost its files.
    @Test func hiddenIsNotDeleted() throws {
        let shelf = try Shelf(["private/a.txt": "a", "build/b.txt": "b"])
        chmod(shelf.root + "/private", 0)
        try shelf.write("Makefile", "all:")
        #expect(shelf.look() == ["A Makefile"])
        chmod(shelf.root + "/private", 0o700)
        #expect(shelf.look() == ["A Makefile"])
    }

    /// A folder in the place of a file has not left the file as it was.
    @Test func aFolderInItsPlace() throws {
        let shelf = try Shelf(["a": "a", "b": "b"])
        for path in ["a", "b"] { try shelf.delete(path) }
        try shelf.write("a/new.txt", "new")
        try shelf.temp.folder("work/b")
        #expect(shelf.look() == ["A a/new.txt", "D a", "D b"])
        let after = shelf.tree(), outcome = shelf.putBack()
        #expect(outcome.failures.isEmpty && shelf.tree() == ["a=a", "b=b"] && shelf.look() == [])
        #expect(shelf.ops.revert(outcome.record).failure == nil && shelf.tree() == after)
        #expect(shelf.copies.markSeen(shelf.copies.look()!.changes) == 3 && shelf.look() == [])
    }

    /// Neither may take away the only file there is.
    @Test func onlyTheCaseChanged() throws {
        let shelf = try Shelf(["a.txt": "a", "src/b.txt": "b"])
        #expect(rename(shelf.root + "/a.txt", shelf.root + "/A.txt") == 0 && rename(shelf.root + "/src", shelf.root + "/Src") == 0)
        #expect(shelf.look() == [])
        try shelf.write("A.txt", "changed")
        #expect(shelf.look() == ["M A.txt"])
        #expect(shelf.putBack().failures.isEmpty && shelf.tree() == ["A.txt=a", "Src/b.txt=b"] && shelf.look() == [])
        // Also when the name changes while a mark can be taken back.
        try shelf.write("A.txt", "2")
        #expect(shelf.copies.markSeen(shelf.copies.look()!.changes) == 1)
        #expect(rename(shelf.root + "/A.txt", shelf.root + "/a.txt") == 0 && shelf.look() == [])
        #expect(shelf.copies.takeBackMark() && shelf.look() == ["M a.txt"])
        #expect(shelf.putBack().failures.isEmpty && shelf.tree() == ["Src/b.txt=b", "a.txt=a"])
    }

    /// A file that never holds still while it is copied was still there before.
    @Test func whatKeepsChangingIsNotNew() throws {
        let temp = try TempFolder(), stop = Flag()
        for name in ["work", "support"] { try temp.folder(name) }
        try temp.file("work/log", bytes: 1)
        let path = temp.path + "/work/log", done = DispatchSemaphore(value: 0), begun = DispatchSemaphore(value: 0)
        Thread.detachNewThread {
            let file = open(path, O_WRONLY | O_APPEND)
            for i in 0..<5_000_000 {
                if stop.isSet { break }
                write(file, "x", 1)
                if i == 100 { begun.signal() }
            }
            close(file)
            done.signal()
        }
        begun.wait()
        let folders = KeptFolders(in: temp.path + "/support"), copies = folders.copies(of: try folders.add(temp.path + "/work"))
        usleep(20_000)
        stop.set()
        done.wait()
        #expect(copies.look()?.changes.map(\.kind) == [.modified])
    }

    /// What couldn't be looked into at the start may have been there all along. What comes after is new.
    @Test func whatWasHiddenIsNotNew() throws {
        let temp = try TempFolder()
        for name in ["work", "support"] { try temp.folder(name) }
        let root = temp.path + "/work"
        for path in ["private/a.txt", "build/b.txt", "Makefile"] { try Shelf.write(root + "/" + path, "1") }
        chmod(root + "/private", 0)
        let folders = KeptFolders(in: temp.path + "/support"), copies = folders.copies(of: try folders.add(root))
        func look() -> [String] { copies.look()?.changes.map { $0.kind.letter + " " + $0.path } ?? ["nothing"] }
        #expect(look() == [])
        chmod(root + "/private", 0o700)
        try FileManager.default.removeItem(atPath: root + "/Makefile")
        #expect(look() == ["D Makefile"])
        for path in ["private/c.txt", "build/b.txt"] { try Shelf.write(root + "/" + path, "2") }
        #expect(look() == ["A private/c.txt", "M build/b.txt", "D Makefile"])
    }

    /// Known, though too large to copy. Changed permissions are not changed contents.
    @Test func largeFiles() throws {
        let temp = try TempFolder()
        for name in ["work", "support"] { try temp.folder(name) }
        try temp.file("work/large")
        let path = temp.path + "/work/large"
        #expect(truncate(path, off_t(KeptCopies.sizeLimit) + 1) == 0)
        let folders = KeptFolders(in: temp.path + "/support"), copies = folders.copies(of: try folders.add(temp.path + "/work"))
        chmod(path, 0o600)
        #expect(copies.look()?.changes.isEmpty == true)
        #expect(truncate(path, off_t(KeptCopies.sizeLimit) + 2) == 0)
        let change = try #require(copies.look()?.changes.first)
        #expect(change.kind == .modified && KeptItem(change, in: temp.path + "/work") == nil)
    }

    @Test func seen() throws {
        let shelf = try Shelf(["a.txt": "1", "b.txt": "1", "c.txt": "1"])
        try shelf.write("a.txt", "2")
        try shelf.delete("b.txt")
        let old = shelf.copies.look()!.changes
        #expect(shelf.copies.markSeen(old) == 2)
        #expect(shelf.look() == [] && shelf.copies.look()?.lastMarked == 2)
        try shelf.write("a.txt", "3")
        let back = shelf.putBack()
        #expect(back.failures.isEmpty && shelf.read("a.txt") == "2")

        // What changed after it was shown is not seen.
        try shelf.write("a.txt", "4")
        let shown = shelf.change("a.txt")
        try shelf.write("a.txt", "five")
        #expect(shelf.copies.markSeen([shown]) == 0 && shelf.look() == ["M a.txt"])
        #expect(shelf.copies.look()?.lastMarked == 2)
        #expect(shelf.copies.takeBackMark() && shelf.look() == ["M a.txt", "D b.txt"])
        #expect(!shelf.copies.takeBackMark())
        #expect(shelf.putBack().failures.isEmpty)
        #expect(shelf.tree() == ["a.txt=1", "b.txt=1", "c.txt=1"])
        #expect(shelf.kept() == 3)
    }

    @Test func putsBackAndUndoes() throws {
        let shelf = try Shelf(["a.txt": "a", "gone/deep/b.txt": "b", "gone/c.txt": "c", "run.sh": "#!"])
        try shelf.write("run.sh", "#!/bin/sh")
        chmod(shelf.root + "/run.sh", 0o755)
        try FileManager.default.createSymbolicLink(atPath: shelf.root + "/link", withDestinationPath: "a.txt")
        #expect(shelf.copies.markSeen(shelf.copies.look()!.changes) == 2 && shelf.look() == [])
        let start = shelf.tree()
        try shelf.write("a.txt", "changed")
        try shelf.write("made/x.txt", "x")
        try shelf.delete("gone")
        try shelf.delete("link")
        try shelf.write("link", "a file now")
        try shelf.delete("run.sh")
        let after = shelf.tree()
        let outcome = shelf.putBack()
        #expect(outcome.failures.isEmpty && shelf.tree() == start && shelf.look() == [])
        #expect(Stamp.mode(shelf.root + "/run.sh") == 0o755)
        let undone = shelf.ops.revert(outcome.record)
        #expect(undone.failure == nil && shelf.tree() == after)
        #expect(shelf.ops.revert(undone.reverted).failure == nil && shelf.tree() == start)
    }

    /// A link in the place of a folder must not lead what is put back out of the project.
    @Test func neverLeavesTheFolder() throws {
        let shelf = try Shelf(["d/a.txt": "a"])
        try shelf.temp.folder("outside")
        try shelf.delete("d")
        try FileManager.default.createSymbolicLink(atPath: shelf.root + "/d", withDestinationPath: shelf.temp.path + "/outside")
        let outcome = shelf.putBack("d/a.txt")
        #expect(outcome.failures.count == 1)
        #expect(try Disk.children(of: shelf.temp.path + "/outside").isEmpty)
        // Both together: the link leaves first.
        #expect(shelf.putBack().failures.isEmpty && shelf.tree() == ["d/a.txt=a"])
    }

    @Test func refusals() throws {
        let temp = try TempFolder(), folders = KeptFolders(in: temp.path + "/support")
        for name in ["home/work", "support"] { try temp.folder(name) }
        for i in 0..<5 { try temp.file("home/work/\(i)") }
        #expect(throws: KeptCopies.Problem.tooWide) { try folders.add(temp.path + "/home", home: temp.path + "/home") }
        #expect(throws: KeptCopies.Problem.tooWide) { try folders.add(temp.path, home: temp.path + "/home") }
        #expect(throws: KeptCopies.Problem.tooWide) { try folders.add("/") }
        #expect(throws: KeptCopies.Problem.unreadable) { try folders.add(temp.path + "/none") }
        #expect(throws: KeptCopies.Problem.cancelled) { try folders.add(temp.path + "/home/work", isCancelled: { true }) }
        #expect(throws: KeptCopies.Problem.tooMany(4)) { try KeptCopies(of: temp.path + "/home/work", in: temp.path + "/support/Kept/" + UUID().uuidString, limit: 4).begin() }
        #expect(folders.all().isEmpty)
        let entry = try folders.add(temp.path + "/home/work", home: temp.path + "/home")
        #expect(KeptFolders.around(temp.path + "/home/work/deep", in: folders.all()) == entry && KeptFolders.around(temp.path + "/home/works", in: folders.all()) == nil)
        #expect(folders.remove(entry) && folders.all().isEmpty && !Disk.exists(temp.path + "/support/Kept/" + entry.id))
        #expect(try Disk.children(of: temp.path + "/home/work").count == 5)
    }

    /// Its own copies must never be among what it keeps.
    @Test func notItsOwnFolder() throws {
        let temp = try TempFolder(), folders = KeptFolders(in: temp.path + "/Library/FXer")
        try temp.folder("Library/FXer/other")
        for path in ["/Library", "/Library/FXer", "/Library/FXer/other"] {
            #expect(throws: KeptCopies.Problem.tooWide) { try folders.add(temp.path + path) }
        }
        try temp.folder("Library/FXer work")
        _ = try folders.add(temp.path + "/Library/FXer work")
    }

    @Test func theListIsNeverLost() throws {
        let temp = try TempFolder(), folders = KeptFolders(in: temp.path + "/support"), kept = temp.path + "/support/Kept"
        for name in ["one", "two", "support"] { try temp.folder(name) }
        let one = try folders.add(temp.path + "/one")
        // Left by an FXer that ended while it was copying.
        let orphan = kept + "/" + UUID().uuidString
        try FileManager.default.createDirectory(atPath: orphan + "/files", withIntermediateDirectories: true)
        chmod(kept + "/folders.json", 0)
        #expect(throws: KeptCopies.Problem.listUnreadable) { try folders.add(temp.path + "/two") }
        #expect(!folders.remove(one))
        folders.tidy()
        #expect(Disk.exists(orphan) && Disk.exists(kept + "/" + one.id))
        chmod(kept + "/folders.json", 0o600)
        folders.tidy()
        #expect(!Disk.exists(orphan) && Disk.exists(kept + "/" + one.id) && folders.all() == [one])
    }

    /// Their copies share nothing with files any more, so they take real space.
    @Test func foldersThatAreGone() throws {
        let temp = try TempFolder(), folders = KeptFolders(in: temp.path + "/support"), day: TimeInterval = 24 * 3_600, start = Date(timeIntervalSince1970: 1_800_000_000)
        for name in ["work/here", "work/gone"] { try temp.folder(name) }
        _ = try folders.add(temp.path + "/work/here")
        let gone = try folders.add(temp.path + "/work/gone")
        func overdue(_ days: Double) -> [String] { folders.look(now: start + days * day).overdue.map(\.id) }
        #expect(overdue(0) == [] && gone.disk != nil && folders.all().allSatisfy { $0.goes == nil })
        rmdir(temp.path + "/work/gone")
        #expect(overdue(0) == [] && folders.all().last?.goes == start + 30 * day && folders.all().first?.goes == nil)
        #expect(overdue(29) == [] && overdue(31) == [gone.id] && overdue(-400) == [])
        // Its disk isn't there, or its parent can't be looked into.
        #expect(folders.look(now: start + 31 * day) { _ in .unknown }.overdue.isEmpty)
        chmod(temp.path + "/work", 0)
        #expect(overdue(31) == [])
        chmod(temp.path + "/work", 0o755)
        // It came back, and is gone again: that counts from the beginning.
        try temp.folder("work/gone")
        #expect(overdue(40) == [] && folders.all().allSatisfy { $0.goes == nil })
        rmdir(temp.path + "/work/gone")
        #expect(overdue(41) == [] && overdue(70) == [] && overdue(72) == [gone.id])
        // Looking deletes nothing.
        #expect(Disk.exists(temp.path + "/support/Kept/" + gone.id) && folders.all().count == 2)
        #expect(folders.remove(gone) && !Disk.exists(temp.path + "/support/Kept/" + gone.id))
        // A list of 0.13.0 knows neither.
        let old = try JSONDecoder().decode(KeptFolders.Entry.self, from: Data(#"{"id":"x","root":"/Volumes/fxer-no-such-disk/a","since":0}"#.utf8))
        #expect(old.goes == nil && FolderPresence.of(old.root, disk: old.disk) == .unknown)
    }

    /// Copying comments must not change what there is to review.
    @Test func aRound() throws {
        let shelf = try Shelf(["a.txt": "1", "b.txt": "1", "c.txt": "1", "d.txt": "1"])
        func round() -> [String] { shelf.copies.look()?.round?.map { $0.kind.letter + " " + $0.path } ?? ["none"] }
        #expect(round() == ["none"])
        try shelf.write("a.txt", "2")
        try shelf.write("new.txt", "new")
        try shelf.delete("d.txt")
        let before = shelf.look(), a = UUID(), b = UUID()
        #expect(shelf.copies.beginRound([a: "a.txt", b: "b.txt"]))
        #expect(shelf.look() == before && round() == [])
        #expect(shelf.copies.look()?.asked == [a: .same, b: .same])

        // Saved again with nothing new in it, changed, and new since.
        try shelf.delete("new.txt")
        try shelf.write("new.txt", "new")
        try shelf.write("a.txt", "3")
        try shelf.write("c.txt", "2")
        try shelf.write("late.txt", "late")
        #expect(round() == ["M a.txt", "M c.txt", "A late.txt"])
        shelf.startOver()
        #expect(round() == ["M a.txt", "M c.txt", "A late.txt"])
        var then: String?
        if case .changed(let change)? = shelf.copies.look()?.asked[a], let copy = change.kept?.copy { then = try String(contentsOfFile: copy, encoding: .utf8) }
        #expect(then == "2")

        // Keeping a change, and taking that back, leaves the round as it is.
        #expect(shelf.copies.markSeen(shelf.copies.look()!.changes) == 5)
        #expect(shelf.look() == [] && round() == ["M a.txt", "M c.txt", "A late.txt"])
        #expect(shelf.copies.takeBackMark() && round() == ["M a.txt", "M c.txt", "A late.txt"])
        // Discarding what changed since then leads to that moment.
        let changes = shelf.copies.look()!.round!, outcome = shelf.ops.perform(.putBack(changes.compactMap { KeptItem($0, in: shelf.root) }))
        #expect(outcome.failures.isEmpty && round() == [] && shelf.tree() == ["a.txt=2", "b.txt=1", "c.txt=1", "new.txt=new"] && shelf.look() == before)
    }

    /// A comment that waits longer is still compared with the moment it was copied.
    @Test func laterRounds() throws {
        let shelf = try Shelf(["a.txt": "1", "b.txt": "1", "package.json": "{}", "node_modules/x.js": "x"]), a = UUID(), b = UUID(), out = UUID()
        #expect(shelf.copies.beginRound([a: "a.txt", out: "node_modules/x.js"]))
        // FXer doesn't look in there, so it can't say that nothing changed.
        #expect(shelf.copies.look()?.asked == [a: .same])
        try shelf.write("a.txt", "2")
        #expect(shelf.copies.beginRound([b: "b.txt"]))
        let look = try #require(shelf.copies.look())
        #expect(look.round == [] && look.asked[b] == .same && look.asked[a] != .same && look.asked.count == 2)
        // Everything as at the start, once nobody waits for anything.
        shelf.copies.forget(asked: [a, b], ends: true)
        #expect(shelf.copies.look()?.round == nil && shelf.copies.look()?.asked.isEmpty == true && shelf.look() == ["M a.txt"])
        #expect(shelf.kept() == 3)
    }

    /// What a settled comment has shown is accounted for, and only what comes later is news.
    @Test func settledInARound() throws {
        let shelf = try Shelf(["a.txt": "1", "b.txt": "1", "c.txt": "1"])
        func round() -> [String] { shelf.copies.look()?.round?.map { $0.kind.letter + " " + $0.path } ?? ["none"] }
        #expect(shelf.copies.beginRound([:]))
        try shelf.write("a.txt", "2")
        try shelf.write("c.txt", "2")
        try shelf.delete("b.txt")
        #expect(shelf.copies.settle(["a.txt", "b.txt"]))
        #expect(round() == ["M c.txt"] && shelf.look() == ["M a.txt", "M c.txt", "D b.txt"])
        try shelf.write("a.txt", "3")
        try shelf.write("b.txt", "1")
        #expect(round() == ["M a.txt", "A b.txt", "M c.txt"])
    }

    @Test func aRoundFollowsANewCase() throws {
        let shelf = try Shelf(["b.txt": "b"]), id = UUID()
        try shelf.write("new.txt", "1")
        #expect(shelf.copies.beginRound([id: "new.txt"]))
        #expect(rename(shelf.root + "/new.txt", shelf.root + "/New.txt") == 0)
        let look = try #require(shelf.copies.look())
        #expect(look.round == [] && look.asked[id] == .same)
    }

    @Test func differences() throws {
        let shelf = try Shelf(["a.txt": "one\ntwo\n"])
        try shelf.write("a.txt", "one\n2\n")
        let copy = try #require(shelf.change("a.txt").kept?.copy)
        let diff = try #require(Diff.load(from: copy, to: shelf.root + "/a.txt"))
        #expect(diff.added == 1 && diff.removed == 1 && !diff.isBinary)
        let gone = try #require(Diff.load(from: copy, to: nil))
        #expect(gone.added == 0 && gone.removed == 2)
    }

    /// Whatever an agent does: putting everything back leads to what was seen, and undoing that to what the agent left.
    @Test func everythingComesBack() throws {
        for seed in 0..<80 {
            var random = SortTests.SplitMix(state: UInt64(seed))
            let names = ["x", "y.txt", "d", "e"]
            func path() -> String { (0...Int.random(in: 0...2, using: &random)).map { _ in names.randomElement(using: &random)! }.joined(separator: "/") }
            var files: [String: String] = [:]
            for i in 0..<8 {
                let new = path()
                if !files.keys.contains(where: { $0 == new || $0.hasPrefix(new + "/") || new.hasPrefix($0 + "/") }) { files[new] = "\(seed)-\(i)" }
            }
            let shelf = try Shelf(files), start = shelf.tree()
            for i in 0..<10 {
                let target = path(), full = shelf.root + "/" + target
                switch Int.random(in: 0..<4, using: &random) {
                case 0: try? FileManager.default.removeItem(atPath: full)
                case 1: try? FileManager.default.moveItem(atPath: full, toPath: shelf.root + "/" + path())
                case 2: try? shelf.write(target, "\(seed)-\(i)")
                default: try? shelf.write(target, "changed \(i)")
                }
            }
            let after = shelf.tree(), outcome = shelf.putBack()
            #expect(outcome.failures.isEmpty && shelf.tree() == start, "seed \(seed): \(outcome.failures)")
            #expect(shelf.look() == [], "seed \(seed)")
            let undone = shelf.ops.revert(outcome.record)
            #expect(undone.failure == nil && shelf.tree() == after, "seed \(seed): \(String(describing: undone.failure))")
        }
    }
}
