import Foundation

/// How the bar above the list shares its width. Nothing in it holds the window wide: the branch gets shorter, and buttons keep all their words.
public struct ProjectBarLayout: Equatable, Sendable {
    /// What each part takes when there is room. Zero for what isn't there.
    public struct Wishes: Sendable {
        public var branch: CGFloat, sync: CGFloat, changes: CGFloat, run: CGFloat
        /// The changes in fewer words.
        public var shortChanges: CGFloat
        public var isEmpty: Bool { branch + sync + changes + run == 0 }

        public init(branch: CGFloat, sync: CGFloat, changes: CGFloat, shortChanges: CGFloat, run: CGFloat) {
            (self.branch, self.sync, self.changes, self.shortChanges, self.run) = (branch, sync, changes, shortChanges, run)
        }
    }

    public private(set) var branch: CGFloat = 0, sync: CGFloat = 0, changes: CGFloat = 0, run: CGFloat = 0
    public private(set) var isShort = false

    /// Between any two parts.
    public static let gap: CGFloat = 8
    /// Below this a branch doesn't say much, and then the changes use fewer words.
    static let readable: CGFloat = 120

    public init(_ wishes: Wishes, in total: CGFloat) {
        func room(_ changes: CGFloat, _ sync: CGFloat) -> CGFloat { total - [sync, changes, wishes.run].filter { $0 > 0 }.reduce(0) { $0 + $1 + Self.gap } }
        let least = min(wishes.branch, Self.readable)
        (changes, run, sync) = (wishes.changes, wishes.run, wishes.sync)
        if room(changes, sync) < least, wishes.shortChanges < wishes.changes { (changes, isShort) = (wishes.shortChanges, true) }
        if room(changes, sync) < least { sync = 0 }
        branch = min(wishes.branch, max(0, room(changes, sync)))
    }
}
