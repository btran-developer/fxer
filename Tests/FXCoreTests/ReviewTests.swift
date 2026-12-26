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
        for (path, lines, text) in [("src/b.ts", 2...2, "Keep this."), ("src/a.ts", 3...4, "Don’t print.\n\nUse the log.")] {
            comments.add(try #require(ReviewComment(path: path, lines: Array(diff[lines]), text: text)))
        }
        let first = comments.handOver(), again = comments.handOver()
        let given = try #require(first)
        #expect(comments.open.isEmpty && again == given)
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

            """)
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
}
