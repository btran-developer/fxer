import Foundation

/// Which worktrees a menu has room for, and what each is called there. Agents make many, often named alike.
public enum WorktreeChoice {
    /// As many as a menu shows.
    public static let few = 5

    /// The ones used last, the latest first. A menu with all of them keeps them where they are instead: the main one first, then by name.
    ///
    /// The one somebody is in is always there, even when it was used longer ago than the others.
    public static func forMenu(_ all: [Worktree], used: [String: Date]) -> [Worktree] {
        guard all.count > few else { return all }
        let recent = byUse(all, used: used)
        var shown = Array(recent.prefix(few))
        if let current = all.first(where: \.isCurrent), !shown.contains(current) { shown[few - 1] = current }
        return shown
    }

    public static func byUse(_ all: [Worktree], used: [String: Date]) -> [Worktree] {
        all.enumerated().sorted {
            let one = used[$0.element.path] ?? .distantPast, other = used[$1.element.path] ?? .distantPast
            return one == other ? $0.offset < $1.offset : one > other
        }.map(\.element)
    }

    /// The branch, or the folder's name when there is none. Whatever would be there twice also says where it is, as far as it takes to tell them apart.
    /// - Parameter most: the letters there is room for.
    public static func labels(_ all: [Worktree], most: Int = 44) -> [String: String] {
        let short = all.map { PathFormats.shortened(SmallFile.displayable($0.branch ?? $0.name), to: most) }
        var labels: [String: String] = [:]
        for (_, numbers) in Dictionary(grouping: all.indices, by: { short[$0].lowercased() }) {
            let ways = numbers.count == 1 ? [""] : apart(numbers.map { all[$0].path })
            for (number, way) in zip(numbers, ways) {
                let tree = all[number], more = PathFormats.shortened(SmallFile.displayable(way), to: most)
                // Without a branch the name is the end of the way there already.
                labels[tree.path] = way.isEmpty ? short[number] : tree.branch == nil && way.contains("/") ? more : short[number] + "  ·  " + more
            }
        }
        return labels
    }

    /// The end of each path, as short as it can be without two that are the same.
    static func apart(_ paths: [String]) -> [String] {
        let parts = paths.map { $0.split(separator: "/") }
        for count in 1...max(1, parts.map(\.count).max() ?? 1) {
            let ends = parts.map { $0.suffix(count).joined(separator: "/") }
            if Set(ends).count == ends.count { return ends }
        }
        return paths
    }

    /// When somebody last opened each in FXer, or git last noted something in it, whichever is later.
    /// - Parameter noted: from `noted(_:)`.
    public static func used(_ all: [Worktree], noted: [String: Date], habits: FolderHabits) -> [String: Date] {
        noted.merging(habits.lastVisits(in: all.map(\.path))) { max($0, $1) }
    }

    /// When git last wrote something down about each: a commit, a checkout, a file made ready for one.
    ///
    /// Blocking. All of it is in the folder that the worktrees share, so one on a slow disk doesn't hold this up.
    public static func noted(_ all: [Worktree]) -> [String: Date] {
        all.reduce(into: [:]) { found, tree in
            guard let note = tree.note else { return }
            found[tree.path] = ["/index", "/HEAD", "/logs/HEAD"].compactMap { Stamp(note + $0)?.modified }.max().map { Date(timeIntervalSince1970: Double($0) / 1e9) }
        }
    }
}
