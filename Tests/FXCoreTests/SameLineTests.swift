import Testing
@testable import FXCore

struct SameLineTests {
    private func text(_ lines: [String]) -> String { lines.joined(separator: "\n") }
    private let old = (0..<100).map { "line \($0)" }

    @Test func aLineIsFoundWhereItWent() {
        #expect(SameLine.find(50, of: text(old), in: text(old)) == 50)
        #expect(SameLine.find(50, of: text(old), in: text(["a", "b", "c"] + old)) == 53)
        #expect(SameLine.find(50, of: text(old), in: text(Array(old[10...]) + ["more"])) == 40)
        // Above and below at once.
        #expect(SameLine.find(50, of: text(old), in: text(["a"] + old[..<70] + ["b"] + old[80...])) == 51)
    }

    @Test func equalLinesAreToldApartByWhatIsAroundThem() {
        let blocks = (0..<30).flatMap { ["func f\($0)() {", "    go()", "}", ""] }
        // The brace that ends f10. With four more lines above, the one of f9 is at its place.
        #expect(SameLine.find(42, of: text(blocks), in: text(["func new() {", "    go()", "}", ""] + blocks)) == 46)
        // All the same: it stays.
        let same = Array(repeating: "x", count: 100)
        #expect(SameLine.find(42, of: text(same), in: text(same + same)) == 42)
    }

    @Test func aLineThatIsGoneIsFoundByTheNextOne() {
        var new = ["a", "b"] + old
        new[52] = "changed"
        #expect(SameLine.find(50, of: text(old), in: text(new)) == 52)
        #expect(SameLine.find(2, of: text(old), in: text(Array(old[4...]))) == 0)
    }

    @Test func whenNothingIsLeftTheNumberStays() {
        #expect(SameLine.find(50, of: text(old), in: text(["a", "b"])) == 50)
        #expect(SameLine.find(500, of: text(old), in: text(old)) == 500)
        #expect(SameLine.find(0, of: "", in: "") == 0)
    }
}
