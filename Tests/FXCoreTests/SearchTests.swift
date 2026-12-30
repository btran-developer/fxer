import Foundation
import Synchronization
import Testing
@testable import FXCore

@Suite struct FilterTests {
    @Test func names() {
        #expect(NameFilter("").isEmpty && NameFilter("  ").matches("x"))
        #expect(NameFilter("TEST js").matches("date.test.js") && !NameFilter("test ts").matches("date.test.js"))
        #expect(NameFilter("resume").matches("Résumé.pdf") && NameFilter("é").matches("cafe\u{301}"))
        #expect(!NameFilter("dte").matches("date"))
    }

    private func project() throws -> TempFolder {
        let temp = try TempFolder()
        for folder in ["src/utils", ".git", "node_modules/date"] { try temp.folder(folder) }
        for file in ["date.ts", "src/date.ts", "src/utils/date.test.ts", "src/other.ts", "node_modules/date/date.js"] { try temp.file(file) }
        return temp
    }

    @Test func subfolders() throws {
        let temp = try project(), search = SubfolderSearch(root: temp.path, includesHidden: false)
        for _ in 0..<2 { // Once from the disk, once from memory.
            var last: SubfolderSearch.Update?
            search.run(NameFilter("date"), order: ItemOrder(), isCancelled: { false }) { last = $0 }
            #expect(last?.items.map(\.key).sorted() == ["date.ts", "src/date.ts", "src/utils/date.test.ts"])
            #expect(last?.items.first { $0.name == "date.test.ts" }?.location == "src/utils")
            #expect(last?.skipped == [".git", "node_modules"] && last?.isFinished == true && last?.isTruncated == false)
        }
        // A file that went away since is left out.
        try FileManager.default.removeItem(atPath: temp.path + "/src/date.ts")
        var last: SubfolderSearch.Update?
        search.run(NameFilter("date"), order: ItemOrder(), isCancelled: { false }) { last = $0 }
        #expect(last?.items.count == 2)
        search.run(NameFilter("date"), order: ItemOrder(), isCancelled: { true }) { _ in Issue.record("cancelled, yet reported") }
    }
}

@Suite struct FoundTests {
    @Test func nameIsTheLastPart() {
        for path in ["date.ts", "src/utils/date.test.ts", "a b/ü.txt", "src/\u{301}x.txt"] {
            #expect(Array(TreeWalker.Found(path: path, isFolder: false).name.utf8) == Array(path.utf8.split(separator: UInt8(ascii: "/")).last!))
        }
    }
}

@Suite struct PaletteTests {
    private func setUp() throws -> (TempFolder, PaletteSearch) {
        let temp = try TempFolder()
        for folder in ["proj/src/utils", "proj/docs", "other place"] { try temp.folder(folder) }
        for file in ["proj/src/utils/date.ts", "proj/src/main.ts", "proj/src/a:12", "proj/.env", "proj/package.json"] { try temp.file(file) }
        var habits = FolderHabits()
        for path in ["/other place", "/proj/src", "/proj/src"] { habits.visit(temp.path + path) }
        let built = Mutex<FileIndex?>(nil)
        FileIndex.build(root: temp.path + "/proj", includesHidden: false, isCancelled: { false }) { index in built.withLock { $0 = index } }
        return (temp, PaletteSearch(folder: temp.path + "/proj/src", habits: habits, index: built.withLock { $0 },
                                    commands: ["New Folder", "Copy As: Full Path", "Undo"], home: temp.path))
    }

    @Test func emptyShowsHabitsThenCommands() throws {
        let (temp, search) = try setUp(), results = search.run("")
        #expect(results.folders == [temp.path + "/other place"]) // Not where we already are.
        #expect(results.commands == [0, 1, 2] && results.files.isEmpty)
    }

    @Test func words() throws {
        let (temp, search) = try setUp()
        #expect(search.run("other").folders == [temp.path + "/other place"])
        #expect(search.run("date").files.map(\.location.path) == [temp.path + "/proj/src/utils/date.ts"])
        #expect(search.run("copy path").commands == [1])
        #expect(search.run("> fold").commands == [0] && search.run(">date").files.isEmpty)
        #expect(search.run("zzzz") == .init())
    }

    @Test func paths() throws {
        let (temp, search) = try setUp()
        func first(_ text: String) -> PaletteSearch.Place? { search.run(text).places.first }
        #expect(first("~/proj")?.location == FileLocation(path: temp.path + "/proj") && first("~/proj")?.isFolder == true)
        #expect(first("utils/date.ts:3:7")?.location == FileLocation(path: temp.path + "/proj/src/utils/date.ts", line: 3, column: 7))
        #expect(first("\"~/other place\"")?.isFolder == true && first("~/other\\ place")?.isFolder == true)
        #expect(first("file://\(temp.path)/other%20place")?.isFolder == true)
        #expect(first("..")?.location.path == temp.path + "/proj")
        // As a compiler prints it: from the project's root.
        #expect(first("src/main.ts:9")?.location == FileLocation(path: temp.path + "/proj/src/main.ts", line: 9))
        // A real colon in a name wins, and a folder has no lines.
        #expect(first("./a:12")?.location == FileLocation(path: temp.path + "/proj/src/a:12"))
        #expect(first("~/proj:4")?.location.line == nil)
        #expect(search.run("~/nope/x").missing == temp.path + "/nope/x")
    }

    @Test func aNameWithALine() throws {
        let (temp, search) = try setUp()
        #expect(search.run("date.ts:12").files.first?.location == FileLocation(path: temp.path + "/proj/src/utils/date.ts", line: 12))
        #expect(search.run("date.ts:12").missing == nil)
    }

    @Test func completes() throws {
        let (temp, search) = try setUp()
        #expect(search.run("~/pr").places.map(\.location.path) == [temp.path + "/proj"])
        #expect(search.run("~/proj/").places.map(\.location.path) == ["", "/docs", "/src", "/package.json"].map { temp.path + "/proj" + $0 })
        #expect(search.run("~/proj/.e").places.map(\.location.path) == [temp.path + "/proj/.env"])
    }

    /// 100,000 names, every keystroke. Debug builds are slower; the real figure comes from scripts/bench.sh.
    @Test func manyNames() {
        let found = (0..<100_000).map { TreeWalker.Found(path: "packages/module\($0 % 500)/src/feature\($0 % 37)/file\($0).swift", isFolder: false) }
        let index = FileIndex(root: "/r", found: found)
        #expect(index.count == 100_000)
        #expect(index.search("file99999", limit: 5).first?.relative.hasSuffix("file99999.swift") == true)
    }

    /// Folders come first in Cmd-K, so letters strewn over the way to one must not beat the file with that very name.
    @Test func aFolderDoesNotMatchByAccident() {
        var habits = FolderHabits()
        // The letters of "newt" are in here: at the end of 10wOCn, in files, and where work and target begin.
        for path in ["/private/tmp/fxer-ui-test.10wOCn/files/work/target", "/private/tmp/fxer-ui-test.10wOC1N/files/work/target"] { habits.visit(path) }
        #expect(habits.search("newt").isEmpty)
        let index = FileIndex(root: "/crowd", found: [.init(path: "shelf 39/newt", isFolder: true)])
        let results = PaletteSearch(folder: "/crowd", habits: habits, index: index, commands: ["New Tab"], home: "/none").run("newt")
        #expect(results.folders.isEmpty && results.files.first?.location.path == "/crowd/shelf 39/newt")
        // By its name, part of the way in one piece, or where the names on the way begin.
        for query in ["target", "work", "work/target", "fwt", "wt"] { #expect(habits.search(query).count == 2, "\(query)") }
    }
}
