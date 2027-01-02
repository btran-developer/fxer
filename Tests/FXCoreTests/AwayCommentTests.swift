import Foundation
import Testing
@testable import FXCore

/// Comments while somebody looks at a branch: where they are shown, and those that aren't about the files in a folder.
@Suite struct AwayCommentTests {
    private func rows(_ text: String, from first: Int = 1, to last: Int = .max) -> [ReviewComment.Line] { ReviewComment.Line.all(in: text).filter { ($0.new ?? 0) >= first && ($0.new ?? 0) <= last } }
    private func comment(_ line: Int, _ quote: String, blob: String? = nil) throws -> ReviewComment {
        try #require(ReviewComment(path: "a.ts", lines: quote.split(separator: "\n").enumerated().map { .init(old: nil, new: line + $0, text: String($1)) }, text: "x", blob: blob))
    }

    private let commit = "head\n}\nsame\n}\nmiddle\n}\ntail\n}\nend\n"

    @Test func linesMovedByWhatIsNotCommitted() throws {
        // Two lines more in the folder, before the middle.
        let folder = "head\n}\nsame\n}\nnew one\n}\nmiddle\n}\ntail\n}\nend\n", shown = ShownLines(blob: "b", old: "a", shown: commit, folder: folder)
        #expect(shown.place(of: try comment(2, "}"), in: rows(commit)) == 1)
        // The same bracket is there four times. This is the one after the tail.
        #expect(shown.place(of: try comment(10, "}"), in: rows(commit)) == 7)
        #expect(shown.place(of: try comment(7, "middle"), in: rows(commit)) == 4)
        // Only in the folder, or not to be told apart.
        #expect(shown.place(of: try comment(5, "new one"), in: rows(commit)) == nil)
        #expect(shown.place(of: try comment(5, "new one\n}"), in: rows(commit)) == nil)
        // Outside of what is on show.
        #expect(shown.place(of: try comment(7, "middle"), in: rows(commit, from: 7)) == nil)
    }

    @Test func aBracketThatCanNotBeToldApartIsNotShown() throws {
        let shown = ShownLines(blob: "b", old: nil, shown: "a\n}\nb\n}\nc\n", folder: "x\n}\ny\n}\nz\n")
        #expect(shown.place(of: try comment(2, "}"), in: rows("a\n}\nb\n}\nc\n")) == nil)
        // Written on this very version, there is no doubt.
        #expect(shown.place(of: try comment(4, "}", blob: "b"), in: rows("a\n}\nb\n}\nc\n")) == 3)
        #expect(shown.place(of: try comment(4, "}", blob: "older"), in: rows("a\n}\nb\n}\nc\n")) == nil)
    }

    @Test func thoseWithoutARowAreKnown() throws {
        let shown = ShownLines(blob: "b", old: "a", shown: commit, folder: nil), all = rows(commit)
        let there = try comment(5, "middle", blob: "older"), gone = try comment(3, "was here", blob: "older"), bracket = try comment(2, "}", blob: "older"), file = try #require(ReviewComment(path: "a.ts", text: "x"))
        #expect(shown.strays(among: [gone, there, file, bracket], in: all) == [.init(comment: bracket, isThere: false, line: nil), .init(comment: gone, isThere: false, line: nil)])
        // Still in the file, where nothing changes any more.
        #expect(shown.strays(among: [there], in: rows(commit, from: 7)) == [.init(comment: there, isThere: true, line: 5)])
        let removed = try #require(ReviewComment(path: "a.ts", lines: [.init(old: 4, new: nil, text: "old")], text: "x", blob: "a"))
        #expect(shown.strays(among: [removed], in: all) == [.init(comment: removed, isThere: true, line: 4)])
        #expect(ShownLines(blob: "c", old: "a2", shown: commit, folder: nil).strays(among: [removed], in: all) == [.init(comment: removed, isThere: false, line: nil)])
    }

    @Test func onlyThoseOnChangedLinesLeaveTheirPlace() throws {
        let shown = ShownLines(blob: "b", old: "a", shown: "new\none, changed\ntwo\nthree, changed\nfour\n", folder: nil), all = rows("new\none, changed\ntwo\nthree, changed\nfour\n")
        let one = try comment(1, "one", blob: "older"), two = try comment(2, "two", blob: "older"), three = try comment(3, "three", blob: "older"), four = try comment(4, "four", blob: "older")
        #expect([one, two, three, four].map { shown.place(of: $0, in: all) } == [nil, 2, nil, 4])
        #expect(shown.strays(among: [four, three, two, one], in: all).map(\.comment) == [one, three])
    }

    @Test func aNewOneGetsTheNumbersOfTheFolder() throws {
        let folder = "head\n}\nsame\n}\nnew one\n}\nmiddle\n}\ntail\n}\nend\n", shown = ShownLines(blob: "b", old: "a", shown: commit, folder: folder)
        let moved = shown.noted([.init(old: nil, new: 7, text: "tail"), .init(old: nil, new: 8, text: "}")])
        #expect(moved.lines.map(\.new) == [9, 10] && moved.blob == nil)
        let gone = ShownLines(blob: "b", old: "a", shown: "a\nwas here\nc\n", folder: "a\nc\n").noted([.init(old: nil, new: 2, text: "was here")])
        #expect(gone.lines.map(\.new) == [2] && gone.blob == "b")
        // On something that isn't in the folder at all.
        #expect(ShownLines(blob: "b", old: "a", shown: commit, folder: nil).noted([.init(old: nil, new: 2, text: "}")]).blob == "b")
        #expect(shown.noted([.init(old: 3, new: nil, text: "x")]).blob == "a")
    }

    @Test func removedLines() throws {
        let rows: [ReviewComment.Line] = [.init(old: 1, new: nil, text: "}"), .init(old: 2, new: 1, text: "}"), .init(old: 3, new: nil, text: "}"), .init(old: 4, new: nil, text: "once")]
        let shown = ShownLines(blob: "b", old: "a", shown: "}\n", folder: nil)
        func removed(_ line: Int, _ text: String, _ blob: String?) throws -> ReviewComment { try #require(ReviewComment(path: "a", lines: [.init(old: line, new: nil, text: text)], text: "x", blob: blob)) }
        #expect(shown.place(of: try removed(3, "}", "a"), in: rows) == 2)
        #expect(shown.place(of: try removed(3, "}", nil), in: rows) == nil)
        #expect(shown.place(of: try removed(9, "once", nil), in: rows) == 3)
    }

    @Test func inOtherListsItIsShownOnlyWhereThatIsCertain() throws {
        let lines = rows("}\na\n}\n")
        #expect(try comment(9, "}").place(in: lines) == 2)
        #expect(try comment(9, "}", blob: "b").place(in: lines) == nil)
        #expect(try comment(9, "a", blob: "b").place(in: lines) == 1)
        #expect(ReviewComment.prompt([try comment(9, "a", blob: "b")], in: "/p").contains("line number is from a commit"))
    }

    // MARK: What they are about

    @Test(arguments: [AwaySubject.What.branch("refs/heads/fix/ä b"), .request(remote: "my/origin", number: 128)]) func theNameSaysWhatItIsAbout(what: AwaySubject.What) {
        let subject = AwaySubject(what, in: "/p/.git")
        #expect(AwaySubject(subject.key) == subject && AwaySubject.folder(of: subject.key) == "/p/.git")
        #expect(AwaySubject("/p/branch/x") == nil && AwaySubject.folder(of: "/p") == "/p")
    }

    @Test func theyAreKeptByThemselves() throws {
        let temp = try TempFolder(), store = CommentStore(in: temp.path), place = temp.path + "/p/.git"
        try FileManager.default.createDirectory(atPath: place, withIntermediateDirectories: true)
        let subject = AwaySubject(.request(remote: "origin", number: 1), in: place), other = AwaySubject(.request(remote: "origin", number: 2), in: place)
        for (index, root) in [subject.key, other.key, temp.path + "/p"].enumerated() {
            var comments = ReviewComments()
            comments.add(try comment(index + 1, "x"))
            #expect(store.save(comments, on: root))
        }
        #expect(store.all().count == 3 && store.all()[subject.key]?.all.first?.first == 1 && store.all()[other.key]?.all.first?.first == 2)
        // They go with the repository, and not because nothing has their name.
        let later = Date.now.addingTimeInterval(40 * 24 * 3_600)
        #expect(store.overdue().isEmpty && store.overdue(now: later).isEmpty)
        try FileManager.default.removeItem(atPath: temp.path + "/p")
        #expect(store.overdue().isEmpty && Set(store.overdue(now: later)) == [subject.key, other.key, temp.path + "/p"])
    }

    @Test func theMessageSaysThatTheFilesAreElsewhere() throws {
        let text = ReviewComment.prompt([try comment(12, "let b"), try comment(3, "let a")], about: "MR 128", isRequest: true, by: "Mara Lind", into: "origin/main")
        #expect(text.hasPrefix("My review comments on MR 128 (Mara Lind), into origin/main:\n\n") && text.contains("not about the files in this folder. Please change nothing here for them."))
        #expect(text.contains("1. a.ts, line 3\n   > let a\n\n   x\n\n2. a.ts, line 12\n   > let b"))
        let branch = ReviewComment.prompt([try comment(1, "a")], about: "lamp\u{1b}[2J", isRequest: false, by: nil, into: nil)
        #expect(branch.hasPrefix("My review comments on the branch lamp") && !branch.contains("\u{1b}") && branch.contains("isn’t checked out here"))
    }

    @Test func copyingKeepsThemUntilTheyAreForgotten() throws {
        var comments = ReviewComments()
        comments.add(try comment(1, "a"))
        comments.add(try comment(2, "b"))
        let now = Date.now, later = now.addingTimeInterval(31 * 24 * 3_600), id = comments.all[0].id
        #expect(comments.expired(later).isEmpty)
        #expect(comments.copyAll(at: now).count == 2 && comments.all.count == 2 && comments.all.allSatisfy { $0.number == nil } && comments.listed.isEmpty)
        #expect(comments.expired(now).isEmpty && comments.expired(later).count == 2)
        // One that was changed since is still to be copied.
        comments.change(id, to: "another word")
        #expect(comments.expired(later) == [comments.all[1].id])
        comments.remove([id])
        #expect(comments.all.count == 1)
    }
}
