import Foundation
import Testing
@testable import FXCore

@Suite struct SortTests {
    private func item(_ name: String, folder: Bool = false, size: Int64? = nil, age: Double = 0, kind: String = "Document") -> FileItem {
        FileItem(path: "/" + name, name: name, isFolder: folder, size: size, modified: Date(timeIntervalSince1970: -age), kind: kind)
    }

    private func names(_ order: ItemOrder, _ items: [FileItem]) -> [String] { order.sorted(items).map(\.name) }

    @Test func numbersSortByValue() {
        let items = ["file10", "file2", "File1", "file02b"].map { item($0) }
        #expect(names(ItemOrder(), items) == ["File1", "file2", "file02b", "file10"])
    }

    @Test func foldersComeFirstInBothDirections() {
        let items = [item("a"), item("z", folder: true), item("b"), item("y", folder: true)]
        #expect(names(ItemOrder(.name), items) == ["y", "z", "a", "b"])
        #expect(names(ItemOrder(.name, ascending: false), items) == ["z", "y", "b", "a"])
    }

    /// The question there is what is newest or largest, and folders are part of the answer.
    @Test func dateAndSizeMixFoldersIn() {
        let items = [item("old folder", folder: true, age: 9), item("new.txt", size: 1, age: 1), item("newest folder", folder: true, age: 0), item("older.txt", size: 7, age: 5)]
        #expect(names(ItemOrder(.modified, ascending: false), items) == ["newest folder", "new.txt", "older.txt", "old folder"])
        #expect(names(ItemOrder(.modified), items) == ["old folder", "older.txt", "new.txt", "newest folder"])
        #expect(names(ItemOrder(.size, ascending: false), items) == ["older.txt", "new.txt", "newest folder", "old folder"])
        #expect(names(ItemOrder(.modified, ascending: false, foldersAlwaysFirst: true), items) == ["newest folder", "old folder", "new.txt", "older.txt"])
    }

    @Test func sizeTiesFallBackToName() {
        let items = [item("c", size: 5), item("b", size: 5), item("a", size: 9)]
        #expect(names(ItemOrder(.size), items) == ["b", "c", "a"])
        #expect(names(ItemOrder(.size, ascending: false), items) == ["a", "b", "c"])
    }

    @Test func dateAndKind() {
        let items = [item("old", age: 100, kind: "Zip"), item("new", age: 1, kind: "App")]
        #expect(names(ItemOrder(.modified), items) == ["old", "new"])
        #expect(names(ItemOrder(.kind), items) == ["new", "old"])
    }

    /// Kinds are compared once and not for each pair of files, which must not show.
    @Test func kindsSortAsTheSystemSays() {
        let kinds = ["zip archive", "Zip archive", "App", "Text 10", "Text 2", "Éditeur", "Edit", "Folder"]
        let items = (0..<200).map { item("file\($0 * 37 % 200)", folder: $0 % 9 == 0, kind: kinds[$0 % kinds.count]) }
        for ascending in [true, false] {
            let expected = items.sorted { a, b in
                if a.isFolder != b.isFolder { return a.isFolder }
                let byKind = a.kind.localizedStandardCompare(b.kind)
                if byKind != .orderedSame { return (byKind == .orderedAscending) == ascending }
                return a.name.localizedStandardCompare(b.name) == .orderedAscending
            }
            #expect(names(ItemOrder(.kind, ascending: ascending), items) == expected.map(\.name))
        }
    }

    /// The fast key must agree with the system's order, or mixed folders would sort oddly.
    @Test func fastKeysMatchTheSystem() {
        var random = SplitMix(state: 42)
        let alphabet = Array("abzABZ0123459 _-,;:!?.'\"()[]{}@*\\&#%`^+<=>|~$")
        for _ in 0..<20_000 {
            let a = String((0..<Int.random(in: 1...7, using: &random)).map { _ in alphabet.randomElement(using: &random)! })
            let b = String((0..<Int.random(in: 1...7, using: &random)).map { _ in alphabet.randomElement(using: &random)! })
            let system = a.localizedStandardCompare(b)
            guard system != .orderedSame else { continue }
            #expect(NaturalOrder.compare(.init(a), .init(b)) == system, "\(a) | \(b)")
        }
    }

    @Test func nonASCIINamesSortWithTheRest() {
        let items = ["zebra", "Đà Nẵng", "éclair", "apple", "eel"].map { item($0) }
        let expected = items.map(\.name).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        #expect(names(ItemOrder(), items) == expected)
    }

    struct SplitMix: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }
}
