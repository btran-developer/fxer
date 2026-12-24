/// Narrows a list to names that contain what was typed. Every word must occur; case and accents do not matter.
public struct NameFilter: Sendable, Equatable {
    private let terms: [[UInt8]]

    public init(_ text: String) {
        terms = text.split(whereSeparator: \.isWhitespace).map { FuzzyIndex.fold(String($0)) }.filter { !$0.isEmpty }
    }

    public var isEmpty: Bool { terms.isEmpty }

    public func matches(_ name: String) -> Bool {
        if isEmpty { return true }
        let isPlain = name.utf8.allSatisfy { $0 < 128 }
        let bytes = isPlain ? name.utf8.map { $0 &- 65 < 26 ? $0 | 32 : $0 } : FuzzyIndex.fold(name)
        return terms.allSatisfy { Self.contains(bytes, $0) }
    }

    private static func contains(_ bytes: [UInt8], _ term: [UInt8]) -> Bool {
        guard bytes.count >= term.count else { return false }
        return (0...bytes.count - term.count).contains { start in
            bytes[start] == term[0] && term.indices.allSatisfy { bytes[start + $0] == term[$0] }
        }
    }
}
