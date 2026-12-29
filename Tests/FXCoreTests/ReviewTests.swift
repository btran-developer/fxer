import Foundation
import Testing
@testable import FXCore

@Suite struct ReviewTests {
    private let diff: [ReviewComment.Line] = [
        .init(old: nil, new: nil, text: "func tide()"), .init(old: 7, new: 7, text: "let a = 1"), .init(old: 8, new: nil, text: "let moon = false"),
        .init(old: nil, new: 8, text: "let moon = true"), .init(old: nil, new: 9, text: "\tprint(moon)"), .init(old: 9, new: 10, text: "}"),
    ]

    @Test func whichLinesItIsAbout() throws {
        let one = try #require(ReviewComment(path: "a.ts", lines: Array(diff[3...3]), text: " why? \n"))
        #expect(one.first == 8 && one.last == 8 && !one.isAboutRemoved && one.text == "why?" && one.quote == ["let moon = true"])
        // Of lines that went and lines that came, those that are there now: only these can be changed.
        let both = try #require(ReviewComment(path: "a.ts", lines: Array(diff[2...4]), text: "x"))
        #expect(both.first == 8 && both.last == 9 && !both.isAboutRemoved)
        let gone = try #require(ReviewComment(path: "a.ts", lines: Array(diff[2...2]), text: "x"))
        #expect(gone.first == 8 && gone.isAboutRemoved)
        #expect(ReviewComment(path: "a.ts", lines: Array(diff[0...0]), text: "x") == nil && ReviewComment(path: "a.ts", lines: diff, text: " \n") == nil)
    }

    @Test func itFindsItsPlaceAgain() throws {
        let gone = try #require(ReviewComment(path: "a", lines: [diff[2]], text: "x")), new = try #require(ReviewComment(path: "a", lines: [diff[3]], text: "x"))
        #expect(gone.place(in: diff) == 2 && new.place(in: diff) == 3)
        // The agent went on: two lines above are new, and the same words are also far away.
        let later = ReviewComment.Line.all(in: "let moon = true\n1\n2\n3\n4\n5\n6\n7\n8\nlet moon = true\r\nend")
        #expect(new.place(in: later) == 9 && later[9].text == "let moon = true" && later.count == 11)
        #expect(gone.place(in: later) == nil && new.place(in: []) == nil)
    }

    @Test func oneMessageForAll() throws {
        var comments = ReviewComments()
        let nothing = comments.handOver()
        #expect(nothing == nil)
        // In the order of the files, whichever was written first.
        for (path, lines, text) in [("src/b.ts", 2...2, "Keep this."), ("src/a.ts", 3...4, "Don’t print.\n\nUse the log.")] {
            comments.add(try #require(ReviewComment(path: path, lines: Array(diff[lines]), text: text)))
        }
        let first = comments.handOver(), again = comments.handOver()
        let given = try #require(first).comments
        #expect(first?.isNew == true && again?.isNew == false && again?.comments.map(\.id) == given.map(\.id))
        #expect(comments.open.isEmpty && comments.asked.count == 2)
        #expect(ReviewComment.prompt(given, in: "/work/harbor") == """
            I reviewed the files in /work/harbor. Please address these 2 comments:

            1. src/a.ts, lines 8–9
               > let moon = true
               >     print(moon)

               Don’t print.

               Use the log.

            2. src/b.ts, removed line 8, numbered as before the change
               > let moon = false

               Keep this.

            When you are done, answer each comment in a line of its own that begins with its number, its place and a few words of mine, such as:
            1. src/a.ts, lines 8–9 (“…”): what you did.

            """)
    }

    /// An agent on another branch of the same folder can tell that it is about other work.
    @Test func whichBranchItWasWrittenOn() throws {
        var comments = ReviewComments()
        comments.add(try #require(ReviewComment(path: "a", text: "Before there was git.")))
        let old = Set(comments.all.map(\.id))
        comments.add(try #require(ReviewComment(path: "b", text: "x")))
        comments.note("fog-horn", forAllBut: old)
        // It stays what it was when another is checked out.
        comments.note("main", forAllBut: old)
        #expect(comments.all.map(\.branch) == [nil, "fog-horn"])
        let mixed = ReviewComment.prompt(comments.all, in: "/w")
        #expect(mixed.hasPrefix("I reviewed the files in /w. Please") && mixed.contains("2. b, whole file\n\n   x\n\n   (I wrote this on the branch fog-horn.)\n") && mixed.components(separatedBy: "I wrote this").count == 2)
        #expect(ReviewComment.prompt([comments.all[1]], in: "/w").hasPrefix("I reviewed the files in /w, on the branch fog-horn. Please address this comment:\n"))
        // Those that an earlier version kept have none.
        let kept = try JSONEncoder().encode(comments.all[0])
        #expect(!String(decoding: kept, as: UTF8.self).contains("branch"))
        #expect(try JSONDecoder().decode(ReviewComment.self, from: kept) == comments.all[0])
    }

    /// No two on the list have the same number, or "comment 1" would mean both.
    @Test func numbersGoOnWhileOthersWait() throws {
        var comments = ReviewComments()
        for path in ["a", "b"] { comments.add(try #require(ReviewComment(path: path, text: "x"))) }
        _ = comments.handOver()
        comments.add(try #require(ReviewComment(path: "Z", text: "x")))
        let second = comments.handOver()
        #expect(second?.comments.map { $0.given?.number } == [3])
        #expect(Answer.rows(comments.asked, nil, in: "/w").map(\.path) == ["a", "b", "Z"])
        comments.settle(Set(comments.all.map(\.id)))
        comments.add(try #require(ReviewComment(path: "c", text: "x")))
        let third = comments.handOver()
        #expect(third?.comments.map { $0.given?.number } == [1])
    }

    /// An agent may speak, and decides nothing.
    @Test func whatAnAgentSays() throws {
        var comments = ReviewComments()
        for path in ["a", "b"] { comments.add(try #require(ReviewComment(path: path, text: "x"))) }
        comments.say("Too early.", about: 1)
        #expect(comments.all.allSatisfy { $0.said == nil } && !comments.isAllSaid)
        _ = comments.handOver()
        comments.say("  Done.\u{1b}[201~\r\n\n\tAnd\u{202E} tried. \n", about: 2)
        comments.say("Nobody has this one.", about: 7)
        comments.say(" \n", about: 2)
        #expect(comments.all.map(\.said) == [nil, "Done.\u{FFFD}[201~\nAnd\u{FFFD} tried."] && comments.asked.count == 2 && !comments.isAllSaid)
        comments.say(String(repeating: "y", count: 5_000), about: 1)
        #expect(comments.all[0].said?.count == ReviewComment.answerLimit && comments.isAllSaid)
        #expect(Answer.rows(comments.asked, nil, in: "/w").map { $0.answer?.state } == [.unknown, .unknown])
        #expect(comments.message(in: "/w")?.text.contains("tried") == false)
        #expect(try JSONDecoder().decode(ReviewComments.self, from: JSONEncoder().encode(comments)) == comments)
        // Asked once more, the old words say nothing about it.
        comments.askAgain(comments.all[1].id)
        comments.change(comments.all[0].id, to: "y")
        #expect(comments.all.allSatisfy { $0.said == nil && $0.given == nil })
    }

    /// It is pasted into a terminal.
    @Test func nothingInItActsAsAKey() throws {
        let hostile = try #require(ReviewComment(path: "a\u{1b}[201~\nrm.ts", lines: [.init(old: nil, new: 1, text: "x\u{1b}[201~\r\u{3}y\u{202E}")], text: "ok\u{7}"))
        let prompt = ReviewComment.prompt([hostile], in: "/work")
        #expect(!prompt.unicodeScalars.contains { $0 != "\n" && SmallFile.isTricky($0) })
        #expect(prompt.split(separator: "\n", omittingEmptySubsequences: false).count == 7)
    }

    @Test func longOnesAreCut() throws {
        let lines = (1...40).map { (number: Int) in ReviewComment.Line(old: nil, new: number, text: "line \(number)") }
        let prompt = ReviewComment.prompt([try #require(ReviewComment(path: "a", lines: lines, text: "All of it."))], in: "/")
        #expect(prompt.contains("a, lines 1–40\n") && prompt.contains("   > line 12\n   > …\n\n   All of it.\n") && !prompt.contains("line 13"))
    }

    @Test func changingAndKeeping() throws {
        var comments = ReviewComments()
        let one = try #require(ReviewComment(path: "a", lines: [diff[3]], text: "x"))
        comments.add(one)
        comments.change(one.id, to: " y ")
        #expect(comments.open.map(\.text) == ["y"])
        #expect(try JSONDecoder().decode(ReviewComments.self, from: JSONEncoder().encode(comments)) == comments)
        comments.change(one.id, to: " ")
        #expect(comments.isEmpty)
    }

    /// Numbers stay while others are settled, so that "comment 2" means the same one until the end of the round.
    @Test func rounds() throws {
        var comments = ReviewComments()
        let one = try #require(ReviewComment(path: "a", lines: [diff[3]], text: "One")), two = try #require(ReviewComment(path: "b", text: "Two?", isQuestion: true))
        comments.add(two)
        comments.add(one)
        _ = comments.handOver()
        #expect(comments.asked.map { $0.given?.number } == [2, 1] && Set(comments.asked.map { $0.given?.round }).count == 1)
        comments.settle([one.id])
        let second = comments.handOver(), again = try #require(second)
        #expect(!again.isNew && ReviewComment.prompt(again.comments, in: "/w").hasSuffix("""
            2. b, whole file

               Two?

               (This is only a question. Please answer it, and change nothing for it.)

            """))
        // Looked at and left as it was, it is not asked again.
        comments.change(two.id, to: "Two?", isQuestion: true)
        #expect(comments.open.isEmpty)
        comments.change(two.id, to: "Remove it.")
        let last = comments.handOver(), third = try #require(last)
        #expect(third.isNew && third.comments.map(\.isRepeated) == [true] && third.comments[0].given?.round != again.comments[0].given?.round)
        #expect(ReviewComment.prompt(third.comments, in: "/w").contains("(I asked about this before, and it isn’t right yet.)"))
        // What nobody copied yet can't be settled.
        comments.askAgain(two.id)
        comments.settle([two.id])
        #expect(comments.open.count == 1)
    }

    // MARK: Answers

    private func answer(_ before: String, _ diff: String, _ lines: ClosedRange<Int>, removed: Bool = false) throws -> Answer.Place {
        let all = ReviewComment.Line.all(in: before)
        let about = removed ? lines.map { ReviewComment.Line(old: $0, new: nil, text: "let gone = \($0)") } : Array(all[(lines.lowerBound - 1)...(lines.upperBound - 1)])
        return Answer.place(of: try #require(ReviewComment(path: "a", lines: about, text: "x")), in: Diff.parse(diff), before: all)
    }

    private let ten = (1...10).map { "line \($0)" }.joined(separator: "\n")

    @Test func whatBecameOfALine() throws {
        // Line 5 says something else, and there is a new line above it all.
        let diff = "@@ -0,0 +1 @@\n+new\n@@ -4,3 +5,4 @@\n line 4\n-line 5\n+LINE 5\n+more\n line 6\n"
        #expect(try answer(ten, diff, 5...5) == .init(state: .changed, rows: 4...6))
        #expect(try answer(ten, diff, 3...6) == .init(state: .changed, rows: 4...6))
        #expect(try answer(ten, diff, 7...7) == .init(state: .nearby, rows: 4...6, line: 9))
        #expect(try answer(ten, diff, 8...8) == .init(state: .same, line: 10))
        #expect(try answer(ten, diff, 10...10) == .init(state: .same, line: 12))
    }

    @Test func aLineBetweenTwoOfThem() throws {
        let diff = "@@ -5,2 +5,3 @@\n line 5\n+new\n line 6\n"
        #expect(try answer(ten, diff, 5...6).state == .changed)
        let above = try answer(ten, diff, 5...5), below = try answer(ten, diff, 6...6)
        #expect(above.state == .nearby && above.line == 5)
        #expect(below.state == .nearby && below.line == 7)
    }

    /// Word for word elsewhere is not an answer.
    @Test func whatOnlyMoved() throws {
        let diff = "@@ -1,3 +1,2 @@\n line 1\n-line 2\n line 3\n@@ -9,2 +8,3 @@\n line 9\n+line 2\n line 10\n"
        #expect(try answer(ten, diff, 2...2) == .init(state: .same, line: 9))
        // A bracket is no sign of anything.
        #expect(try answer("a {\n}\nb", "@@ -1,3 +1,3 @@\n+}\n a {\n-}\n b\n", 2...2).state == .changed)
    }

    /// The preview cuts such a line, so a comment knows only its beginning.
    @Test func aLineThatWasCut() throws {
        let long = String(repeating: "x", count: 3000), before = "\(long)\nb\nc\nd"
        let cut = ReviewComment.Line.all(in: PreviewText(before, language: .plain).text)[0]
        let comment = try #require(ReviewComment(path: "a", lines: [cut], text: "x"))
        #expect(comment.quote[0].count == 2001)
        let all = ReviewComment.Line.all(in: before)
        #expect(Answer.place(of: comment, in: Diff.parse("@@ -4 +4 @@\n-d\n+D\n"), before: all) == .init(state: .same, line: 1))
        #expect(Answer.place(of: comment, in: Diff.parse("@@ -1 +1 @@\n-\(long)\n+\(long)y\n"), before: all).state == .changed)
    }

    /// Asked again, a comment names its own lines as they are now, and never those that changed beside them.
    @Test func whatAskingAgainNames() throws {
        let temp = try TempFolder(), before = (1...9).map { "line \($0)" }
        func now(_ after: [String], about range: ClosedRange<Int>) throws -> [ReviewComment.Line] {
            for (name, lines) in [("copy", before), ("a", after)] { try Data((lines.joined(separator: "\n") + "\n").utf8).write(to: URL(filePath: temp.path + "/" + name)) }
            let about = Array(ReviewComment.Line.all(in: before.joined(separator: "\n"))[(range.lowerBound - 1)..<range.upperBound])
            let change = ChangedFile(path: "a", original: nil, kind: .modified, section: .changedSince, kept: KeptState(copy: temp.path + "/copy", now: nil))
            return Answer.linesNow(try #require(ReviewComment(path: "a", lines: about, text: "x")), .changed(change), in: temp.path)
        }
        func numbers(_ lines: [ReviewComment.Line]) -> [String] { lines.compactMap { line in line.new.map { "\($0) \(line.text)" } } }
        // Changed: what stands there instead.
        var after = before
        after[6] = "LINE 7"
        #expect(numbers(try now(after, about: 7...7)) == ["7 LINE 7"])
        // Changed nearby, one line in between.
        after = before
        after[4] = "LINE 5"
        #expect(numbers(try now(after, about: 7...7)) == ["7 line 7"])
        #expect(numbers(try now(after, about: 7...8)) == ["7 line 7", "8 line 8"])
        // The same, but lower than it was.
        #expect(numbers(try now(["new", "newer"] + before, about: 7...7)) == ["9 line 7"])
        // Moved elsewhere.
        #expect(numbers(try now(["line 7"] + before.filter { $0 != "line 7" }, about: 7...7)) == ["1 line 7"])
        // Nothing to compare with: the comment keeps the lines it has.
        let comment = try #require(ReviewComment(path: "a", lines: [.init(old: nil, new: 7, text: "line 7")], text: "x"))
        #expect(Answer.linesNow(comment, nil, in: temp.path).isEmpty && Answer.linesNow(comment, .same, in: temp.path).isEmpty)
        for kind in [ChangeKind.deleted, .added] {
            #expect(Answer.linesNow(comment, .changed(.init(path: "a", original: nil, kind: kind, section: .changedSince)), in: temp.path).isEmpty)
        }
    }

    /// "Changed" is only said of lines that were compared.
    @Test func whatCannotBeCompared() throws {
        let lost = try #require(ReviewComment(path: "a", lines: [.init(old: nil, new: 5, text: "not in the copy")], text: "x"))
        #expect(Answer.place(of: lost, in: Diff.parse("@@ -5 +5 @@\n-line 5\n+LINE 5\n"), before: ReviewComment.Line.all(in: ten)) == .init(state: .unclear))
        #expect(try answer(ten, "Binary files a and b differ\n", 5...5) == .init(state: .unclear))
        #expect(!Answer.State.unclear.isChange)
    }

    @Test func removedLines() throws {
        #expect(try answer(ten, "@@ -3,1 +3,2 @@\n line 3\n+let gone = 4\n", 4...4, removed: true) == .init(state: .back, rows: 2...2, line: 4))
        #expect(try answer(ten, "@@ -3,1 +3,2 @@\n line 3\n+other\n", 4...4, removed: true) == .init(state: .same))
    }
}
