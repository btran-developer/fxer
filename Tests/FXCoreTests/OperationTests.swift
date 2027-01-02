import Foundation
import Synchronization
import Testing
@testable import FXCore

/// Two folders and a pretend Trash, with short ways to fill and inspect them.
private final class Desk {
    let temp: TempFolder
    let ops: FileOperations
    var a: String { temp.path + "/a" }
    var b: String { temp.path + "/b" }
    var bin: String { temp.path + "/bin" }

    init(trash: (any Trash)? = nil) throws {
        temp = try TempFolder()
        for name in ["a", "b", "bin"] { try temp.folder(name) }
        let bin = temp.path + "/bin"
        ops = FileOperations(trash: trash ?? FolderTrash { _ in bin })
    }

    func write(_ path: String, _ text: String) throws {
        let full = temp.path + "/" + path
        try FileManager.default.createDirectory(atPath: PathTools.parent(of: full)!, withIntermediateDirectories: true)
        try Data(text.utf8).write(to: URL(filePath: full))
    }

    func read(_ path: String) -> String? { try? String(contentsOfFile: temp.path + "/" + path, encoding: .utf8) }

    /// Everything below, as `path=contents`. Two equal lists mean nothing was lost.
    func tree(_ folder: String = "") -> [String] { contents(temp.path + (folder.isEmpty ? "" : "/" + folder)) }

    /// The same without the Trash.
    func files() -> [String] { tree().filter { !$0.hasPrefix("bin") } }

    func answer(_ resolutions: Resolution..., all: Bool = false) -> FileOperations.Resolver {
        let queue = Mutex(resolutions)
        return { _ in queue.withLock { Decision($0.count > 1 ? $0.removeFirst() : $0[0], appliesToAll: all) } }
    }
}

private func contents(_ root: String) -> [String] {
    (FileManager.default.subpaths(atPath: root) ?? []).sorted().map { name in
        let path = root + "/" + name
        guard let stamp = Stamp(path) else { return name + "?" }
        if stamp.isFolder { return name + "/" }
        if stamp.type == S_IFLNK { return name + "->" + ((try? TreeCopy.linkTarget(path)) ?? "?") }
        return name + "=" + ((try? String(contentsOfFile: path, encoding: .utf8)) ?? "?")
    }
}

private func leftovers(_ root: String) -> [String] { contents(root).filter { $0.contains(Disk.temporaryPrefix) } }

@Suite struct OperationTests {
    // MARK: Copy, move, duplicate

    @Test func whereWhatWasTrashedIsNow() throws {
        let desk = try Desk(), path = desk.a + "/one.txt", files = FileManager.default
        try desk.write("a/one.txt", "1")
        func trash() -> Trashed {
            var ledger = UndoLedger()
            ledger.add(desk.ops.perform(.trash([path])).record)
            return ledger.trashed[0]
        }
        let first = trash()
        #expect(first.path == path && first.whereabouts() == .inTrash)
        // Another file with that name isn't the one that went.
        try desk.write("a/one.txt", "2")
        #expect(first.whereabouts() == .inTrash)
        try files.moveItem(atPath: path, toPath: desk.b + "/other.txt")
        // Put back in Finder.
        try files.moveItem(atPath: first.inTrash, toPath: path)
        #expect(first.whereabouts() == .returned)
        // And gone again, to the same place: that is another time.
        let second = trash()
        #expect(second.inTrash == first.inTrash && second != first && second.whereabouts() == .inTrash)
        try files.moveItem(atPath: second.inTrash, toPath: desk.b + "/elsewhere.txt")
        #expect(second.whereabouts() == .gone)
        // Something else took both of its places.
        try files.moveItem(atPath: desk.b + "/other.txt", toPath: path)
        try desk.write("bin/one.txt", "3")
        #expect(second.whereabouts() == .gone)
    }

    @Test func copyLeavesTheOriginal() throws {
        let desk = try Desk()
        try desk.write("a/x.txt", "one")
        let outcome = desk.ops.perform(.copy([desk.a + "/x.txt"], to: desk.b))
        #expect(outcome.failures.isEmpty)
        #expect(outcome.results == [desk.b + "/x.txt"])
        #expect(desk.read("a/x.txt") == "one" && desk.read("b/x.txt") == "one")
        #expect(outcome.record.name == "Copy of “x.txt”")
    }

    @Test func moveFolderWithContents() throws {
        let desk = try Desk()
        try desk.write("a/dir/deep/x", "1")
        let outcome = desk.ops.perform(.move([desk.a + "/dir"], to: desk.b))
        #expect(outcome.failures.isEmpty)
        #expect(desk.tree("a").isEmpty)
        #expect(desk.read("b/dir/deep/x") == "1")
    }

    @Test func copyIntoTheSameFolderMakesACopy() throws {
        let desk = try Desk()
        try desk.write("a/x.tar.gz", "1")
        desk.ops.perform(.copy([desk.a + "/x.tar.gz"], to: desk.a))
        desk.ops.perform(.duplicate([desk.a + "/x.tar.gz"]))
        #expect(desk.tree("a") == ["x copy 2.tar.gz=1", "x copy.tar.gz=1", "x.tar.gz=1"])
    }

    @Test func moveIntoTheSameFolderDoesNothing() throws {
        let desk = try Desk()
        try desk.write("a/x", "1")
        let outcome = desk.ops.perform(.move([desk.a + "/x"], to: desk.a))
        #expect(outcome.record.steps.isEmpty && outcome.failures.isEmpty)
        #expect(desk.tree("a") == ["x=1"])
    }

    @Test func metadataSurvivesCopying() throws {
        let desk = try Desk()
        try desk.write("a/dir/x", "1")
        let x = desk.a + "/dir/x"
        for path in [x, desk.a + "/dir"] {
            setxattr(path, "com.apple.metadata:_kMDItemUserTags", "tag", 3, 0, 0)
        }
        chmod(x, 0o751)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_000_000), .creationDate: Date(timeIntervalSince1970: 900_000)], ofItemAtPath: x)
        chmod(desk.a + "/dir", 0o555)
        try desk.temp.link("a/link", to: "dir/x")
        try desk.temp.link("a/broken", to: "nowhere")
        let outcome = desk.ops.perform(.copy(["dir", "link", "broken"].map { desk.a + "/" + $0 }, to: desk.b))
        #expect(outcome.failures.isEmpty)
        let made = try FileManager.default.attributesOfItem(atPath: desk.b + "/dir/x")
        #expect(made[.posixPermissions] as? Int == 0o751)
        #expect(made[.modificationDate] as? Date == Date(timeIntervalSince1970: 1_000_000))
        #expect(made[.creationDate] as? Date == Date(timeIntervalSince1970: 900_000))
        #expect(getxattr(desk.b + "/dir/x", "com.apple.metadata:_kMDItemUserTags", nil, 0, 0, 0) == 3)
        #expect(getxattr(desk.b + "/dir", "com.apple.metadata:_kMDItemUserTags", nil, 0, 0, 0) == 3)
        #expect(try TreeCopy.linkTarget(desk.b + "/link") == "dir/x")
        #expect(try TreeCopy.linkTarget(desk.b + "/broken") == "nowhere")
        chmod(desk.b + "/dir", 0o755)
    }

    @Test func folderIntoItselfIsRefused() throws {
        let desk = try Desk()
        try desk.write("a/dir/sub/x", "1")
        try desk.temp.link("b/sneaky", to: desk.a + "/dir/sub")
        let before = desk.tree()
        for target in [desk.a + "/dir", desk.a + "/dir/sub", desk.b + "/sneaky"] {
            #expect(desk.ops.perform(.move([desk.a + "/dir"], to: target)).failures.first?.error == .intoItself("dir"))
            #expect(desk.ops.perform(.copy([desk.a + "/dir"], to: target)).failures.first?.error == .intoItself("dir"))
        }
        #expect(desk.tree() == before)
    }

    @Test func vanishedSourceDoesNotStopTheOthers() throws {
        let desk = try Desk()
        try desk.write("a/y", "1")
        let outcome = desk.ops.perform(.copy([desk.a + "/gone", desk.a + "/y"], to: desk.b))
        #expect(outcome.failures.map(\.error) == [.vanished("gone")])
        #expect(desk.tree("b") == ["y=1"])
    }

    @Test func pipesCopyAndSocketsAreRefusedWithoutHanging() throws {
        let desk = try Desk()
        mkfifo(desk.a + "/pipe", 0o600)
        #expect(desk.ops.perform(.copy([desk.a + "/pipe"], to: desk.b)).failures.isEmpty)
        #expect(Stamp(desk.b + "/pipe")?.type == S_IFIFO)
    }

    @Test func readOnlyFolderIsReportedAndUntouched() throws {
        let desk = try Desk()
        try desk.write("a/x", "1")
        chmod(desk.b, 0o555)
        #expect(desk.ops.perform(.copy([desk.a + "/x"], to: desk.b)).failures.first?.error == .noPermission("b"))
        #expect(desk.ops.perform(.move([desk.a + "/x"], to: desk.b)).failures.first?.error == .noPermission("b"))
        #expect(desk.ops.perform(.newFolder(in: desk.b)).failures.first?.error == .noPermission("b"))
        #expect(desk.read("a/x") == "1")
    }

    @Test func unreadableFileInAFolderLeavesNoHalfCopy() throws {
        let desk = try Desk()
        try desk.write("a/dir/1", "1")
        try desk.write("a/dir/2", "2")
        chmod(desk.a + "/dir/2", 0)
        let outcome = desk.ops.perform(.copy([desk.a + "/dir"], to: desk.b))
        #expect(outcome.failures.count == 1)
        #expect(desk.tree("b").isEmpty)
    }

    @Test func lockedFiles() throws {
        let desk = try Desk()
        try desk.write("a/x", "1")
        let x = desk.a + "/x"
        lchflags(x, UInt32(UF_IMMUTABLE))
        #expect(desk.ops.perform(.trash([x])).failures.first?.error == .locked("x"))
        #expect(desk.ops.perform(.rename(x, to: "y")).failures.first?.error == .locked("x"))
        #expect(desk.ops.perform(.move([x], to: desk.b)).failures.first?.error == .locked("x"))
        #expect(desk.ops.perform(.copy([x], to: desk.b)).failures.isEmpty)
        #expect(desk.read("b/x") == "1")
        #expect(Stamp(desk.b + "/x")?.isLocked == true)
        #expect(leftovers(desk.temp.path).isEmpty)
        // A locked file in the way is not replaced.
        try desk.write("a/new/x", "2")
        let replace = desk.ops.perform(.copy([desk.a + "/new/x"], to: desk.b), resolve: desk.answer(.replace))
        #expect(replace.failures.first?.error == .locked("x"))
        #expect(desk.read("b/x") == "1")
    }

    @Test func folderProtectedByAccessRulesStillCopies() throws {
        let desk = try Desk()
        try desk.write("a/dir/x", "1")
        try shell(["/bin/chmod", "+a", "everyone deny delete", desk.a + "/dir"])
        #expect(desk.ops.perform(.copy([desk.a + "/dir"], to: desk.b)).failures.isEmpty)
        #expect(desk.read("b/dir/x") == "1")
        #expect(try shell(["/bin/ls", "-led", desk.b + "/dir"]).output.contains("deny delete"))
        #expect(leftovers(desk.temp.path).isEmpty)
    }

    // MARK: Conflicts

    @Test func keepBoth() throws {
        let desk = try Desk()
        try desk.write("a/x.txt", "new")
        try desk.write("b/x.txt", "old")
        let outcome = desk.ops.perform(.copy([desk.a + "/x.txt"], to: desk.b), resolve: desk.answer(.keepBoth))
        #expect(desk.tree("b") == ["x 2.txt=new", "x.txt=old"])
        #expect(outcome.results == [desk.b + "/x 2.txt"])
    }

    @Test(arguments: [true, false]) func replaceSendsTheOldOneToTheTrash(moves: Bool) throws {
        let desk = try Desk()
        try desk.write("a/x", "new")
        try desk.write("b/x", "old")
        let before = desk.tree()
        let request: Request = moves ? .move([desk.a + "/x"], to: desk.b) : .copy([desk.a + "/x"], to: desk.b)
        let outcome = desk.ops.perform(request, resolve: desk.answer(.replace))
        #expect(desk.read("b/x") == "new" && desk.read("bin/x") == "old")
        let undone = desk.ops.revert(outcome.record)
        #expect(undone.failure == nil)
        #expect(desk.read("a/x") == "new" && desk.read("b/x") == "old")
        if moves { #expect(desk.tree() == before) }
        #expect(desk.ops.revert(undone.reverted).failure == nil)
        #expect(desk.read("b/x") == "new")
    }

    @Test(arguments: [true, false]) func twoIncomingItemsOfOneNameBothSurvive(moves: Bool) throws {
        let desk = try Desk()
        for (path, text) in [("a/p/x", "first"), ("a/q/x", "second"), ("b/x", "old")] { try desk.write(path, text) }
        let sources = [desk.a + "/p/x", desk.a + "/q/x"], before = desk.files()
        let request: Request = moves ? .move(sources, to: desk.b) : .copy(sources, to: desk.b)
        // Replace all: only what was there before goes.
        let all = desk.ops.perform(request, resolve: desk.answer(.replace, all: true))
        #expect(desk.tree("b") == ["x=first", "x 2=second"])
        #expect(desk.ops.revert(all.record).failure == nil)
        #expect(desk.files() == before)
        // Replace, chosen each time: the second wins, and undo still finds the way back.
        let each = desk.ops.perform(request, resolve: desk.answer(.replace))
        #expect(desk.tree("b") == ["x=second"])
        let undone = desk.ops.revert(each.record)
        #expect(undone.failure == nil)
        #expect(desk.files() == before)
        #expect(desk.ops.revert(undone.reverted).failure == nil)
        #expect(desk.tree("b") == ["x=second"])
    }

    @Test func skipAndCancel() throws {
        let desk = try Desk()
        for name in ["1", "2", "3"] { try desk.write("a/" + name, "new"); try desk.write("b/" + name, "old") }
        let sources = ["1", "2", "3"].map { desk.a + "/" + $0 }
        let outcome = desk.ops.perform(.move(sources, to: desk.b), resolve: desk.answer(.skip, .replace, .cancel))
        #expect(outcome.wasCancelled)
        #expect(desk.tree("a") == ["1=new", "3=new"])
        #expect(desk.tree("b") == ["1=old", "2=new", "3=old"])
        #expect(desk.tree("bin") == ["2=old"])
    }

    @Test func applyToAllStaysWithinItsKind() throws {
        let desk = try Desk()
        for name in ["1", "2"] { try desk.write("a/" + name, "new"); try desk.write("b/" + name, "old") }
        try desk.write("a/thing", "file")
        try desk.write("b/thing/precious", "keep")
        let asked = Mutex(0)
        desk.ops.perform(.copy(["1", "2", "thing"].map { desk.a + "/" + $0 }, to: desk.b)) { conflict in
            asked.withLock { $0 += 1 }
            return conflict.existing.isFolder ? Decision(.skip) : Decision(.replace, appliesToAll: true)
        }
        #expect(asked.withLock { $0 } == 2)
        #expect(desk.read("b/2") == "new" && desk.read("b/thing/precious") == "keep")
    }

    @Test(arguments: [true, false]) func mergeAndUndo(moves: Bool) throws {
        let desk = try Desk()
        try desk.write("a/dir/same", "new")
        try desk.write("a/dir/sub/fresh", "f")
        try desk.write("a/dir/only", "o")
        try desk.write("b/dir/same", "old")
        try desk.write("b/dir/sub/kept", "k")
        let before = desk.tree()
        let request: Request = moves ? .move([desk.a + "/dir"], to: desk.b) : .copy([desk.a + "/dir"], to: desk.b)
        let outcome = desk.ops.perform(request, resolve: desk.answer(.merge, .replace))
        #expect(outcome.failures.isEmpty)
        #expect(desk.tree("b") == ["dir/", "dir/only=o", "dir/same=new", "dir/sub/", "dir/sub/fresh=f", "dir/sub/kept=k"])
        #expect(desk.tree("a").isEmpty == moves)
        let undone = desk.ops.revert(outcome.record)
        #expect(undone.failure == nil)
        if moves { #expect(desk.tree() == before) }
        #expect(desk.tree("b") == ["dir/", "dir/same=old", "dir/sub/", "dir/sub/kept=k"])
        #expect(desk.ops.revert(undone.reverted).failure == nil)
        #expect(desk.read("b/dir/same") == "new" && desk.read("b/dir/sub/fresh") == "f")
    }

    @Test func mergeNeverWritesThroughALink() throws {
        let desk = try Desk()
        try desk.write("a/dir/x", "1")
        try desk.write("elsewhere/x", "mine")
        try desk.temp.link("b/dir", to: "../elsewhere")
        let outcome = desk.ops.perform(.copy([desk.a + "/dir"], to: desk.b), resolve: desk.answer(.merge))
        #expect(desk.read("elsewhere/x") == "mine")
        #expect(outcome.results == [desk.b + "/dir 2"])
    }

    @Test func skippedItemsStayWhenMerging() throws {
        let desk = try Desk()
        try desk.write("a/dir/x", "new")
        try desk.write("a/dir/y", "y")
        try desk.write("b/dir/x", "old")
        desk.ops.perform(.move([desk.a + "/dir"], to: desk.b), resolve: desk.answer(.merge, .skip))
        #expect(desk.tree("a") == ["dir/", "dir/x=new"])
        #expect(desk.tree("b") == ["dir/", "dir/x=old", "dir/y=y"])
    }

    @Test func replacingTheParentIsRefused() throws {
        let desk = try Desk()
        try desk.write("a/name/name", "inner")
        let before = desk.tree()
        for request in [Request.move([desk.a + "/name/name"], to: desk.a), .copy([desk.a + "/name/name"], to: desk.a)] {
            let outcome = desk.ops.perform(request, resolve: desk.answer(.replace))
            #expect(outcome.failures.first?.error == .replacesOwnParent("name"))
        }
        #expect(desk.tree() == before)
    }

    @Test func whatChangedWhileAskingIsAskedAgain() throws {
        let desk = try Desk()
        try desk.write("a/x", "new")
        try desk.write("b/x", "old")
        let path = desk.b + "/x", asked = Mutex(0)
        desk.ops.perform(.copy([desk.a + "/x"], to: desk.b)) { _ in
            let count = asked.withLock { $0 += 1; return $0 }
            if count == 1 { try? Data("edited meanwhile".utf8).write(to: URL(filePath: path)); return Decision(.replace) }
            return Decision(.skip)
        }
        #expect(asked.withLock { $0 } == 2)
        #expect(desk.read("b/x") == "edited meanwhile")
    }

    private struct BrokenTrash: Trash {
        func trash(_ path: String) throws -> String { throw OperationError.noTrash(PathTools.name(of: path)) }
    }

    @Test func withoutATrashNothingIsReplaced() throws {
        let desk = try Desk(trash: BrokenTrash())
        try desk.write("a/x", "new")
        try desk.write("b/x", "old")
        for request in [Request.copy([desk.a + "/x"], to: desk.b), .move([desk.a + "/x"], to: desk.b), .trash([desk.a + "/x"])] {
            #expect(desk.ops.perform(request, resolve: desk.answer(.replace)).failures.first?.error == .noTrash("x"))
        }
        #expect(desk.tree() == ["a/", "a/x=new", "b/", "b/x=old", "bin/"])
    }

    /// Takes the freed name the moment the old item is gone.
    private struct RacingTrash: Trash {
        let inner: FolderTrash
        func trash(_ path: String) throws -> String {
            let moved = try inner.trash(path)
            if PathTools.name(of: path) == "x" { try Data("intruder".utf8).write(to: URL(filePath: path)) }
            return moved
        }
    }

    @Test func aRaceForTheNameLosesNothing() throws {
        let place = try TempFolder()
        let bin = place.path
        let desk = try Desk(trash: RacingTrash(inner: FolderTrash { _ in bin }))
        try desk.write("a/x", "new")
        try desk.write("b/x", "old")
        let outcome = desk.ops.perform(.move([desk.a + "/x"], to: desk.b), resolve: desk.answer(.replace, .skip))
        #expect(desk.read("a/x") == "new")
        #expect(desk.read("b/x") == "intruder")
        #expect(contents(bin) == ["x=old"])
        #expect(outcome.record.steps.count == 1)
    }

    // MARK: Rename and create

    @Test func renameAndCaseOnlyRename() throws {
        let desk = try Desk()
        try desk.write("a/readme", "1")
        try desk.write("a/other", "2")
        let outcome = desk.ops.perform(.rename(desk.a + "/readme", to: "README"))
        #expect(outcome.failures.isEmpty)
        #expect(desk.tree("a") == ["README=1", "other=2"])
        #expect(desk.ops.revert(outcome.record).failure == nil)
        #expect(desk.tree("a") == ["other=2", "readme=1"])
        #expect(desk.ops.perform(.rename(desk.a + "/readme", to: "OTHER")).failures.first?.error == .exists("OTHER"))
        #expect(desk.tree("a") == ["other=2", "readme=1"])
    }

    @Test(arguments: ["", ".", "..", "a/b", String(repeating: "x", count: 256)])
    func badNames(name: String) throws {
        let desk = try Desk()
        try desk.write("a/x", "1")
        #expect(desk.ops.perform(.rename(desk.a + "/x", to: name)).failures.count == 1)
        #expect(desk.tree("a") == ["x=1"])
    }

    @Test func createByPath() throws {
        let desk = try Desk()
        let outcome = desk.ops.perform(.create("src/utils/date.ts", in: desk.a))
        #expect(outcome.results == [desk.a + "/src"])
        #expect(desk.tree("a") == ["src/", "src/utils/", "src/utils/date.ts="])
        desk.ops.perform(.create("src/utils/time.ts", in: desk.a))
        desk.ops.perform(.create("docs/img/", in: desk.a))
        #expect(desk.tree("a") == ["docs/", "docs/img/", "src/", "src/utils/", "src/utils/date.ts=", "src/utils/time.ts="])
        // The first create is no longer as FXer left it.
        #expect(desk.ops.revert(outcome.record).failure == .changed("src"))
    }

    @Test(arguments: ["../x", "a/../../x", "/etc/x", "~/x", "", "/", "taken", "taken/x", "out/x", "."])
    func createRefuses(path: String) throws {
        let desk = try Desk()
        try desk.write("a/taken", "1")
        try desk.temp.link("a/out", to: "../b")
        let before = desk.tree()
        #expect(desk.ops.perform(.create(path, in: desk.a)).failures.count == 1)
        #expect(desk.tree() == before)
    }

    @Test func newFolders() throws {
        let desk = try Desk()
        desk.ops.perform(.newFolder(in: desk.a))
        desk.ops.perform(.newFolder(in: desk.a))
        #expect(desk.tree("a") == ["untitled folder/", "untitled folder 2/"])
    }

    @Test func longNamesStayWithinTheLimit() throws {
        let desk = try Desk()
        let name = String(repeating: "é", count: 125) + ".txt"
        try desk.write("a/" + name, "1")
        let outcome = desk.ops.perform(.duplicate([desk.a + "/" + name]))
        #expect(outcome.failures.isEmpty)
        #expect(outcome.results.first?.hasSuffix(" copy.txt") == true)
    }

    @Test func nameParts() {
        #expect(FileNames.split("a.b.txt") == ("a.b", ".txt"))
        #expect(FileNames.split(".env") == (".env", ""))
        #expect(FileNames.split("v1.2", isFolder: true) == ("v1.2", ""))
        #expect(FileNames.split("x.tar.gz") == ("x", ".tar.gz"))
    }

    // MARK: Undo

    @Test func undoAndRedoEverything() throws {
        let desk = try Desk()
        for name in ["1", "2"] { try desk.write("a/" + name, name) }
        try desk.write("a/dir/x", "x")
        let paths = ["1", "2", "dir"].map { desk.a + "/" + $0 }
        for request in [Request.copy(paths, to: desk.b), .move(paths, to: desk.b), .duplicate(paths), .trash(paths),
                        .rename(paths[0], to: "one"), .newFolder(in: desk.b), .create("p/q", in: desk.b)] {
            let before = desk.files()
            let outcome = desk.ops.perform(request)
            let after = desk.files()
            #expect(after != before, "\(request)")
            var ledger = UndoLedger()
            ledger.add(outcome.record)
            for _ in 0..<2 {
                ledger.finish(desk.ops.revert(ledger.takeUndo()!), wasUndo: true)
                #expect(desk.files() == before, "\(request)")
                ledger.finish(desk.ops.revert(ledger.takeRedo()!), wasUndo: false)
                #expect(desk.files() == after, "\(request)")
            }
            ledger.finish(desk.ops.revert(ledger.takeUndo()!), wasUndo: true)
            #expect(desk.files() == before)
        }
    }

    @Test func undoRefusesWhenThingsChanged() throws {
        let desk = try Desk()
        try desk.write("a/dir/x", "1")
        try desk.write("a/y", "2")
        let copy = desk.ops.perform(.copy([desk.a + "/dir"], to: desk.b))
        try desk.write("b/dir/x", "my edits")
        #expect(desk.ops.revert(copy.record).failure == .changed("dir"))
        #expect(desk.read("b/dir/x") == "my edits")

        let move = desk.ops.perform(.move([desk.a + "/y"], to: desk.b))
        try desk.write("a/y", "someone else")
        #expect(desk.ops.revert(move.record).failure == .exists("y"))
        #expect(desk.read("a/y") == "someone else" && desk.read("b/y") == "2")

        let trash = desk.ops.perform(.trash([desk.b + "/y"]))
        try FileManager.default.removeItem(atPath: desk.bin + "/y")
        #expect(desk.ops.revert(trash.record).failure == .vanished("y"))
    }

    @Test func undoChecksEverythingBeforeStarting() throws {
        let desk = try Desk()
        for name in ["1", "2"] { try desk.write("a/" + name, name) }
        let outcome = desk.ops.perform(.copy([desk.a + "/1", desk.a + "/2"], to: desk.b))
        try desk.write("b/1", "changed")
        let undone = desk.ops.revert(outcome.record)
        #expect(undone.failure == .changed("1"))
        #expect(undone.reverted.steps.isEmpty && undone.remaining.steps.count == 2)
        #expect(desk.tree("b") == ["1=changed", "2=2"])
    }

    @Test func finderDroppingsDoNotBlockUndo() throws {
        let desk = try Desk()
        let outcome = desk.ops.perform(.create("p/", in: desk.a))
        try desk.write("a/p/.DS_Store", "finder")
        #expect(desk.ops.revert(outcome.record).failure == nil)
    }

    // MARK: After quitting

    @Test func undoSurvivesQuitting() throws {
        let desk = try Desk(), store = UndoStore(path: desk.temp.path + "/notes/undo.json")
        try desk.write("a/x.txt", "one")
        try desk.write("a/dir/y.txt", "two")
        try desk.write("a/z.txt", "three")
        let before = desk.tree("a")
        var ledger = UndoLedger()
        ledger.add(desk.ops.perform(.copy([desk.a + "/dir"], to: desk.b)).record)
        ledger.add(desk.ops.perform(.move([desk.a + "/x.txt"], to: desk.b)).record)
        ledger.add(desk.ops.perform(.trash([desk.a + "/z.txt"])).record)
        store.save(ledger)
        #expect(Stamp(desk.temp.path + "/notes/undo.json") != nil)
        #expect(try shell(["/usr/bin/stat", "-f", "%Lp", desk.temp.path + "/notes/undo.json"]).output == "600\n")

        var later = store.load()
        #expect(later.undo.count == 3 && later.undo.allSatisfy(\.isEarlier) && later.undo.map(\.name) == ledger.undo.map(\.name))
        // Changed since: refused, as always.
        try desk.write("b/dir/y.txt", "edited")
        let trashed = later.takeUndo(), moved = later.takeUndo(), copied = later.takeUndo()
        #expect(desk.ops.revert(try #require(trashed)).failure == nil)
        #expect(desk.ops.revert(try #require(moved)).failure == nil)
        #expect(desk.tree("a") == before)
        #expect(desk.ops.revert(try #require(copied)).failure != nil && desk.read("b/dir/y.txt") == "edited")
        store.save(later)
        #expect(!Disk.exists(desk.temp.path + "/notes/undo.json")) // Nothing left to keep.
    }

    @Test func undoNotesThatDoNotCount() throws {
        let desk = try Desk(), path = desk.temp.path + "/undo.json"
        try desk.write("a/x.txt", "one")
        var ledger = UndoLedger()
        ledger.add(desk.ops.perform(.rename(desk.a + "/x.txt", to: "y.txt")).record)
        UndoStore(path: path, session: "before the restart").save(ledger)
        #expect(UndoStore(path: path).load().undo.isEmpty)
        #expect(UndoStore(path: path, session: "before the restart").load().undo.count == 1)
        try Data("{\"version\":1".utf8).write(to: URL(filePath: path))
        #expect(UndoStore(path: path).load().undo.isEmpty && UndoStore(path: desk.temp.path + "/none").load().undo.isEmpty)
        #expect(UndoStore.bootSession == UndoStore.bootSession && UndoStore.bootSession.count > 30)
    }

    /// A summary must come out the same in the next launch, and differ when anything differs.
    @Test func summaries() throws {
        let desk = try Desk()
        try desk.write("a/d/x", "1")
        let first = try #require(Disk.fingerprint(desk.a))
        #expect(Disk.fingerprint(desk.a) == first)
        try desk.write("a/d/.DS_Store", "1")
        #expect(Disk.fingerprint(desk.a) == first)
        try FileManager.default.moveItem(atPath: desk.a + "/d/x", toPath: desk.a + "/d/y")
        #expect(Disk.fingerprint(desk.a) != first)
    }

    @Test func aNewOperationClearsRedo() {
        var ledger = UndoLedger()
        let record = OperationRecord(name: "A", steps: [.appeared(path: "/x", fingerprint: 1)])
        ledger.add(record)
        ledger.finish(.init(reverted: ledger.takeUndo()!, remaining: .init(name: "A", steps: []), failure: nil), wasUndo: true)
        #expect(ledger.redo.count == 1)
        ledger.add(record)
        #expect(ledger.redo.isEmpty && ledger.undo.count == 1)
        ledger.add(OperationRecord(name: "nothing", steps: []))
        #expect(ledger.undo.count == 1)
    }

    /// Random operations with random answers. Whatever happens, every file's contents must
    /// still be somewhere, and undoing everything must lead back to the start.
    @Test func nothingIsEverLost() throws {
        for seed in 0..<150 {
            var random = SortTests.SplitMix(state: UInt64(seed))
            let desk = try Desk()
            let names = ["x", "y.txt", "d", "e"]
            var texts: Set<String> = []
            for i in 0..<10 {
                let depth = Int.random(in: 0...2, using: &random)
                let folders = (0..<depth).map { _ in ["d", "e"].randomElement(using: &random)! }
                let path = ([["a", "b"].randomElement(using: &random)!] + folders + [["x", "y.txt", "z"].randomElement(using: &random)!]).joined(separator: "/")
                if desk.read(path) == nil { try desk.write(path, "\(seed)-\(i)"); texts.insert("\(seed)-\(i)") }
            }
            let start = desk.files()
            var ledger = UndoLedger()
            for step in 0..<8 {
                let everything = (FileManager.default.subpaths(atPath: desk.temp.path) ?? []).filter { !$0.hasPrefix("bin") && $0.contains("/") }.sorted()
                let folders = (FileManager.default.subpaths(atPath: desk.temp.path) ?? []).filter {
                    !$0.hasPrefix("bin") && PathTools.isFolder(desk.temp.path + "/" + $0)
                }.sorted()
                guard !everything.isEmpty, let folder = folders.randomElement(using: &random) else { break }
                let picked = (0..<Int.random(in: 1...3, using: &random)).map { _ in desk.temp.path + "/" + everything.randomElement(using: &random)! }
                let request: Request = switch Int.random(in: 0..<9, using: &random) {
                case 0: .copy(picked, to: desk.temp.path + "/" + folder)
                case 1, 2: .move(picked, to: desk.temp.path + "/" + folder)
                case 3: .trash(picked)
                case 4: .duplicate(picked)
                case 6: .compress(picked)
                case 7: .extract(everything.filter { $0.hasSuffix(".zip") }.prefix(2).map { desk.temp.path + "/" + $0 }, to: desk.temp.path + "/" + folder)
                case 8: .setPermissions(picked, [0o700, 0o755, 0o777].randomElement(using: &random)!)
                default: .rename(picked[0], to: names.randomElement(using: &random)!)
                }
                let answers = (0..<20).map { _ in
                    Decision([.merge, .merge, .keepBoth, .replace, .replace, .skip, .cancel].randomElement(using: &random)!, appliesToAll: Bool.random(using: &random))
                }
                let next = Mutex(0)
                let outcome = desk.ops.perform(request) { _ in next.withLock { $0 += 1; return answers[$0 % 20] } }
                ledger.add(outcome.record)
                let left = Set(desk.tree().compactMap { $0.split(separator: "=").dropFirst().first.map(String.init) })
                #expect(texts.isSubset(of: left), "seed \(seed), step \(step): \(request)")
                #expect(leftovers(desk.temp.path).isEmpty)
            }
            while let record = ledger.takeUndo() {
                let undone = desk.ops.revert(record)
                #expect(undone.failure == nil, "seed \(seed): \(record)")
                if undone.failure != nil { break }
            }
            #expect(desk.files() == start, "seed \(seed)")
        }
    }

    @Test func cancelledBeforeStarting() throws {
        let desk = try Desk()
        try desk.write("a/x", "1")
        let control = OperationControl()
        control.cancel()
        let outcome = desk.ops.perform(.copy([desk.a + "/x"], to: desk.b), control: control)
        #expect(outcome.wasCancelled && desk.tree("b").isEmpty)
    }
}

/// Between disks, and on disks that are full, read-only or simple. One at a time: each mounts an image.
@Suite(.serialized) struct OtherDiskTests {
    private func ops(_ disk: TempDisk, _ desk: TempFolder) throws -> FileOperations {
        let there = disk.path, here = desk.path
        try? FileManager.default.createDirectory(atPath: there + "/bin", withIntermediateDirectories: true)
        try desk.folder("bin")
        return FileOperations(trash: FolderTrash { $0.hasPrefix(there) ? there + "/bin" : here + "/bin" })
    }

    @Test func moveAcrossDisksAndBack() throws {
        let disk = try TempDisk(), desk = try TempFolder(), ops = try ops(disk, desk)
        try desk.folder("dir/sub")
        try Data("hello".utf8).write(to: URL(filePath: desk.path + "/dir/sub/x"))
        try desk.link("dir/link", to: "sub/x")
        try desk.file("dir/big", bytes: 3_000_000)
        setxattr(desk.path + "/dir/big", "com.apple.metadata:_kMDItemUserTags", "tag", 3, 0, 0)
        let before = contents(desk.path + "/dir")
        let outcome = ops.perform(.move([desk.path + "/dir"], to: disk.path))
        #expect(outcome.failures.isEmpty)
        #expect(!Disk.exists(desk.path + "/dir"))
        #expect(contents(disk.path + "/dir") == before)
        #expect(getxattr(disk.path + "/dir/big", "com.apple.metadata:_kMDItemUserTags", nil, 0, 0, 0) == 3)
        let undone = ops.revert(outcome.record)
        #expect(undone.failure == nil)
        #expect(contents(desk.path + "/dir") == before)
        #expect(!Disk.exists(disk.path + "/dir"))
        #expect(leftovers(disk.path).isEmpty && leftovers(desk.path).isEmpty)
    }

    @Test func fullDiskKeepsTheOriginalAndLeavesNothing() throws {
        let disk = try TempDisk(), desk = try TempFolder(), ops = try ops(disk, desk)
        try desk.file("huge", bytes: 40_000_000)
        try desk.file("small", bytes: 10)
        // Not all zeros, which the disk could store for free.
        try shell(["/bin/dd", "if=/dev/urandom", "of=" + desk.path + "/huge", "bs=1m", "count=40"])
        for request in [Request.move([desk.path + "/huge", desk.path + "/small"], to: disk.path), .copy([desk.path + "/huge"], to: disk.path)] {
            let outcome = ops.perform(request)
            #expect(outcome.failures.map(\.error) == [.diskFull])
            #expect(outcome.record.steps.isEmpty)
        }
        #expect(Stamp(desk.path + "/huge")?.size == 41_943_040)
        #expect(Disk.exists(desk.path + "/small"))
        #expect(leftovers(disk.path).isEmpty)
        #expect(!Disk.exists(disk.path + "/huge"))
    }

    @Test func fullDiskWhileReplacingKeepsTheOldOne() throws {
        let disk = try TempDisk(), desk = try TempFolder(), ops = try ops(disk, desk)
        try shell(["/bin/dd", "if=/dev/urandom", "of=" + desk.path + "/x", "bs=1m", "count=40"])
        try Data("old".utf8).write(to: URL(filePath: disk.path + "/x"))
        let outcome = ops.perform(.move([desk.path + "/x"], to: disk.path)) { _ in Decision(.replace) }
        #expect(outcome.failures.map(\.error) == [.diskFull])
        #expect(try String(contentsOfFile: disk.path + "/x", encoding: .utf8) == "old")
        #expect(Disk.exists(desk.path + "/x"))
    }

    @Test func cancellingMidwayLeavesNothing() throws {
        let disk = try TempDisk(megabytes: 400), desk = try TempFolder(), ops = try ops(disk, desk)
        try shell(["/bin/dd", "if=/dev/urandom", "of=" + desk.path + "/big", "bs=1m", "count=300"])
        let control = OperationControl(), source = desk.path + "/big", target = disk.path
        // A thread of its own: a task can wait for its turn behind other tests until the move is over.
        let isEarly = Mutex(false)
        let canceller = Thread {
            while control.progress.done == 0 { usleep(500) }
            let isThere = Disk.exists(target + "/big")
            isEarly.withLock { $0 = !isThere }
            control.cancel()
        }
        canceller.qualityOfService = .userInteractive
        canceller.start()
        let outcome = ops.perform(.move([source], to: target), control: control)
        #expect(isEarly.withLock { $0 })
        #expect(outcome.wasCancelled)
        #expect(Disk.exists(source) && !Disk.exists(target + "/big"))
        #expect(leftovers(target).isEmpty)
        #expect(outcome.record.steps.isEmpty)
    }

    @Test func originalsThatCannotGoAreNotCopiedFirst() throws {
        let disk = try TempDisk(), desk = try TempFolder(), ops = try ops(disk, desk)
        try desk.folder("dir")
        try desk.file("dir/x", bytes: 5)
        lchflags(desk.path + "/dir/x", UInt32(UF_IMMUTABLE))
        #expect(ops.perform(.move([desk.path + "/dir"], to: disk.path)).failures.first?.error == .locked("x"))
        #expect(!Disk.exists(disk.path + "/dir"))
    }

    @Test func fileChangedAfterCopyingIsKept() throws {
        let disk = try TempDisk(), desk = try TempFolder()
        try desk.folder("dir")
        for name in ["1", "2"] { try Data(name.utf8).write(to: URL(filePath: desk.path + "/dir/" + name)) }
        let copy = try TreeCopy(of: desk.path + "/dir", in: disk.path, control: OperationControl())
        try copy.verify()
        try copy.commit(to: disk.path + "/dir")
        try Data("edited late".utf8).write(to: URL(filePath: desk.path + "/dir/1"))
        try Data("brand new".utf8).write(to: URL(filePath: desk.path + "/dir/3"))
        #expect(throws: OperationError.originalKept("dir")) { try copy.removeOriginal() }
        #expect(contents(desk.path + "/dir") == ["1=edited late", "3=brand new"])
        #expect(contents(disk.path + "/dir") == ["1=1", "2=2"])
    }

    @Test func lockedCompressedFileStaysReadable() throws {
        let disk = try TempDisk(), desk = try TempFolder(), ops = try ops(disk, desk)
        let text = String(repeating: "compress me ", count: 20_000)
        try Data(text.utf8).write(to: URL(filePath: desk.path + "/plain"))
        try shell(["/usr/bin/ditto", "--hfsCompression", desk.path + "/plain", desk.path + "/packed"])
        #expect(Stamp(desk.path + "/packed")!.flags & UInt32(UF_COMPRESSED) != 0)
        lchflags(desk.path + "/packed", Stamp(desk.path + "/packed")!.flags | UInt32(UF_IMMUTABLE))
        #expect(ops.perform(.copy([desk.path + "/packed"], to: disk.path)).failures.isEmpty)
        #expect(ops.perform(.duplicate([desk.path + "/packed"])).failures.isEmpty)
        for copy in [disk.path + "/packed", desk.path + "/packed copy"] {
            #expect(try String(contentsOfFile: copy, encoding: .utf8) == text)
            #expect(Stamp(copy)?.isLocked == true)
        }
        lchflags(disk.path + "/packed", 0)
    }

    @Test func aMountedDiskIsNotAFolderToMove() throws {
        let disk = try TempDisk(), desk = try TempFolder(), ops = try ops(disk, desk)
        try Data("safe".utf8).write(to: URL(filePath: disk.path + "/x"))
        let holder = PathTools.parent(of: disk.path)!
        #expect(ops.perform(.move([disk.path], to: desk.path)).failures.first?.error == .isDisk("disk"))
        #expect(ops.perform(.trash([disk.path])).failures.first?.error == .isDisk("disk"))
        #expect(throws: OperationError.isDisk("disk")) { try TreeCopy.canRemove(holder) }
        #expect(try String(contentsOfFile: disk.path + "/x", encoding: .utf8) == "safe")
    }

    @Test func damagedCopyIsNoticed() throws {
        let disk = try TempDisk(), desk = try TempFolder()
        try Data("good".utf8).write(to: URL(filePath: desk.path + "/x"))
        let copy = try TreeCopy(of: desk.path + "/x", in: disk.path, control: OperationControl())
        try Data("bad!".utf8).write(to: URL(filePath: copy.temporary))
        #expect(throws: OperationError.notVerified("x")) { try copy.verify() }
        copy.discard()
        #expect(leftovers(disk.path).isEmpty)
    }

    @Test(arguments: ["ExFAT", "MS-DOS"]) func simpleDisks(format: String) throws {
        let disk = try TempDisk(megabytes: 40, format: format), desk = try TempFolder(), ops = try ops(disk, desk)
        try desk.folder("dir")
        try Data("one".utf8).write(to: URL(filePath: desk.path + "/dir/x.txt"))
        setxattr(desk.path + "/dir/x.txt", "com.apple.metadata:_kMDItemUserTags", "tag", 3, 0, 0)
        let move = ops.perform(.move([desk.path + "/dir"], to: disk.path))
        #expect(move.failures.isEmpty)
        #expect(try String(contentsOfFile: disk.path + "/dir/x.txt", encoding: .utf8) == "one")
        #expect(!Disk.exists(desk.path + "/dir"))
        // No overwriting here either.
        try Data("two".utf8).write(to: URL(filePath: disk.path + "/dir/y.txt"))
        #expect(ops.perform(.rename(disk.path + "/dir/y.txt", to: "x.txt")).failures.first?.error == .exists("x.txt"))
        #expect(ops.perform(.rename(disk.path + "/dir/y.txt", to: "Y.txt")).failures.isEmpty)
        #expect(try String(contentsOfFile: disk.path + "/dir/x.txt", encoding: .utf8) == "one")
    }
}

@Suite struct DropRuleTests {
    private func action(_ from: [String], _ to: String, copy: Bool = true, move: Bool = true, same: Bool?) -> DropRule.Action? {
        DropRule.action(for: from, onto: to, canCopy: copy, canMove: move, sameDisk: same)
    }

    @Test func finderRules() {
        #expect(action(["/a/x"], "/b", same: true) == .move)
        #expect(action(["/a/x"], "/b", same: false) == .copy)
        #expect(action(["/a/x"], "/b", same: nil) == .copy)
        #expect(action(["/a/x"], "/b", move: false, same: true) == .copy)
        #expect(action(["/a/x"], "/b", copy: false, same: false) == .move)
        #expect(action(["/a/x"], "/b", copy: false, move: false, same: true) == nil)
    }

    @Test func pointlessOrImpossibleDrops() {
        #expect(action(["/a/x"], "/a", same: true) == nil)
        #expect(action(["/a/x"], "/a", move: false, same: true) == .copy)
        #expect(action(["/a/x"], "/a/x", same: true) == nil)
        #expect(action(["/a/x"], "/a/x/y", move: false, same: true) == nil)
        #expect(action(["/a/x"], "/a/xy", same: true) == .move)
        #expect(action([], "/a", same: true) == nil)
    }
}

/// What the app's own checks may change.
@Suite struct GroundTests {
    @Test func onlyWhatIsBelowIsInside() throws {
        let temp = try TempFolder(), own = temp.path + "/own", other = temp.path + "/other"
        for folder in [own + "/deep", temp.path + "/own-not", other] { try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true) }
        for file in [own + "/a", temp.path + "/own-not/a", other + "/a"] { try Data().write(to: URL(filePath: file)) }
        try FileManager.default.createSymbolicLink(atPath: own + "/link", withDestinationPath: other)
        let ground = Ground(own)

        let inside: [Request] = [
            .trash([own + "/a"]), .trash([own + "/link"]), .rename(own + "/a", to: "b"), .newFolder(in: own), .newFolder(in: own + "/deep"), .copy([other + "/a"], to: own),
            .create("x/y.txt", in: own), .extract([own + "/a.zip"]), .duplicate([own + "/gone/later"]),
        ]
        for request in inside { #expect(ground.outside(request) == [], "\(request)") }
        let outside: [Request] = [
            .trash([other + "/a"]), .trash([own + "/a", other + "/a"]), .trash([own]), .trash([temp.path + "/own-not/a"]), .trash([own + "/link/a"]), .trash([own + "/../other/a"]),
            .rename(own + "/a", to: "../other/b"), .newFolder(in: other), .newFolder(in: own + "/link"), .copy([own + "/a"], to: other), .move([other + "/a"], to: own),
            .create("../other/x", in: own), .extract([own + "/a.zip"], to: other), .setLocked([other + "/a"], true), .setPermissions(["/"], 0o644), .setOpener(other + "/a", nil),
            .compress([other + "/a"]), .duplicate([other + "/gone/later"]),
        ]
        for request in outside { #expect(ground.outside(request) != [], "\(request)") }
    }

    @Test func undoingIsAChange() throws {
        let temp = try TempFolder(), own = temp.path + "/own", other = temp.path + "/other", bin = own + "/bin"
        for folder in [bin, other] { try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true) }
        let operations = FileOperations(trash: FolderTrash { _ in bin }), ground = Ground(own)
        #expect(ground.outside(operations.perform(.newFolder(in: own)).record) == [])
        #expect(ground.outside(operations.perform(.newFolder(in: other)).record).count == 1)
    }
}

