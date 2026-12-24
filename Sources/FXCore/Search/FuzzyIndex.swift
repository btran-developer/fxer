import Foundation
import Synchronization

/// Finds names by a few of their letters, fast enough to run on every keystroke over 100,000 of them.
///
/// Names are kept as one block of folded bytes. A 64-bit letter set rules most of them out
/// without looking at a single letter; the rest are scored on all cores.
public struct FuzzyIndex: Sendable {
    public struct Match: Sendable, Equatable {
        public let index: Int
        public let score: Int
    }

    /// Added when the last component matches, and not just the path to it.
    static let inName = 10_000

    public let names: [String]
    private var bytes: [UInt8] = []
    /// 1 where a word begins: after a separator, or at a capital.
    private var starts: [UInt8] = []
    private var offsets: [Int32] = [0]
    /// Where the last path component begins, within the name.
    private var bases: [Int32] = []
    private var masks: [UInt64] = []

    public init(_ names: [String]) {
        self.names = names
        bytes.reserveCapacity(names.count * 40)
        starts.reserveCapacity(names.count * 40)
        offsets.reserveCapacity(names.count + 1)
        for name in names {
            var mask: UInt64 = 0, base = 0, position = 0
            var previous: UInt8 = UInt8(ascii: "/")
            func add(_ raw: UInt8, _ folded: UInt8) {
                let isUpper = raw &- 65 < 26, wasLower = previous &- 97 < 26 || previous &- 48 < 10
                bytes.append(folded)
                starts.append(Self.isSeparator(previous) || (isUpper && wasLower) ? 1 : 0)
                mask |= Self.bit(folded)
                position += 1
                if raw == UInt8(ascii: "/") { base = position }
                previous = raw
            }
            if name.utf8.allSatisfy({ $0 < 128 }) {
                for byte in name.utf8 { add(byte, byte &- 65 < 26 ? byte | 32 : byte) }
            } else {
                for byte in Self.fold(name) { add(byte, byte) }
            }
            offsets.append(Int32(bytes.count))
            bases.append(Int32(base))
            masks.append(mask)
        }
    }

    /// Case and accents do not matter.
    static func fold(_ text: String) -> [UInt8] {
        Array(text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).replacing("đ", with: "d").utf8)
    }

    private static func bit(_ byte: UInt8) -> UInt64 { 1 << UInt64(byte & 63) }
    private static func isSeparator(_ byte: UInt8) -> Bool {
        switch byte {
        case UInt8(ascii: "/"), UInt8(ascii: "."), UInt8(ascii: "_"), UInt8(ascii: "-"), UInt8(ascii: " "): true
        default: false
        }
    }

    /// Best first. Words separated by spaces must all match, in any order.
    public func search(_ query: String, limit: Int = 50, isCancelled: @Sendable () -> Bool = { false }) -> [Match] {
        let terms = query.split(separator: " ").map { Self.fold(String($0)) }.filter { !$0.isEmpty }
        guard !terms.isEmpty, !names.isEmpty else { return [] }
        let needed = terms.joined().reduce(UInt64(0)) { $0 | Self.bit($1) }
        let chunk = max(2048, names.count / (ProcessInfo.processInfo.activeProcessorCount * 4) + 1)
        let found = Mutex<[Match]>([])
        DispatchQueue.concurrentPerform(iterations: (names.count + chunk - 1) / chunk) { part in
            if isCancelled() { return }
            var best: [Match] = []
            bytes.withUnsafeBufferPointer { bytes in
                starts.withUnsafeBufferPointer { starts in
                    for index in part * chunk..<min(names.count, (part + 1) * chunk) where masks[index] & needed == needed {
                        var total = 0
                        for term in terms {
                            guard let score = score(term, index, bytes, starts) else { total = -1; break }
                            total += score
                        }
                        guard total >= 0 else { continue }
                        let match = Match(index: index, score: total)
                        if best.count == limit, !isBetter(match, best[limit - 1]) { continue }
                        let place = best.firstIndex { isBetter(match, $0) } ?? best.count
                        best.insert(match, at: place)
                        if best.count > limit { best.removeLast() }
                    }
                }
            }
            found.withLock { $0 += best }
        }
        if isCancelled() { return [] }
        return Array(found.withLock { $0 }.sorted(by: isBetter).prefix(limit))
    }

    private func isBetter(_ a: Match, _ b: Match) -> Bool {
        if a.score != b.score { return a.score > b.score }
        let x = offsets[a.index + 1] - offsets[a.index], y = offsets[b.index + 1] - offsets[b.index]
        return x != y ? x < y : a.index < b.index
    }

    private func score(_ term: [UInt8], _ index: Int, _ bytes: UnsafeBufferPointer<UInt8>, _ starts: UnsafeBufferPointer<UInt8>) -> Int? {
        let start = Int(offsets[index]), end = Int(offsets[index + 1]), base = start + Int(bases[index])
        if !term.contains(UInt8(ascii: "/")), let score = Self.score(term, base, end, bytes, starts) { return score + Self.inName }
        // Letters strewn over a long path are a coincidence, not a match.
        guard let score = Self.score(term, start, end, bytes, starts), score >= term.count * 18 else { return nil }
        return score
    }

    private static func score(
        _ term: [UInt8], _ start: Int, _ end: Int, _ bytes: UnsafeBufferPointer<UInt8>, _ starts: UnsafeBufferPointer<UInt8>
    ) -> Int? {
        let count = term.count
        guard end - start >= count else { return nil }

        // In one piece is best: at the beginning, else at a word, else anywhere.
        var whole = -1, at = start
        while at + count <= end {
            if bytes[at] == term[0] {
                var i = 1
                while i < count, bytes[at + i] == term[i] { i += 1 }
                if i == count {
                    whole = max(whole, count * 30 + (at == start ? 80 : starts[at] == 1 ? 50 : 0))
                    if at == start || whole >= count * 30 + 50 { break }
                }
            }
            at += 1
        }
        if whole >= 0 { return whole + (end - start == count ? 100 : 0) - min(40, (end - start - count) / 2) }

        // In pieces: find where it ends, then walk back for the tightest fit.
        var next = 0
        at = start
        while at < end, next < count { if bytes[at] == term[next] { next += 1 }; at += 1 }
        guard next == count else { return nil }
        var score = 0, wanted = count - 1, previous = -1
        at -= 1
        while wanted >= 0 {
            if bytes[at] == term[wanted] {
                score += 10 + (starts[at] == 1 ? 22 : 0) + (previous == at + 1 ? 14 : 0)
                if previous > at + 1 { score -= min(10, previous - at - 1) }
                previous = at
                wanted -= 1
            }
            at -= 1
        }
        return max(0, score)
    }
}
