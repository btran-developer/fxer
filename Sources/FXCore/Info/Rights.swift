/// Changing permissions in words.
extension ItemInfo {
    /// What can be chosen: read and write, read, or nothing. For folders the same in their own words.
    public static func levels(isFolder: Bool) -> [UInt16] { isFolder ? [7, 5, 0] : [6, 4, 0] }

    private var actsAsFolder: Bool { item.isFolder || item.isPackage }

    /// What `who` has now: 0 for the owner, 1 for the group, 2 for everyone else.
    public func level(_ who: Int) -> UInt16 { mode >> (6 - 3 * UInt16(who)) & (actsAsFolder ? 7 : 6) }

    /// Those offered to `who`. An unusual one is among them while it is set, and nobody shuts themselves out by a slip of the hand.
    public func choices(_ who: Int) -> [(level: UInt16, words: String)] {
        let now = level(who)
        var all = Self.levels(isFolder: actsAsFolder)
        if who == 0 { all.removeLast() }
        if !all.contains(now) { all.append(now) }
        return all.map { ($0, Self.words($0, isFolder: actsAsFolder)) }
    }

    /// The nine bits once `who` has `level`. A program stays one for whoever can read it.
    public func mode(giving who: Int, _ level: UInt16) -> UInt16 {
        let shift = 6 - 3 * UInt16(who), run: UInt16 = !actsAsFolder && canRun && level & 4 != 0 ? 1 : 0
        return mode & 0o777 & ~(7 << shift) | (level | run) << shift
    }

    /// Whether it can be started as a program. For folders the bit means something else.
    public var canRun: Bool { !actsAsFolder && mode & 0o111 != 0 }

    /// Everybody who may read it may run it, or nobody.
    public func mode(running: Bool) -> UInt16 { running ? mode & 0o777 | (mode & 0o444) >> 2 : mode & 0o666 }
}
