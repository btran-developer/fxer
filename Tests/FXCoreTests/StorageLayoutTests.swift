import Foundation
import Testing
@testable import FXCore

@Suite struct StorageLayoutTests {
    private func layout(_ width: CGFloat, _ height: CGFloat = 520, kinds: Int = 9, name: CGFloat = 180) -> StorageLayout {
        StorageLayout(width: width, height: height, kinds: kinds, row: 29, kindName: 133, rowName: name, size: 56)
    }

    /// The row about left out folders takes its height from the lists, and nothing else changes.
    @Test func theNoticeTakesItsRoomFromTheLists() {
        for (width, height) in [(900.0, 700.0), (780, 520), (380, 260)] {
            let without = layout(width, height), with = StorageLayout(width: width, height: height, kinds: 9, row: 29, kindName: 133, rowName: 180, size: 56, notice: 40)
            #expect(with.headerHeight == without.headerHeight + 40 && with.places.minY == without.places.minY + 40 && with.places.maxY == height)
            #expect(with.kindsHeight == without.kindsHeight - 40 && with.isLow == without.isLow)
        }
    }

    /// First the bars in the rows go, then the kinds get narrower, and only then they move above the places.
    @Test func whatGivesWayFirst() {
        #expect(layout(900).rowBar == 150)
        #expect(layout(900).kindsWidth == 252)
        var stage = 0
        for width in stride(from: 900.0, through: 380, by: -1) {
            let now = layout(width)
            let next = now.isStacked ? 3 : now.kindsWidth < 252 ? 2 : now.rowBar == 0 ? 1 : 0
            #expect(next >= stage, "at \(width)")
            if !now.isStacked, now.kindsWidth < 252 { #expect(now.rowBar == 0) }
            stage = next
        }
        #expect(stage == 3)
        #expect(layout(380, 230).isStacked == false)
        // Low and narrow: closer together, with room for every size and most of the names.
        #expect(layout(380, 230).margin == 12 && layout(380, 230).kindsWidth == 201)
        #expect(layout(500, 380).places.width - 24 - 25 - 10 - 56 > 155)
        #expect(layout(398, 230).kindsWidth - 24 - 10 - 56 > 115)
        #expect(layout(380, 230).isLow)
    }

    @Test func theTwoListsShareAllTheRoom() {
        for width in stride(from: 0.0, through: 1400, by: 7) {
            for height in [0.0, 90, 230, 299, 300, 395, 396, 520, 900] {
                let now = layout(width, height)
                #expect(now.kindsWidth >= 0 && now.kindsWidth <= max(width, 252))
                #expect(now.places.width >= 0 && now.places.height >= 0)
                if width >= 380, height >= 200 {
                    #expect(now.places.maxX == width && abs(now.places.maxY - height) < 0.01)
                    // Names keep some room, whatever else there is.
                    let taken = 2 * now.margin + 25 + now.gap + 56 + (now.rowBar > 0 ? now.rowBar + now.gap : 0)
                    #expect(now.places.width - taken >= 60, "\(width) x \(height)")
                    if now.isStacked { #expect(now.places.height > now.kindsHeight) }
                }
            }
        }
    }

    /// `node_modules` is in many projects: the bar goes before the words that say in which.
    @Test func aBarNeverTakesTheRoomOfANameAndItsFolder() {
        for width in stride(from: 380.0, through: 1000, by: 1) {
            for (name, kept) in [(80.0, 120.0), (180, 180), (900, 260)] {
                let now = layout(width, name: name)
                if now.rowBar > 0 { #expect(now.places.width - 2 * now.margin - 25 - 56 - 2 * now.gap - now.rowBar >= kept - 1, "\(name) at \(width)") }
                if name == 180 { #expect(now.places.width - 2 * now.margin - 25 - 56 - now.gap >= 179, "at \(width)") }
            }
        }
        #expect(layout(380, name: 80).rowBar > 0 && layout(380, name: 180).rowBar == 0)
    }

    private typealias Share = (kind: StorageKind, share: Double)

    @Test func everyKindCanBeSeenInTheBar() {
        let shares: [Share] = [(.photosAndVideos, 0.6), (.madeByTools, 0.3997), (.code, 0.0002), (.documents, 0.0001)]
        let parts = StorageLayout.bar(shares, width: 340)
        #expect(parts.map(\.kind) == shares.map(\.kind))
        #expect(parts.allSatisfy { $0.width >= 4 - 0.001 })
        #expect(zip(parts, parts.dropFirst()).allSatisfy { abs($1.x - $0.x - $0.width - 2) < 0.001 })
        // Up to the end, and not over it.
        #expect(abs(parts.last!.x + parts.last!.width - 340) < 0.001)
    }

    @Test func whatIsFreeStaysFree() {
        let parts = StorageLayout.bar([(.apps, 0.5), (.code, 0.25)], width: 400)
        #expect(abs(parts.last!.x + parts.last!.width - 300) < 2)
        #expect(StorageLayout.bar([], width: 400) == [])
        #expect(StorageLayout.bar([(.apps, 0)], width: 400) == [])
        #expect(StorageLayout.bar([(.apps, 0.5)], width: 0) == [])
        // More kinds than there is room for.
        let tight = StorageLayout.bar(StorageKind.allCases.map { ($0, 1.0 / 9) }, width: 20)
        #expect(tight.count == 9 && tight.last!.x + tight.last!.width <= 21)
    }

    @Test func aBarInARowLeavesOutWhatIsTooThin() {
        let whole = StorageLayout.row([(.madeByTools, 900), (.code, 99), (.apps, 1)], width: 100)
        #expect(whole.map(\.kind) == [.madeByTools, .code])
        #expect(abs(whole.last!.x + whole.last!.width - 100) < 0.001)
        #expect(StorageLayout.row([(.code, 10), (.apps, 30)], width: 4).map(\.kind) == [.apps])
        #expect(StorageLayout.row([(.code, 10)], width: 0.1).first?.width == 2)
        #expect(StorageLayout.row([], width: 100) == [])
    }
}
