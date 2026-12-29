import Foundation

/// Taking back a part of what a difference shows.
extension Diff {
    /// Lines that changed and stand together: what one arrow takes back.
    public var changes: [ClosedRange<Int>] {
        var found: [ClosedRange<Int>] = []
        for (row, line) in lines.enumerated() where line.isChange {
            // "No newline at end of file" stands between the two halves of a change.
            let isNext = found.last.map { last in lines[(last.upperBound + 1)..<row].allSatisfy { $0.kind == .note } } ?? false
            if isNext, let last = found.popLast() { found.append(last.lowerBound...row) } else { found.append(row...row) }
        }
        return found
    }

    public func changedLines(in rows: ClosedRange<Int>) -> Int { rows.clamped(to: 0...max(0, lines.count - 1)).count { lines.indices.contains($0) && lines[$0].isChange } }

    /// The new file with only these rows as they were before: added lines go, removed ones return. By bytes, so that nothing else in the file changes.
    ///
    /// Nil when the two files are not the ones that were compared.
    func discarding(_ rows: ClosedRange<Int>, old: [UInt8], new: [UInt8]) -> [UInt8]? {
        guard !isTruncated, !isBinary else { return nil }
        let before = Self.split(old), now = Self.split(new)
        // Git can store other line ends than the file has. The lines around a change tell: they are the same but for that.
        var hasReturns: Bool?
        for line in lines where line.kind == .context {
            guard let a = line.old, let b = line.new, before.indices.contains(a - 1), now.indices.contains(b - 1) else { return nil }
            guard before[a - 1] != now[b - 1] else { continue }
            guard Self.ended(before[a - 1], withReturn: false) == Self.ended(now[b - 1], withReturn: false) else { return nil }
            hasReturns = now[b - 1].suffix(2).elementsEqual([13, 10])
        }
        var made: [ArraySlice<UInt8>] = [], next = 0
        for (row, line) in lines.enumerated() {
            if let number = line.new {
                guard number - 1 >= next, number <= now.count else { return nil }
                made += now[next..<number - 1]
                if line.kind != .added || !rows.contains(row) { made.append(now[number - 1]) }
                next = number
            } else if let number = line.old, rows.contains(row) {
                guard before.indices.contains(number - 1) else { return nil }
                made.append(hasReturns.map { Self.ended(before[number - 1], withReturn: $0) } ?? before[number - 1])
            }
        }
        made += now[next...]
        // A last line without an end can now have others after it.
        let end: [UInt8] = (now.first ?? before.first)?.suffix(2).elementsEqual([13, 10]) == true ? [13, 10] : [10]
        for index in made.indices.dropLast() where made[index].last != 10 { made[index] += end }
        return Array(made.joined())
    }

    /// Each with its end.
    private static func split(_ bytes: [UInt8]) -> [ArraySlice<UInt8>] {
        var found: [ArraySlice<UInt8>] = [], start = 0
        for (index, byte) in bytes.enumerated() where byte == 10 {
            found.append(bytes[start...index])
            start = index + 1
        }
        if start < bytes.count { found.append(bytes[start...]) }
        return found
    }

    private static func ended(_ line: ArraySlice<UInt8>, withReturn: Bool) -> ArraySlice<UInt8> {
        guard line.last == 10 else { return line }
        let words = line.dropLast(line.suffix(2).first == 13 ? 2 : 1)
        return words + (withReturn ? [13, 10] : [10])
    }
}

extension Diff.Line {
    public var isChange: Bool { kind == .added || kind == .removed }
}
