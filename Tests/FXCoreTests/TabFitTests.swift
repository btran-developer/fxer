import Testing
import Foundation
@testable import FXCore

@Suite struct TabFitTests {
    /// Not Committed, To Review, Answers, Branch, as wide as they are about.
    private let four: [CGFloat] = [80, 60, 45, 40]
    private func fit(_ widths: [CGFloat], _ chosen: Int, _ room: CGFloat) -> TabFit { TabFit(widths, chosen: chosen, more: 40, gap: 10, in: room) }

    @Test func allThatFitAreThere() {
        #expect(fit(four, 0, 255) == TabFit(shown: [0, 1, 2, 3], menu: .none))
        #expect(fit([80], 0, 80) == TabFit(shown: [0], menu: .none))
    }

    @Test func theFirstOnesStayAndTheRestIsInTheMenu() {
        // Three names and “More” take 255, and all four without it 305.
        let wide: [CGFloat] = [80, 60, 45, 90]
        #expect(fit(wide, 0, 305) == TabFit(shown: [0, 1, 2, 3], menu: .none))
        #expect(fit(wide, 0, 304) == TabFit(shown: [0, 1, 2], menu: .more))
        #expect(fit(wide, 0, 255) == TabFit(shown: [0, 1, 2], menu: .more))
        #expect(fit(wide, 0, 254) == TabFit(shown: [0, 1], menu: .more))
        #expect(fit(four, 0, 200) == TabFit(shown: [0, 1], menu: .more))
    }

    @Test func theChosenOneAlwaysStaysInItsPlace() {
        #expect(fit(four, 3, 200) == TabFit(shown: [0, 3], menu: .more))
        #expect(fit(four, 3, 90) == TabFit(shown: [3], menu: .more))
        for chosen in four.indices { for room in stride(from: 0, through: 300, by: 1) {
            let found = fit(four, chosen, CGFloat(room))
            #expect(found.shown.contains(chosen) && found.shown == found.shown.sorted())
            let used = found.shown.map { four[$0] }.reduce(0, +) + 10 * CGFloat(found.shown.count - 1) + (found.menu == .more ? 50 : 0)
            #expect(found.menu == .name || used <= CGFloat(room))
            #expect((found.menu == .none) == (found.shown.count == 4))
        } }
    }

    @Test func aloneItIsTheMenuItself() {
        #expect(fit(four, 0, 129) == TabFit(shown: [0], menu: .name))
        #expect(fit(four, 0, 0) == TabFit(shown: [0], menu: .name))
    }
}
