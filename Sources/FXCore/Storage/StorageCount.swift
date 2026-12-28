import Foundation

/// What was counted in one place, so far or at the end. A view only has to show it.
public struct StorageCount: Sendable, Equatable {
    /// A row: one of the largest places, or one of the largest things of a kind.
    public struct Row: Sendable, Equatable, Identifiable {
        public let path: String
        /// Also true for a package.
        public let isFolder: Bool
        /// Nil for a place, which has all kinds.
        public let kind: StorageKind?
        var tally: Tally

        public var id: String { path }
        public var name: String { String(decoding: Array(path.utf8.suffix(from: cut)), as: UTF8.self) }
        /// The folder it is in, for “in Home”.
        public var folder: String {
            let folder = String(decoding: Array(path.utf8.prefix(upTo: cut).dropLast()), as: UTF8.self)
            return folder.isEmpty ? "/" : folder
        }
        /// By bytes, because an accent at the start of a name would join the slash.
        private var cut: String.Index { path.utf8.lastIndex(of: UInt8(ascii: "/")).map { path.utf8.index(after: $0) } ?? path.startIndex }
        /// For a thing only what is of its kind. A folder of an app can also hold what tools made, which `sizes` has.
        public var size: Int64 { kind.map { tally.sizes[$0] } ?? tally.sizes.total }
        /// Everything in it: what goes with it into the Trash.
        public var sizes: KindSizes { tally.sizes }
        /// Folders in it that were not opened, so that it is larger than it says.
        public var notOpened: Int { Int(tally.notOpened) }

        static func isLarger(_ a: Row, _ b: Row) -> Bool { a.size != b.size ? a.size > b.size : a.path < b.path }
    }

    /// The last row: “14 smaller places”.
    public struct Smaller: Sendable, Equatable {
        public internal(set) var count = 0
        public internal(set) var sizes = KindSizes()
        public var size: Int64 { sizes.total }

        init(count: Int = 0, sizes: KindSizes = KindSizes()) { (self.count, self.sizes) = (count, sizes) }
        public static let none = Smaller()
    }

    public struct Listing: Sendable, Equatable {
        var kept: [Row] = []
        var rest = Smaller()

        /// Largest first.
        public var rows: [Row] { kept.filter { $0.size > 0 } }

        /// The largest and one row for the rest.
        /// - Parameter shown: what is on show already keeps its place, so that nothing jumps under the pointer while it counts.
        public func largest(_ limit: Int, after shown: [String] = []) -> (rows: [Row], smaller: Smaller) {
            var rows = rows
            if !shown.isEmpty {
                let order = Dictionary(shown.enumerated().map { ($1, $0) }, uniquingKeysWith: min)
                let known = rows.filter { order[$0.path] != nil }.sorted { order[$0.path]! < order[$1.path]! }
                rows = known + rows.filter { order[$0.path] == nil }
            }
            var smaller = rest
            for row in rows.dropFirst(limit) {
                smaller.count += 1
                if let kind = row.kind { smaller.sizes[kind] += row.size } else { smaller.sizes.values &+= row.sizes.values }
            }
            return (Array(rows.prefix(limit)), smaller)
        }
    }

    public struct NotOpened: Sendable, Equatable {
        public enum Reason: Sendable, Equatable {
            /// On the list of what is never opened.
            case guarded
            /// macOS would ask first, and nobody wanted that yet.
            case asks
            /// macOS or the folder's permissions said no.
            case refused
            /// FXer's copies for Review Changes, which share their room with the files themselves.
            case ownCopies
        }
        public let path: String
        public let reason: Reason
    }

    /// Everything that adds up.
    struct Tally: Sendable, Equatable {
        var sizes = KindSizes()
        /// How many things of each kind.
        var things = SIMD8<Int64>()
        var files: Int64 = 0
        var notOpened: Int64 = 0
        /// Room of files that have another name elsewhere.
        var shared: Int64 = 0

        static func += (a: inout Tally, b: Tally) {
            a.sizes.values &+= b.sizes.values
            a.things &+= b.things
            a.files += b.files
            a.notOpened += b.notOpened
            a.shared += b.shared
        }

        static func -= (a: inout Tally, b: Tally) {
            a.sizes.values &-= b.sizes.values
            a.things &-= b.things
            a.files -= b.files
            a.notOpened -= b.notOpened
            a.shared -= b.shared
        }
    }

    /// The path as people know it.
    public let root: String
    public internal(set) var isFinished = false
    /// Only when the place is a disk.
    public internal(set) var disk: DiskRoom?
    /// The folders and files in it. For the startup disk those of the home folder, too, instead of `Users`.
    public internal(set) var places = Listing()
    /// At most the first 200 that were not opened; `notOpenedCount` has all.
    public internal(set) var notOpened: [NotOpened] = []
    /// Those that macOS would ask about first.
    public internal(set) var asks: [String] = []
    var tally = Tally()
    var things = [Listing](repeating: Listing(), count: 8)
    var removed: [Removed] = []

    init(root: String) { self.root = root }

    /// Before anything is counted, and where nothing can be.
    public static func nothing(at root: String) -> StorageCount { StorageCount(root: root) }

    /// The largest things of a kind, wherever they are. None for Not looked into.
    public func things(of kind: StorageKind) -> Listing { kind == .notLookedInto ? Listing() : things[kind.rawValue] }

    /// What was counted.
    public var counted: Int64 { tally.sizes.total }
    public var files: Int { Int(tally.files) }
    public var notOpenedCount: Int { Int(tally.notOpened) }
    /// The number above everything.
    public var used: Int64 { disk?.used ?? counted }

    /// Used, less everything counted. Nil for a folder, and while it counts, because until then most of it is only not counted yet.
    /// Never below zero: copies that share their room can count to more than is used.
    public var notLookedInto: Int64? { isFinished ? disk.map { max(0, $0.used - counted) } : nil }

    /// Each kind there is, largest first; macOS, Everything else and Not looked into always last.
    /// - Parameter shown: those on show already, which keep their place.
    public func kinds(after shown: [StorageKind] = []) -> [(kind: StorageKind, size: Int64)] {
        var rows = tally.sizes.parts
        rows = rows.filter { !$0.kind.isLast } + rows.filter(\.kind.isLast).sorted { $0.kind.rawValue < $1.kind.rawValue }
        if let left = notLookedInto, left > 0 { rows.append((.notLookedInto, left)) }
        guard !shown.isEmpty else { return rows }
        func place(_ kind: StorageKind) -> Int { kind.isLast ? 100 + kind.rawValue : shown.firstIndex(of: kind) ?? 50 }
        return rows.enumerated().sorted { (place($1.element.kind), $1.offset) > (place($0.element.kind), $0.offset) }.map(\.element)
    }

    /// The bar's parts, as shares of its width. On a disk the rest is free, or while it counts, not counted yet.
    public func bar(after shown: [StorageKind] = []) -> (parts: [(kind: StorageKind, share: Double)], free: Double) {
        let kinds = kinds(after: shown), sum = kinds.reduce(0) { $0 + $1.size }, free = disk?.free ?? 0
        let whole = Double(max(disk.map { max($0.used, sum) + free } ?? sum, 1))
        return (kinds.map { ($0.kind, Double($0.size) / whole) }, Double(free) / whole)
    }

    // MARK: Moved to the Trash

    /// What went, for putting it back.
    struct Removed: Sendable, Equatable {
        let path: String
        let tally: Tally
        let place: Row?
        /// By kind: those in it that had a row.
        let things: [[Row]]
        /// Those in it that had none.
        let smaller: Tally
    }

    /// What emptying the Trash would free of what was moved there from here.
    public var inTrash: Int64 { removed.reduce(0) { $0 + $1.tally.sizes.total } }
    /// Some of it has another name elsewhere, and stays. So it is “up to”.
    public var freesLess: Bool { removed.contains { $0.tally.shared > 0 } }

    /// Takes out a place or a thing that has a row, with everything in it. On a disk, its room is then in Not looked into, where the Trash is.
    /// False when it has no row, so that only a new count can tell.
    @discardableResult public mutating func moveToTrash(_ path: String) -> Bool {
        let place = places.kept.first { $0.path == path }
        guard let gone = (place ?? things.lazy.flatMap(\.kept).first { $0.path == path })?.tally else { return false }
        func isIn(_ row: Row) -> Bool { row.path == path || StoragePlaces.isInside(row.path, path) }
        let inside = things.map { $0.kept.filter(isIn) }
        var smaller = gone
        for kind in StorageKind.counted {
            smaller.things[kind.rawValue] -= Int64(inside[kind.rawValue].count)
            smaller.sizes[kind] -= inside[kind.rawValue].reduce(0) { $0 + $1.size }
        }
        let removed = Removed(path: path, tally: gone, place: place, things: inside, smaller: smaller)
        places.kept.removeAll { $0.path == path }
        for kind in StorageKind.counted {
            things[kind.rawValue].kept.removeAll(where: isIn)
            things[kind.rawValue].rest.count -= Int(smaller.things[kind.rawValue])
            things[kind.rawValue].rest.sizes[kind] -= smaller.sizes[kind]
        }
        adjust(around: removed) { $0 -= $1 }
        self.removed.append(removed)
        return true
    }

    /// After Undo. False when it was not taken out here, or the folder around it went as well.
    @discardableResult public mutating func putBack(_ path: String) -> Bool {
        guard let index = removed.lastIndex(where: { $0.path == path }), !removed.contains(where: { StoragePlaces.isInside(path, $0.path) }) else { return false }
        let back = removed.remove(at: index)
        adjust(around: back) { $0 += $1 }
        if let place = back.place { places.kept.append(place) }
        for kind in StorageKind.counted {
            things[kind.rawValue].kept += back.things[kind.rawValue]
            things[kind.rawValue].rest.count += Int(back.smaller.things[kind.rawValue])
            things[kind.rawValue].rest.sizes[kind] += back.smaller.sizes[kind]
        }
        sort()
        return true
    }

    /// After the Trash was emptied, with how full the disk is now.
    public mutating func trashWasEmptied(_ disk: DiskRoom? = nil) {
        removed = []
        if self.disk != nil, let disk { self.disk = disk }
    }

    /// Everything that holds it.
    private mutating func adjust(around item: Removed, _ change: (inout Tally, Tally) -> Void) {
        change(&tally, item.tally)
        var isInRow = item.place != nil
        for index in places.kept.indices where StoragePlaces.isInside(item.path, places.kept[index].path) {
            change(&places.kept[index].tally, item.tally)
            isInRow = true
        }
        if !isInRow {
            var rest = Tally(sizes: places.rest.sizes)
            change(&rest, item.tally)
            places.rest.sizes = rest.sizes
        }
        for kind in things.indices {
            for index in things[kind].kept.indices where StoragePlaces.isInside(item.path, things[kind].kept[index].path) { change(&things[kind].kept[index].tally, item.tally) }
        }
        sort()
    }

    private mutating func sort() {
        places.kept.sort(by: Row.isLarger)
        for index in things.indices { things[index].kept.sort(by: Row.isLarger) }
    }
}
