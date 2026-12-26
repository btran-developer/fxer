import Foundation
import Testing
@testable import FXCore

@Suite struct ListFitTests {
    @Test func theLeastUsefulGoFirst() {
        let all: [(id: ItemOrder.Column, width: CGFloat)] = [(.modified, 180), (.size, 90), (.kind, 150)]
        #expect(ListFit.shown(all, in: 900) == [.modified, .size, .kind])
        #expect(ListFit.shown(all, in: 500) == [.modified, .size])
        #expect(ListFit.shown(all, in: 400) == [.modified])
        #expect(ListFit.shown(all, in: 300).isEmpty)
        // Wider never shows less.
        var before = 0
        for total in stride(from: CGFloat(100), to: 1000, by: 7) {
            let count = ListFit.shown(all, in: total).count
            #expect(count >= before)
            before = count
        }
    }
}
