import Foundation

/// Which names have room beside each other, when all of them are words. The rest is in a menu at the end.
public struct TabFit: Equatable, Sendable {
    public enum Menu: Equatable, Sendable {
        /// All names are on show.
        case none
        /// “More”, after the names.
        case more
        /// There is room for one name only, so that one opens the menu, with all names in it.
        case name
    }
    /// In their usual order.
    public var shown: [Int], menu: Menu

    public init(shown: [Int], menu: Menu) { (self.shown, self.menu) = (shown, menu) }

    /// The chosen one always stays. Of the others the first ones do, as many as there is room for.
    /// - Parameters:
    ///   - widths: of each name.
    ///   - more: how wide “More” is.
    public init(_ widths: [CGFloat], chosen: Int, more: CGFloat, gap: CGFloat, in room: CGFloat) {
        // A hundredth to spare: sums that fit exactly can miss by the last digit.
        func fits(_ shown: [CGFloat]) -> Bool { shown.reduce(0, +) + gap * CGFloat(max(shown.count - 1, 0)) <= room + 0.01 }
        let all = Array(widths.indices)
        if fits(widths) { self.init(shown: all, menu: .none); return }
        var shown = all.filter { $0 == chosen }
        guard fits(shown.map { widths[$0] } + [more]) else { self.init(shown: shown, menu: .name); return }
        for index in all where index != chosen && fits((shown + [index]).map { widths[$0] } + [more]) { shown.append(index) }
        self.init(shown: shown.sorted(), menu: .more)
    }
}
