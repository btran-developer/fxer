import Foundation
import Testing
@testable import FXCore

/// Putting a file together from what a difference shows.
@Suite struct DiffLinesTests {
    /// As git compares them.
    private func diff(_ old: String, _ new: String) throws -> Diff {
        let temp = try TempFolder()
        for (name, text) in [("old", old), ("new", new)] { try Data(text.utf8).write(to: URL(filePath: temp.path + "/" + name)) }
        return try #require(Diff.load(from: temp.path + "/old", to: temp.path + "/new"))
    }

    private func without(_ rows: ClosedRange<Int>, _ old: String, _ new: String, _ shown: Diff? = nil) throws -> String? {
        try (shown ?? diff(old, new)).discarding(rows, old: Array(old.utf8), new: Array(new.utf8)).map { String(decoding: $0, as: UTF8.self) }
    }

    @Test func oneChangeOfSeveral() throws {
        let old = (1...30).map { "line \($0)\n" }.joined()
        let new = old.replacingOccurrences(of: "line 5\n", with: "FIVE\n").replacingOccurrences(of: "line 20\n", with: "").replacingOccurrences(of: "line 28\n", with: "line 28\nmore\n")
        let shown = try diff(old, new)
        #expect(shown.changes.map { shown.changedLines(in: $0) } == [2, 1, 1])
        #expect(try without(shown.changes[0], old, new) == new.replacingOccurrences(of: "FIVE\n", with: "line 5\n"))
        #expect(try without(shown.changes[1], old, new) == new.replacingOccurrences(of: "line 21\n", with: "line 20\nline 21\n"))
        #expect(try without(shown.changes[2], old, new) == new.replacingOccurrences(of: "more\n", with: ""))
    }

    @Test func onlySomeLinesOfAChange() throws {
        let old = "a\nrising: old\nz\n", new = "a\nrising: new\nspring: yes\nz\n", shown = try diff(old, new)
        let first = try #require(shown.changes.first)
        #expect(shown.changes.count == 1 && shown.changedLines(in: first) == 3)
        #expect(try without(first.lowerBound...first.lowerBound + 1, old, new) == "a\nrising: old\nspring: yes\nz\n")
        #expect(try without(first.upperBound...first.upperBound, old, new) == "a\nrising: new\nz\n")
        #expect(try without(first.lowerBound...first.lowerBound, old, new) == "a\nrising: old\nrising: new\nspring: yes\nz\n")
        // Lines around it make no difference.
        #expect(try without(0...shown.lines.count - 1, old, new) == old)
    }

    @Test func endsOfLinesStay() throws {
        for (old, new) in [("a\nb", "a\nb\nc\n"), ("a\nb\n", "a"), ("a\nb", "a\nB"), ("", "a\n"), ("a\r\nb\r\nc\r\n", "a\r\nB\r\nc\r\n"), ("a\r\nb\n", "a\r\nB\n"), ("ä\u{1F1E9}\n\n", "\n")] {
            let shown = try diff(old, new)
            #expect(try without(0...shown.lines.count - 1, old, new) == old)
            #expect(shown.changes.count == 1)
        }
        // What had no end gets one when something stands behind it now.
        let shown = try diff("a\nb", "a\nc\nd\n"), row = try #require(shown.lines.firstIndex { $0.kind == .removed })
        #expect(try without(row...row, "a\nb", "a\nc\nd\n") == "a\nb\nc\nd\n")
    }

    /// Git may store other line ends than the file has.
    @Test func linesFromGitTakeTheFilesEnds() throws {
        let shown = try diff("a\nb\nc\n", "a\nB\nc\n")
        #expect(try without(shown.changes[0], "a\nb\nc\n", "a\r\nB\r\nc\r\n", shown) == "a\r\nb\r\nc\r\n")
    }

    @Test func anotherFileIsRefused() throws {
        let shown = try diff("a\nb\nc\n", "a\nB\nc\n")
        #expect(try without(shown.changes[0], "a\nb\nc\n", "x\nB\nc\n", shown) == nil)
        #expect(try without(shown.changes[0], "a\nb\nc\n", "a\n", shown) == nil)
        #expect(try without(shown.changes[0], "", "a\nB\nc\n", shown) == nil)
    }

    /// Whatever the two files are: all of it leads back to the old one, change by change too, and none of it leaves the new one.
    @Test func anyTwoFiles() throws {
        var random = SystemRandomNumberGenerator()
        for _ in 0..<60 {
            func text() -> String { (0..<Int.random(in: 0...25, using: &random)).map { _ in ["a", "b", "c", "-- x", "++ y", "", "é"].randomElement(using: &random)! + "\n" }.joined() }
            var old = text(), new = text()
            if Bool.random(using: &random) { new = String((old + new).dropLast()) }
            if Bool.random(using: &random) { old = String(old.dropLast()) }
            var shown = try diff(old, new)
            guard !shown.lines.isEmpty else { continue }
            #expect(try without(0...shown.lines.count - 1, old, new) == old, "\(old.debugDescription) \(new.debugDescription)")
            if let row = shown.lines.firstIndex(where: { $0.kind == .context }) { #expect(try without(row...row, old, new) == new) }
            var left = new
            for _ in 0..<60 {
                guard let next = shown.changes.randomElement(using: &random) else { break }
                left = try #require(try without(next, old, left))
                shown = try diff(old, left)
            }
            #expect(left == old, "\(old.debugDescription) \(new.debugDescription)")
        }
    }
}

/// Discarding some lines of a file on the disk.
@Suite struct LineDiscardTests {
    private final class Place {
        let temp: TempFolder, ops: FileOperations
        var root: String { temp.path + "/work" }
        var file: String { root + "/a.txt" }

        init(_ text: String) throws {
            temp = try TempFolder()
            for name in ["work", "bin", "support"] { try temp.folder(name) }
            let bin = temp.path + "/bin"
            ops = FileOperations(trash: FolderTrash { _ in bin })
            try write(text)
        }

        func write(_ text: String) throws { try Data(text.utf8).write(to: URL(filePath: file)) }
        func read() -> String? { try? String(contentsOfFile: file, encoding: .utf8) }
        func wish(_ change: ChangedFile, _ rows: ClosedRange<Int>? = nil) throws -> LineDiscard.Wish {
            let diff = try #require(change.kept?.copy.map { Diff.load(from: $0, to: file) } ?? Diff.load(change, in: root))
            return try LineDiscard.Wish(change, at: file, in: root, diff, rows: rows ?? #require(diff.changes.first))
        }
    }

    private static let long = (1...20).map { "line \($0)\n" }.joined()
    private static let edited = long.replacingOccurrences(of: "line 3\n", with: "THREE\n").replacingOccurrences(of: "line 17\n", with: "SEVENTEEN\n")

    @Test func sinceItWasKept() throws {
        let place = try Place(Self.long), folders = KeptFolders(in: place.temp.path + "/support"), copies = try folders.copies(of: folders.add(place.root))
        #expect(chmod(place.file, 0o640) == 0)
        try place.write(Self.edited)
        #expect(chmod(place.file, 0o640) == 0 && setxattr(place.file, "note", "x", 1, 0, 0) == 0)
        #expect(try shell(["/bin/chmod", "+a", "everyone deny delete_child", place.file]).status == 0)
        let change = try #require(copies.look()?.changes.first), wish = try place.wish(change)
        #expect(!wish.isAll && wish.diff.changes.count == 2)
        let lines = try LineDiscard.make(wish).get(), outcome = place.ops.perform(.discardLines(lines))
        #expect(outcome.failures.isEmpty && lines.lineCount == 2)
        #expect(place.read() == Self.edited.replacingOccurrences(of: "THREE\n", with: "line 3\n"))
        // It is the same file but for that.
        #expect(Stamp.mode(place.file) == 0o640 && Disk.attribute("note", of: place.file) != nil && Disk.hasACL(place.file))
        #expect(copies.look()?.changes.map(\.path) == ["a.txt"])

        // There and back again.
        let undone = place.ops.revert(outcome.record)
        #expect(undone.failure == nil && place.read() == Self.edited && Disk.hasACL(place.file))
        #expect(place.ops.revert(undone.reverted).failure == nil && place.read() != Self.edited)

        // With the last one gone, there is nothing left to review.
        let rest = try place.wish(#require(copies.look()?.changes.first))
        #expect(rest.isAll)
        #expect(try place.ops.perform(.discardLines(LineDiscard.make(rest).get())).failures.isEmpty)
        #expect(place.read() == Self.long && copies.look()?.changes == [])
    }

    @Test func sinceItWasStaged() throws {
        let place = try Place(Self.long)
        try git(place.root, "init", "-q")
        try git(place.root, "add", "-A")
        let staged = Self.long.replacingOccurrences(of: "line 10\n", with: "TEN\n")
        try git(place.root, "commit", "-qm", "one")
        try place.write(staged)
        try git(place.root, "add", "-A")
        try place.write(staged.replacingOccurrences(of: "line 3\n", with: "THREE\n").replacingOccurrences(of: "line 17\n", with: "SEVENTEEN\n"))
        let changes = try #require(GitStatus.load(place.root)?.changes)
        let change = try #require(changes.first { $0.section == .notStaged }), index = try #require(changes.first { $0.section == .staged })
        #expect(try place.ops.perform(.discardLines(LineDiscard.make(place.wish(change)).get())).failures.isEmpty)
        #expect(place.read() == staged.replacingOccurrences(of: "line 17\n", with: "SEVENTEEN\n"))
        // What is staged is git's.
        #expect(try LineDiscard.make(place.wish(index)) == .failure(.impossible))
        #expect(try git(place.root, "show", ":a.txt").output == staged)
    }

    /// An agent works on while somebody reads.
    @Test func aFileThatChangedIsLeftAlone() throws {
        let place = try Place(Self.long), folders = KeptFolders(in: place.temp.path + "/support"), copies = try folders.copies(of: folders.add(place.root))
        try place.write(Self.edited)
        let wish = try place.wish(#require(copies.look()?.changes.first)), lines = try LineDiscard.make(wish).get()
        let later = Self.edited + "more\n"
        try place.write(later)
        #expect(LineDiscard.make(wish) == .failure(.changed))
        #expect(place.ops.perform(.discardLines(lines)).failures.map(\.error) == [.changed("a.txt")])
        #expect(place.read() == later)
        try FileManager.default.removeItem(atPath: place.file)
        #expect(LineDiscard.make(wish) == .failure(.changed))
        #expect(place.ops.perform(.discardLines(lines)).failures.map(\.error) == [.vanished("a.txt")])
        #expect(!Disk.exists(place.file))
    }

    @Test func aLockedFileStays() throws {
        let place = try Place(Self.long), folders = KeptFolders(in: place.temp.path + "/support"), copies = try folders.copies(of: folders.add(place.root))
        try place.write(Self.edited)
        let lines = try LineDiscard.make(place.wish(#require(copies.look()?.changes.first))).get()
        #expect(lchflags(place.file, UInt32(UF_IMMUTABLE)) == 0)
        #expect(place.ops.perform(.discardLines(lines)).failures.map(\.error) == [.locked("a.txt")])
        #expect(place.read() == Self.edited && (try? FileManager.default.contentsOfDirectory(atPath: place.root)) == ["a.txt"])
    }
}
