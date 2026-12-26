import Foundation
import Testing
@testable import FXCore

@Suite struct HeaderLayoutTests {
    private func steps(_ path: String, _ root: String?) -> HeaderSteps { .init(path, title: PathTools.name(of: path), root: root) }

    @Test func aProjectAndTheFolderOnShow() {
        let top = steps("/a/harbor", "/a/harbor")
        #expect(top.project == "harbor" && top.folder == nil && !top.isDeep)
        let inside = steps("/a/harbor/src", "/a/harbor")
        #expect(inside.project == "harbor" && inside.folder == "src" && !inside.isDeep)
        let deep = steps("/a/harbor/packages/web/src/components", "/a/harbor")
        #expect(deep.project == "harbor" && deep.folder == "components" && deep.isDeep)
    }

    @Test func outsideOfProjectsItIsTheFolder() {
        #expect(steps("/a/photos", nil).project == nil && steps("/a/photos", nil).folder == "photos")
        // The project of the folder that was there before.
        #expect(steps("/a/harbor-old", "/a/harbor").project == nil)
        #expect(HeaderSteps("/", title: "Top of the Disk", root: nil).folder == "Top of the Disk")
    }

    private func wishes(_ project: CGFloat, _ folder: CGFloat, between: CGFloat = 0) -> HeaderLayout.Wishes { .init(project: project, between: between, folder: folder, slash: 20) }

    @Test func everythingHasItsWishWhereThereIsRoom() {
        let made = HeaderLayout(wishes(80, 90, between: 14), in: 400)
        #expect(made.project == 80 && made.folder == 90 && made.between == 14 && made.width == 80 + 90 + 14 + 40)
        #expect(HeaderLayout(wishes(0, 90), in: 400).width == 90)
    }

    @Test func theFolderOnShowGivesWayLast() {
        #expect(HeaderLayout(wishes(80, 90, between: 14), in: 200).between == 0 && HeaderLayout(wishes(80, 90, between: 14), in: 200).project == 80)
        let long = HeaderLayout(wishes(300, 90, between: 14), in: 250)
        #expect(long.folder == 90 && long.project == 106 && long.between == 14)
        let both = HeaderLayout(wishes(900, 900), in: 300)
        #expect(both.project == HeaderLayout.projectAtLeast && both.folder == 300 - 20 - both.project)
        let narrow = HeaderLayout(wishes(900, 900), in: 100)
        #expect(narrow.project == 0 && narrow.folder == 100)
        // Widths as real letters have them.
        for room in stride(from: 201.37, through: 700.0, by: 0.7) { #expect(HeaderLayout(.init(project: 1013.283, between: 12.223, folder: 21.76, slash: 20), in: room).project >= 60) }
        // Two short names need no more than the narrowest window has.
        #expect(HeaderLayout(wishes(45, 30), in: 100).project == 45)
    }

    @Test func itNeverTakesMoreThanThereIs() {
        for project in [0, 30, 80, 900] as [CGFloat] {
            for folder in [20, 90, 900] as [CGFloat] {
                for room in stride(from: CGFloat(40), through: 700, by: 10) {
                    let made = HeaderLayout(wishes(project, folder, between: project > 0 ? 14 : 0), in: room)
                    #expect(made.width <= room + 0.01 && made.folder >= min(folder, 40) && (made.project == 0 || made.project >= min(project, 60)))
                }
            }
        }
    }
}

@Suite struct TabNamesTests {
    private func tab(_ path: String, _ repository: String? = nil, _ branch: String? = nil) -> TabNames.Tab { .init(title: PathTools.name(of: path), path: path, repository: repository, branch: branch) }

    @Test func aNameOfItsOwnIsEnough() {
        #expect(TabNames.names([tab("/a/harbor", "/a/harbor", "main"), tab("/a/notes")]) == ["harbor", "notes"])
        #expect(TabNames.names([]) == [])
    }

    @Test func worktreesSayTheirBranch() {
        #expect(TabNames.names([tab("/a/harbor", "/a/harbor", "main"), tab("/w/1/harbor", "/a/harbor", "fog-horn"), tab("/a")]) == ["harbor · main", "harbor · fog-horn", "a"])
        #expect(TabNames.names([tab("/a/harbor/src", "/a/harbor", "main"), tab("/w/1/harbor/src", "/a/harbor", "fog-horn")]) == ["src · main", "src · fog-horn"])
    }

    @Test func othersSayWhereTheyAre() {
        // Branches of two unrelated projects say nothing about which is which.
        #expect(TabNames.names([tab("/work/harbor", "/work/harbor", "main"), tab("/old/harbor", "/old/harbor", "dev")]) == ["harbor · work", "harbor · old"])
        #expect(TabNames.names([tab("/a/shop/web/src"), tab("/a/shop/api/src")]) == ["src · web", "src · api"])
        // The same branch, and one without any.
        #expect(TabNames.names([tab("/a/shop/web/src", "/a/shop", "main"), tab("/a/shop/api/src", "/a/shop", "main")]) == ["src · web", "src · api"])
        #expect(TabNames.names([tab("/a/harbor", "/a/harbor", "main"), tab("/w/1/harbor", "/a/harbor")]) == ["harbor · a", "harbor · 1"])
        #expect(TabNames.names([tab("/a/x/src"), tab("/b/x/src"), tab("/a/y/src")]) == ["src · a/x", "src · b/x", "src · a/y"])
        #expect(TabNames.names([tab("/src"), tab("/a/src")]) == ["src · /", "src · a"])
    }

    @Test func theSameFolderTwiceIsTheSame() {
        #expect(TabNames.names([tab("/a/harbor"), tab("/a/harbor")]) == ["harbor", "harbor"])
        #expect(TabNames.names([tab("/a/harbor"), tab("/a/harbor"), tab("/b/harbor")]) == ["harbor · a", "harbor · a", "harbor · b"])
    }

    @Test func longNamesLeaveRoomForWhatDiffers() {
        let long = String(repeating: "customer-portal-", count: 8)
        let names = TabNames.names([tab("/a/" + long, "/a", "feature/one"), tab("/b/" + long, "/a", "feature/two")])
        #expect(names.allSatisfy { $0.count <= 2 * TabNames.most + 3 } && names[0].hasSuffix("feature/one") && names[1].hasSuffix("feature/two"))
        // Shortened to the same, they are told whole.
        let one = "feature/" + String(repeating: "x", count: 30), alike = TabNames.names([tab("/a/h", "/a", one + "A" + one), tab("/b/h", "/a", one + "B" + one)])
        #expect(alike[0] != alike[1])
    }
}
