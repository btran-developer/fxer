import Foundation

public struct ItemOrder: Sendable, Equatable {
    public enum Column: String, Sendable, CaseIterable {
        case name, modified, size, kind
    }

    public var column: Column
    public var ascending: Bool
    /// By date and size as well. By name and kind they come first anyway.
    public var foldersAlwaysFirst: Bool

    public init(_ column: Column = .name, ascending: Bool = true, foldersAlwaysFirst: Bool = false) {
        self.column = column
        self.ascending = ascending
        self.foldersAlwaysFirst = foldersAlwaysFirst
    }

    /// Whoever sorts by date or size asks for the newest or largest, whatever it is.
    private var foldersFirst: Bool { foldersAlwaysFirst || column == .name || column == .kind }

    /// Ties are settled by name, A to Z.
    public func sorted(_ items: [FileItem]) -> [FileItem] {
        let keys = items.map { NaturalOrder.Key($0.name) }
        let foldersFirst = foldersFirst, kinds = column == .kind ? Self.places(of: items) : []
        let order = items.indices.sorted { a, b in
            let x = items[a], y = items[b]
            if foldersFirst, x.isFolder != y.isFolder { return x.isFolder }
            let primary: ComparisonResult = switch column {
            case .name: .orderedSame
            case .modified: Self.compare(x.modified, y.modified)
            case .size: Self.compare(x.size ?? -1, y.size ?? -1)
            case .kind: Self.compare(kinds[a], kinds[b])
            }
            if primary != .orderedSame {
                return (primary == .orderedAscending) == ascending
            }
            let byName = NaturalOrder.compare(keys[a], keys[b])
            return column == .name && !ascending ? byName == .orderedDescending : byName == .orderedAscending
        }
        return order.map { items[$0] }
    }

    /// Where the kind of each comes among all kinds. There are few of them, and the system's comparison is slow, so it is asked about each only once.
    private static func places(of items: [FileItem]) -> [Int] {
        var place: [String: Int] = [:], last: String?, next = 0
        for kind in Set(items.map(\.kind)).sorted(by: { $0.localizedStandardCompare($1) == .orderedAscending }) {
            // Two that differ and yet compare as the same leave the order to the names.
            if let last, last.localizedStandardCompare(kind) != .orderedSame { next += 1 }
            place[kind] = next
            last = kind
        }
        return items.map { place[$0.kind]! }
    }

    private static func compare<T: Comparable>(_ a: T, _ b: T) -> ComparisonResult {
        a < b ? .orderedAscending : a > b ? .orderedDescending : .orderedSame
    }
}

/// Finder's order: `file2` before `file10`, upper and lower case together.
///
/// `localizedStandardCompare` gives exactly that but is slow over a big folder.
/// Plain ASCII names, nearly all of them in practice, get a byte key that sorts
/// the same way; anything else falls back to the system's comparison.
public enum NaturalOrder {
    public struct Key: Sendable {
        let name: String
        let bytes: [UInt8]?

        public init(_ name: String) {
            self.name = name
            bytes = Self.encode(name)
        }

        /// ASCII punctuation in the order the system's collation puts it.
        private static let weights: [UInt8] = {
            var table = [UInt8](repeating: 0, count: 128)
            var next: UInt8 = 1
            for byte in " _-,;:!?.'\"()[]{}@*/\\&#%`^+<=>|~$".utf8 {
                table[Int(byte)] = next
                next += 1
            }
            for digit in UInt8(ascii: "0")...UInt8(ascii: "9") { table[Int(digit)] = next }
            next += 1
            for letter in 0..<UInt8(26) {
                table[Int(UInt8(ascii: "a") + letter)] = next + letter
                table[Int(UInt8(ascii: "A") + letter)] = next + letter
            }
            return table
        }()

        private static func encode(_ name: String) -> [UInt8]? {
            let source = Array(name.utf8)
            var key: [UInt8] = []
            key.reserveCapacity(source.count + 8)
            var i = 0
            while i < source.count {
                let byte = source[i]
                guard byte < 128, weights[Int(byte)] != 0 else { return nil }
                key.append(weights[Int(byte)])
                i += 1
                guard isDigit(byte) else { continue }
                // A number: its length, then its digits, so that longer means larger.
                var start = i - 1
                while i < source.count, isDigit(source[i]) { i += 1 }
                while start < i - 1, source[start] == UInt8(ascii: "0") { start += 1 }
                guard i - start < 255 else { return nil }
                key.append(UInt8(i - start))
                key.append(contentsOf: source[start..<i])
            }
            return key
        }

        private static func isDigit(_ byte: UInt8) -> Bool { byte &- UInt8(ascii: "0") < 10 }
    }

    public static func compare(_ a: Key, _ b: Key) -> ComparisonResult {
        if let x = a.bytes, let y = b.bytes {
            let common = min(x.count, y.count)
            let difference = memcmp(x, y, common)
            if difference != 0 { return difference < 0 ? .orderedAscending : .orderedDescending }
            if x.count != y.count { return x.count < y.count ? .orderedAscending : .orderedDescending }
        }
        let system = a.name.localizedStandardCompare(b.name)
        if system != .orderedSame || a.name == b.name { return system }
        // Never leave two different names tied, or rows could swap between refreshes.
        return a.name < b.name ? .orderedAscending : .orderedDescending
    }
}
