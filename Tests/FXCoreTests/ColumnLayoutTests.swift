import Foundation
import Testing
@testable import FXCore

@Suite struct ColumnLayoutTests {
    private let strip = ColumnLayout.strip

    @Test func plentyOfRoom() {
        let made = ColumnLayout([200, 180, 220], active: 2, preview: 500, total: 2000)
        #expect(made.columns == [200, 180, 220] && made.preview == 1400)
        #expect(ColumnLayout([200, 180], active: 0, preview: nil, total: 900) == ColumnLayout([200, 180], active: 1, preview: nil, total: 900))
    }

    @Test func theFarthestGiveWayFirst() {
        #expect(ColumnLayout([200, 200, 200], active: 2, preview: 400, total: 950).columns == [150, 200, 200])
        #expect(ColumnLayout([200, 200, 200], active: 2, preview: 400, total: 850).columns == [strip, 200, 200])
        #expect(ColumnLayout([200, 200, 200], active: 2, preview: 400, total: 700).columns == [strip, strip, 200])
    }

    @Test func whatIsInUseStays() {
        // Eight levels in a small window: one strip as the way back, and the preview still there.
        let small = ColumnLayout(Array(repeating: 200, count: 8), active: 7, preview: 300, total: 400)
        #expect(small.columns.prefix(6).allSatisfy { $0 == 0 } && small.columns[6] == strip && small.columns[7] >= ColumnLayout.narrowest && small.preview >= 200)
        let folder = ColumnLayout(Array(repeating: 250, count: 5), active: 3, preview: 330, total: 800)
        #expect(folder.columns[3] >= ColumnLayout.comfortable && folder.columns[4] >= ColumnLayout.comfortable && folder.columns[2] == strip)
    }

    /// Whatever the sizes, everything fits, and nothing scrolls sideways.
    @Test func alwaysFits() {
        var random = SortTests.SplitMix(state: 7)
        for _ in 0..<5_000 {
            let count = Int.random(in: 1...12, using: &random), widths = (0..<count).map { _ in CGFloat.random(in: 110...500, using: &random) }
            let active = Int.random(in: 0..<count, using: &random), total = CGFloat.random(in: 380...3000, using: &random)
            let preview = Bool.random(using: &random) ? CGFloat.random(in: 100...1500, using: &random) : nil
            let made = ColumnLayout(widths, active: active, preview: preview, total: total), sum = made.columns.reduce(0, +) + made.preview
            let after = Array(widths[min(count, active + 2)...]).reduce(0, +)
            #expect(sum <= total + after + 0.01, "\(widths) \(active) \(total) \(preview ?? -1): \(made)")
            #expect(made.columns[active] >= ColumnLayout.narrowest && made.columns.allSatisfy { $0 == 0 || $0 == strip || $0 >= ColumnLayout.narrowest })
        }
    }
}
