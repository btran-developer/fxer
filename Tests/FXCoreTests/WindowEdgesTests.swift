import CoreGraphics
import Testing
@testable import FXCore

@Suite struct WindowEdgesTests {
    private let size = CGSize(width: 1000, height: 600), start = CGRect(x: 100, y: 200, width: 1000, height: 600)
    private func at(_ x: CGFloat, _ y: CGFloat) -> WindowEdges { WindowEdges.at(CGPoint(x: x, y: y), in: size, side: 5, corner: 16) }
    private func resize(_ edges: WindowEdges, _ dx: CGFloat, _ dy: CGFloat, ceiling: CGFloat = 5000, fromCentre: Bool = false) -> CGRect {
        edges.resize(start, by: CGVector(dx: dx, dy: dy), min: CGSize(width: 580, height: 320), max: CGSize(width: 9000, height: 9000), ceiling: ceiling, fromCentre: fromCentre)
    }

    @Test func whereTheyAre() {
        #expect(at(0, 300) == .left && at(4.9, 300) == .left && at(5, 300) == [] && at(1000, 300) == .right && at(995.1, 300) == .right && at(995, 300) == [])
        #expect(at(500, 2) == .bottom && at(500, 598) == .top && at(500, 300) == [])
        // The lower corners are squares, the upper ones only follow the sides.
        #expect(at(15, 15) == [.left, .bottom] && at(985, 15) == [.right, .bottom] && at(2, 15) == [.left, .bottom] && at(16, 16) == [])
        #expect(at(15, 585) == [] && at(15, 598) == [.left, .top] && at(998, 585) == [.right, .top])
        #expect(at(-1, 300) == [] && at(500, 601) == [])
    }

    @Test func theOtherSideStays() {
        #expect(resize(.right, 50, 70) == CGRect(x: 100, y: 200, width: 1050, height: 600))
        #expect(resize(.left, 50, 70) == CGRect(x: 150, y: 200, width: 950, height: 600))
        #expect(resize([.right, .bottom], 50, -70) == CGRect(x: 100, y: 130, width: 1050, height: 670))
        #expect(resize([.left, .top], -50, 70) == CGRect(x: 50, y: 200, width: 1050, height: 670))
    }

    @Test func limits() {
        #expect(resize(.left, 3000, 0) == CGRect(x: 520, y: 200, width: 580, height: 600))
        #expect(resize([.right, .bottom], -3000, 3000) == CGRect(x: 100, y: 480, width: 580, height: 320))
        // Not into the menu bar. A window that is there already is left alone.
        #expect(resize(.top, 0, 900, ceiling: 1000).maxY == 1000 && resize(.top, 0, 30, ceiling: 700).maxY == 830)
        #expect(resize(.right, 50, 0, fromCentre: true) == CGRect(x: 50, y: 200, width: 1100, height: 600))
    }

    @Test func stretching() {
        let area = CGRect(x: 0, y: 50, width: 2000, height: 1000)
        #expect(WindowEdges.right.stretch(start, to: area) == CGRect(x: 100, y: 200, width: 1900, height: 600))
        #expect(WindowEdges([.left, .bottom]).stretch(start, to: area) == CGRect(x: 0, y: 50, width: 1100, height: 750))
    }

    @Test func signsInWords() {
        #expect(KeySigns.words("⌃⌘S") == "Control-Command-S" && KeySigns.words("⇧⌘F") == "Shift-Command-F" && KeySigns.words("⌥⇧⌘↑") == "Option-Shift-Command-Up Arrow")
        #expect(KeySigns.words("fn F") == "Fn-F" && KeySigns.words("F2") == "F2" && KeySigns.words("⌘/") == "Command-Slash" && KeySigns.words("↩") == "Return" && KeySigns.words("⌘-") == "Command-Minus")
        #expect(["⇧⌘.", "⌘Return", "⌃⇧⇥"].map(KeySigns.words) == ["Shift-Command-Period", "Command-Return", "Control-Shift-Tab"])
    }
}
