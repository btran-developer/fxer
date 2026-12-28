import Foundation

/// Which of the places at the left and the preview at the right shows in a window that is too narrow for both.
///
/// Whichever somebody opened last stays, and what gave way comes back with the room. How much room that takes is not known
/// beforehand: the window tells what it measured.
public struct RoomForSides: Equatable, Sendable {
    public enum Side: Sendable { case places, preview }
    public struct Gone: Equatable, Sendable {
        public let side: Side
        /// It comes back in a window as wide as this.
        public fileprivate(set) var need: CGFloat
    }

    /// What both take. A guess until it is measured.
    public private(set) var both: CGFloat = 892
    /// Those that gave way, the last one at the end.
    public private(set) var gone: [Gone] = []
    /// Opened last.
    public private(set) var stays = Side.preview

    public init() {}

    /// What is on show doesn't fit, and takes `need`.
    /// - Returns: what gives way, if there is anything.
    public mutating func tooNarrow(for shown: Set<Side>, need: CGFloat) -> Side? {
        if shown.count == 2 { both = need }
        guard let side = shown.count == 2 ? (stays == .preview ? .places : .preview) : shown.first else { return nil }
        gone.removeAll { $0.side == side }
        gone.append(Gone(side: side, need: need))
        return side
    }

    /// - Returns: what there is room for again. Ask once more after showing it.
    public mutating func comesBack(in width: CGFloat) -> Side? {
        guard let last = gone.last, width >= last.need else { return nil }
        return gone.removeLast().side
    }

    /// Somebody opens one. It stays from now on, and the other has to wait until there is room for both.
    public mutating func open(_ side: Side) {
        stays = side
        gone.removeAll { $0.side == side }
        for index in gone.indices { gone[index].need = max(gone[index].need, both) }
    }

    /// Somebody closed one, which may have been in the way of the other.
    /// - Returns: what gave way before.
    public mutating func close(_ side: Side) -> [Side] {
        defer { gone = [] }
        return gone.map(\.side).filter { $0 != side }
    }
}
