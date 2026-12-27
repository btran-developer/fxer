import Foundation

/// Where the parts of the storage view are, for every size of the window.
///
/// When it gets narrow, the bars in the rows go first. Then the kinds move above the places, or where it is also low,
/// stay beside them with their names alone. Nothing in it can hold the window wide.
public struct StorageLayout: Equatable, Sendable {
    /// From the edges and the line between the lists to what is in them.
    public static let margin: CGFloat = 20
    /// Icon and name, name and bar, bar and number.
    static let iconRoom: CGFloat = 25, gap: CGFloat = 14
    static let widestBar: CGFloat = 150, narrowestBar: CGFloat = 60
    static let widestKinds: CGFloat = 252
    /// What names keep before a bar may have its room, and at least.
    static let comfortableName: CGFloat = 190, leastName: CGFloat = 120
    /// The first row begins this far below the top of its list, with one line of heading.
    public static let headingHeight: CGFloat = 37

    /// The number and the large bar take less in a low window.
    public private(set) var isLow = false
    public var headerHeight: CGFloat { isLow ? 70 : 96 }
    /// The kinds are above the places.
    public private(set) var isStacked = false
    public private(set) var kindsWidth: CGFloat
    public private(set) var kindsHeight: CGFloat
    public private(set) var showsKindSizes = true
    /// How long the longest bar in a row is. 0 is none.
    public private(set) var rowBar: CGFloat = 0
    public private(set) var places: CGRect

    /// - Parameters:
    ///   - kinds: how many rows there are.
    ///   - kindName: how wide the longest name of a kind is, with its colour before it.
    ///   - size: how wide the longest number is.
    public init(width: CGFloat, height: CGFloat, kinds: Int, row: CGFloat, kindName: CGFloat, size: CGFloat) {
        isLow = height < 300
        let lists = max(0, height - (height < 300 ? 70 : 96))
        let taken = 2 * Self.margin + Self.iconRoom + Self.gap + size
        let leastKinds = min(Self.widestKinds, 2 * Self.margin + kindName + Self.gap + size)
        kindsHeight = lists
        kindsWidth = Self.widestKinds
        if width >= leastKinds + taken + Self.leastName {
            kindsWidth = min(Self.widestKinds, width - taken - Self.leastName)
            let spare = width - kindsWidth - taken - Self.gap - Self.comfortableName
            if spare >= Self.narrowestBar { rowBar = min(Self.widestBar, spare) }
        } else if lists >= 300 {
            isStacked = true
            kindsWidth = width
            // The places are what can be acted on, so they keep more than half.
            kindsHeight = min(Self.headingHeight + CGFloat(kinds) * row + 6, (lists * 0.45).rounded())
            let spare = width - taken - Self.gap - Self.leastName
            if spare >= Self.narrowestBar { rowBar = min(Self.widestBar, spare) }
        } else {
            showsKindSizes = false
            kindsWidth = min(2 * Self.margin + kindName, (width * 0.47).rounded())
        }
        kindsWidth = max(0, kindsWidth)
        let top = height < 300 ? 70.0 : 96.0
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
