import Foundation
import Testing
@testable import FXCore

@Suite struct ProjectBarLayoutTests {
    private func wishes(name: CGFloat = 90, branch: CGFloat = 60, sync: CGFloat = 40, changes: CGFloat = 180, short: CGFloat = 100) -> ProjectBarLayout.Wishes {
        .init(name: name, branch: branch, sync: sync, changes: changes, shortChanges: short, run: 60)
    }

    private func used(_ made: ProjectBarLayout) -> CGFloat {
        let all = [made.name, made.branch, made.sync, made.changes, made.run].filter { $0 > 0 }
        return all.reduce(0, +) + ProjectBarLayout.gap * CGFloat(all.count - 1)
    }

    @Test func everythingHasItsWishWhereThereIsRoom() {
        let made = ProjectBarLayout(wishes(), in: 700)
        #expect(made.name == 90 && made.branch == 60 && made.sync == 40 && made.changes == 180 && made.run == 60 && !made.isShort)
    }

    /// 360 is what the bar has in the narrowest window with the sidebar.
    @Test func buttonsKeepTheirWordsAndNamesGiveWay() {
        for (name, branch) in [(900, 60), (90, 900), (900, 900), (30, 900), (900, 30), (90, 0), (900, 0)] as [(CGFloat, CGFloat)] {
            for total in stride(from: CGFloat(360), through: 2000, by: 20) {
                let made = ProjectBarLayout(wishes(name: name, branch: branch), in: total)
                #expect(used(made) <= total && made.run == 60 && made.changes >= 100)
                #expect(made.name >= min(name, 80) && made.branch >= min(branch, 80))
            }
        }
    }

    @Test func theLongerNameGivesWayFirst() {
        let made = ProjectBarLayout(wishes(name: 900, branch: 70), in: 700)
        #expect(made.branch == 70 && made.name > 200)
        let other = ProjectBarLayout(wishes(name: 900, branch: 800), in: 700)
        #expect(other.branch == other.name)
    }

    @Test func fewerWordsOnlyWhenItIsTight() {
        #expect(!ProjectBarLayout(wishes(), in: 480).isShort && ProjectBarLayout(wishes(), in: 400).isShort)
        #expect(!ProjectBarLayout(wishes(changes: 100, short: 100), in: 360).isShort)
    }
}
