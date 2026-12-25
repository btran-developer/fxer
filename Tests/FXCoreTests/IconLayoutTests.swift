import CoreGraphics
import Testing
@testable import FXCore

struct IconLayoutTests {
    private func layout(_ count: Int, width: CGFloat = 640) -> IconLayout { IconLayout(count: count, tile: CGSize(width: 108, height: 130), width: width) }

    @Test func tilesNeverOverlapOrLeave() {
        for width in stride(from: 60, through: 2_000, by: 37) {
            let made = layout(57, width: CGFloat(width)), frames = (0..<57).map(made.frame)
            for (index, frame) in frames.enumerated() {
                #expect(frame.minX >= 0 && (frame.maxX <= CGFloat(width) || made.perRow == 1))
                #expect(frame.maxY <= made.height)
                if index > 0 { #expect(!frame.intersects(frames[index - 1])) }
                if index >= made.perRow { #expect(!frame.intersects(frames[index - made.perRow]) && frame.minX == frames[index - made.perRow].minX) }
            }
        }
    }

    @Test func whatIsInViewIsFound() {
        let made = layout(1_003)
        for top in stride(from: -50.0, to: made.height, by: 61) {
            let area = CGRect(x: 0, y: top, width: 640, height: 400), found = made.indexes(in: area)
            for index in 0..<1_003 where made.frame(index).intersects(area) { #expect(found.contains(index)) }
            #expect(found.count <= made.perRow * 6)
        }
        #expect(layout(0).indexes(in: CGRect(x: 0, y: 0, width: 100, height: 100)).isEmpty && layout(0).height == 0)
        #expect(made.indexes(in: CGRect(x: 0, y: -100, width: 640, height: 50)).isEmpty)
    }

    @Test func sizesStepUpAndDown() {
        var size = IconLayout.sizes.lowerBound, seen = [size]
        while let next = IconLayout.size(after: size, larger: true) { size = next; seen.append(size) }
        #expect(size == IconLayout.sizes.upperBound && seen.contains(IconLayout.usual))
        while let next = IconLayout.size(after: size, larger: false) { size = next }
        #expect(size == IconLayout.sizes.lowerBound && IconLayout.size(after: 100, larger: true) == 104 && IconLayout.size(after: 100, larger: false) == 80)
    }
}
