import Foundation

/// How the bar above the list shares its width. Nothing in it holds the window wide: names get shorter, and buttons keep all their words.
public struct ProjectBarLayout: Equatable, Sendable {
    /// What each part takes when there is room. Zero for what isn't there.
    public struct Wishes: Sendable {
        public var name: CGFloat, branch: CGFloat, sync: CGFloat, changes: CGFloat, run: CGFloat
        /// The changes in fewer words.
        public var shortChanges: CGFloat

        public init(name: CGFloat, branch: CGFloat, sync: CGFloat, changes: CGFloat, shortChanges: CGFloat, run: CGFloat) {
            (self.name, self.branch, self.sync, self.changes, self.shortChanges, self.run) = (name, branch, sync, changes, shortChanges, run)
        }
    }

    public private(set) var name: CGFloat = 0, branch: CGFloat = 0, sync: CGFloat = 0, changes: CGFloat = 0, run: CGFloat = 0
    public private(set) var isShort = false

    /// Between any two parts.
    public static let gap: CGFloat = 8
    /// Below this, neither name nor branch says much, and then the changes use fewer words.
    static let readable: CGFloat = 84

    public init(_ wishes: Wishes, in total: CGFloat) {
        func parts(_ widths: [CGFloat]) -> CGFloat { let there = widths.filter { $0 > 0 }; return there.reduce(0, +) + Self.gap * CGFloat(max(0, there.count - 1)) }
        func room(_ changes: CGFloat, _ sync: CGFloat) -> CGFloat {
            // One gap for each of the two names as well.
            total - parts([sync, changes, wishes.run]) - Self.gap * (wishes.branch > 0 ? 2 : 1)
        }
        let least = min(wishes.name, Self.readable) + min(wishes.branch, Self.readable)
        (changes, run, sync) = (wishes.changes, wishes.run, wishes.sync)
        if room(changes, sync) < least, wishes.shortChanges < wishes.changes { (changes, isShort) = (wishes.shortChanges, true) }
        if room(changes, sync) < least { sync = 0 }
        let left = max(0, room(changes, sync))
        // The longer one gives way first, until both are the same.
        if wishes.name + wishes.branch <= left { (name, branch) = (wishes.name, wishes.branch) }
        else if wishes.name <= left / 2 { (name, branch) = (wishes.name, left - wishes.name) }
        else if wishes.branch <= left / 2 { (name, branch) = (left - wishes.branch, wishes.branch) }
        else { (name, branch) = (left / 2, left / 2) }
    }
}
