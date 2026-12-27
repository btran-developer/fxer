import Foundation

/// What the tabs of one window are called. The folder's name is enough, until two tabs have the same.
public enum TabNames {
    public struct Tab: Sendable {
        public var title: String, path: String
        /// Which repository it is in, the same for all of its worktrees. Nil without git.
        public var repository: String?
        public var branch: String?

        public init(title: String, path: String, repository: String? = nil, branch: String? = nil) {
            (self.title, self.path, self.repository, self.branch) = (title, path, repository, branch)
        }
    }

    /// Letters for each part where there are two: a tab cuts off the end, which is what tells them apart.
    static let most = 28

    public static func names(_ tabs: [Tab]) -> [String] {
        var names = tabs.map(\.title)
        for numbers in Dictionary(grouping: tabs.indices, by: { tabs[$0].title }).values {
            // Two of the same folder are the same.
            let paths = Array(Set(numbers.map { tabs[$0].path })).sorted()
            guard paths.count > 1 else { continue }
            let differences = differences(paths.map { path in tabs[numbers.first { tabs[$0].path == path }!] })
            for number in numbers { names[number] = PathFormats.shortened(tabs[number].title, to: most) + " · " + differences[paths.firstIndex(of: tabs[number].path)!] }
        }
        return names
    }

    /// The branches, for checkouts of one repository, or else where each folder is.
    private static func differences(_ tabs: [Tab]) -> [String] {
        let branches = tabs.compactMap(\.branch), repositories = Set(tabs.map(\.repository))
        let isOne = repositories.count == 1 && repositories.first! != nil
        let all = isOne && branches.count == tabs.count && Set(branches).count == tabs.count ? branches : apart(tabs.map(\.path))
        let short = all.map { PathFormats.shortened(SmallFile.displayable($0), to: most) }
        return Set(short).count == short.count ? short : all.map { SmallFile.displayable($0) }
    }

    /// The part of each path that differs, as short as it can be: `web` and `api` for `/shop/web/src` and `/shop/api/src`.
    static func apart(_ paths: [String]) -> [String] {
        var parts = paths.map { $0.split(separator: "/")[...] }
        while let end = parts.first?.last, parts.allSatisfy({ $0.last == end }) { parts = parts.map { $0.dropLast() } }
        for count in 1...max(1, parts.map(\.count).max() ?? 1) {
            let ends = parts.map { $0.isEmpty ? "/" : $0.suffix(count).joined(separator: "/") }
            if Set(ends).count == ends.count { return ends }
        }
        return paths
    }
}
