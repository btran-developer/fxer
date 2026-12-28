import Foundation

/// Where the parts of the storage view are, for every size of the window.
///
/// When it gets narrow, the bars in the rows go first, before what tells two rows of the same name apart. Then the kinds move above
/// the places, or where it is also low, stay beside them, closer together. Sizes never go. Nothing in it can hold the window wide.
public struct StorageLayout: Equatable, Sendable {
    static let widestMargin: CGFloat = 20, narrowestMargin: CGFloat = 12
    /// Icon and name, name and bar, bar and number.
    static let iconRoom: CGFloat = 25, widestGap: CGFloat = 14, narrowestGap: CGFloat = 10
    static let widestBar: CGFloat = 150, narrowestBar: CGFloat = 60
    static let widestKinds: CGFloat = 252
    /// What the longest name in a row counts for, with the folder it is in: a name can have 200 letters. And what names keep at least.
    static let widestName: CGFloat = 260, leastName: CGFloat = 120
    /// The first row begins this far below the top of its list, with one line of heading.
    public static let headingHeight: CGFloat = 37

    /// The number and the large bar take less in a low window.
    public private(set) var isLow = false
    public var headerHeight: CGFloat { Self.header(isLow, notice) }
    /// The row about what macOS asks about first, with the space below it. 0 is none.
    public let notice: CGFloat
    private static func header(_ isLow: Bool, _ notice: CGFloat) -> CGFloat { (isLow ? 70 : 96) + notice }
    public static func isLow(_ height: CGFloat) -> Bool { height < 300 }
    /// The kinds are above the places.
    public private(set) var isStacked = false
    public private(set) var kindsWidth: CGFloat
    public private(set) var kindsHeight: CGFloat
    /// From the edges and the line between the lists to what is in them, and from a name to its number.
    public let margin: CGFloat, gap: CGFloat
    /// How long the longest bar in a row is. 0 is none.
    public private(set) var rowBar: CGFloat = 0
    public private(set) var places: CGRect

    /// - Parameters:
    ///   - kinds: how many rows there are.
    ///   - kindName: how wide the longest name of a kind is, with its colour before it.
    ///   - rowName: how wide the longest name in a row is, with the folder it is in.
    ///   - size: how wide the longest number is.
    ///   - notice: how high the row about left out folders is, with the space below it.
    public init(width: CGFloat, height: CGFloat, kinds: Int, row: CGFloat, kindName: CGFloat, rowName: CGFloat, size: CGFloat, notice: CGFloat = 0) {
        isLow = Self.isLow(height)
        self.notice = notice
        let top = Self.header(Self.isLow(height), notice), lists = max(0, height - top)
        let name = min(Self.widestName, max(Self.leastName, rowName))
        // Above each other there is more room for the names, if it is high enough for that. If not, everything gets closer together.
        let canStack = lists >= 300, leastName = canStack ? min(name, 190) : Self.leastName
        func room(_ margin: CGFloat, _ gap: CGFloat) -> (kinds: CGFloat, row: CGFloat) {
            (min(Self.widestKinds, 2 * margin + kindName + gap + size), 2 * margin + Self.iconRoom + gap + size)
        }
        var least = room(Self.widestMargin, Self.widestGap), margin = Self.widestMargin, gap = Self.widestGap
        if !canStack, width < least.kinds + least.row + min(name, 190) {
            (margin, gap) = (Self.narrowestMargin, Self.narrowestGap)
            least = room(margin, gap)
        }
        (self.margin, self.gap) = (margin, gap)
        kindsHeight = lists
        if width >= least.kinds + least.row + leastName {
            kindsWidth = min(Self.widestKinds, width - least.row - leastName)
            // Closer together the names need all there is.
            if margin < Self.widestMargin { kindsWidth = least.kinds }
            let spare = width - kindsWidth - least.row - gap - name
            if spare >= Self.narrowestBar { rowBar = min(Self.widestBar, spare) }
        } else if canStack {
            isStacked = true
            kindsWidth = width
            // The places are what can be acted on, so they keep more than half.
            kindsHeight = min(Self.headingHeight + CGFloat(kinds) * row + 6, (lists * 0.45).rounded())
            let spare = width - least.row - gap - name
            if spare >= Self.narrowestBar { rowBar = min(Self.widestBar, spare) }
        } else {
            kindsWidth = min(least.kinds, (width * 0.53).rounded())
        }
        kindsWidth = max(0, kindsWidth)
        // One point is the line between them.
        places = isStacked ? CGRect(x: 0, y: top + kindsHeight + 1, width: width, height: max(0, lists - kindsHeight - 1))
            : CGRect(x: kindsWidth + 1, y: top, width: max(0, width - kindsWidth - 1), height: lists)
    }

    // MARK: Bars

    public struct Part: Equatable, Sendable {
        public let kind: StorageKind
        public let x: CGFloat, width: CGFloat
    }

    /// The large bar. Every kind can be seen and clicked, however small it is; the larger ones give up a little for that.
    /// - Parameter shares: of the whole width. Together at most 1; the rest stays empty.
    public static func bar(_ shares: [(kind: StorageKind, share: Double)], width: CGFloat, gap: CGFloat = 2, least: CGFloat = 4) -> [Part] {
        let shares = shares.filter { $0.share > 0 }, sum = min(1, shares.reduce(0) { $0 + $1.share })
        guard width > 0, sum > 0 else { return [] }
        // Each has its gap behind it, the last one's outside.
        let whole = width + gap, slot = min(least + gap, whole / CGFloat(shares.count))
        var slots = shares.map { CGFloat($0.share) * whole }, small = Set<Int>()
        let used = min(whole, max(CGFloat(sum) * whole, slot * CGFloat(shares.count)))
        while true {
            let left = used - slot * CGFloat(small.count)
            let large = shares.indices.filter { !small.contains($0) }, share = large.reduce(0) { $0 + shares[$1].share }
            for index in shares.indices { slots[index] = small.contains(index) ? slot : left * CGFloat(shares[index].share / share) }
            let more = large.filter { slots[$0] < slot - 0.001 }
            if more.isEmpty { break }
            small.formUnion(more)
        }
        var x: CGFloat = 0
        return zip(shares, slots).map { share, slot in
            defer { x += slot }
            return Part(kind: share.kind, x: x, width: max(0.5, slot - gap))
        }
    }

    /// The bar in a row. What would be too thin to be seen has no part of its own there.
    public static func row(_ sizes: [(kind: StorageKind, size: Int64)], width: CGFloat) -> [Part] {
        let sum = sizes.reduce(0) { $0 + $1.size }
        guard sum > 0, let largest = sizes.max(by: { $0.size < $1.size }) else { return [] }
        let width = max(2, width)
        let seen = sizes.filter { width * CGFloat($0.size) / CGFloat(sum) >= 3 }
        guard seen.count > 1 else { return [Part(kind: largest.kind, x: 0, width: width)] }
        let rest = seen.reduce(0) { $0 + $1.size }
        return bar(seen.map { ($0.kind, Double($0.size) / Double(rest)) }, width: width, gap: 1.5, least: 1.5)
    }
}
