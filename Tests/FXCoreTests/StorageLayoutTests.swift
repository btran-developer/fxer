import Foundation
import Testing
@testable import FXCore

@Suite struct StorageLayoutTests {
    private func layout(_ width: CGFloat, _ height: CGFloat = 520, kinds: Int = 9) -> StorageLayout {
        StorageLayout(width: width, height: height, kinds: kinds, row: 29, kindName: 133, size: 56)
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
        #expect(layout(380, 230).showsKindSizes == false)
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
                    let taken = 2 * StorageLayout.margin + 25 + 14 + 56 + (now.rowBar > 0 ? now.rowBar + 14 : 0)
                    #expect(now.places.width - taken >= 60, "\(width) x \(height)")
                    if now.isStacked { #expect(now.places.height > now.kindsHeight) }
                }
            }
        }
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
