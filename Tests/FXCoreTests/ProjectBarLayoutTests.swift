import Foundation
import Testing
@testable import FXCore

@Suite struct ProjectBarLayoutTests {
    private func wishes(branch: CGFloat = 60, sync: CGFloat = 40, changes: CGFloat = 180, short: CGFloat = 100) -> ProjectBarLayout.Wishes {
        .init(branch: branch, sync: sync, changes: changes, shortChanges: short, run: 60)
    }

    private func used(_ made: ProjectBarLayout) -> CGFloat {
        let all = [made.branch, made.sync, made.changes, made.run].filter { $0 > 0 }
        return all.reduce(0, +) + ProjectBarLayout.gap * CGFloat(all.count - 1)
    }

    @Test func everythingHasItsWishWhereThereIsRoom() {
        let made = ProjectBarLayout(wishes(), in: 700)
        #expect(made.branch == 60 && made.sync == 40 && made.changes == 180 && made.run == 60 && !made.isShort)
    }

    /// 360 is what the bar has in the narrowest window with the sidebar.
    @Test func buttonsKeepTheirWordsAndTheBranchGivesWay() {
        for branch in [900, 60, 30, 0] as [CGFloat] {
            for total in stride(from: CGFloat(360), through: 2000, by: 20) {
                let made = ProjectBarLayout(wishes(branch: branch), in: total)
                #expect(used(made) <= total && made.run == 60 && made.changes >= 100 && made.branch >= min(branch, 120))
            }
        }
    }

    @Test func fewerWordsOnlyWhenItIsTight() {
        #expect(!ProjectBarLayout(wishes(branch: 100), in: 420).isShort && ProjectBarLayout(wishes(branch: 100), in: 360).isShort)
        #expect(!ProjectBarLayout(wishes(changes: 100, short: 100), in: 360).isShort)
    }

    @Test func withNothingToSayThereIsNoBar() {
        #expect(ProjectBarLayout.Wishes(branch: 0, sync: 0, changes: 0, shortChanges: 0, run: 0).isEmpty && !wishes().isEmpty)
    }
}
