import Foundation
import Testing
@testable import FXCore

@Suite struct ManualTests {
    private let small = Manual(files: [
        ("01-a.md", "# First\n\nHello.\n\n## Undo and redo\n<!-- find: oops, revert -->\n\nPress ⌘Z. See [more](#why-can’t-i) or [this](02-b.md#rename).\n\n## Why can’t I?\n\n```\n## not a topic\n```\n"),
        ("02-b.md", "# Second\n\n## Rename\n<!-- find: change name -->\n\nPress F2, not ⇧⌘N.\n"),
    ])

    /// The real one, as it goes into the app.
    private let real: Manual = {
        let docs = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../docs").standardizedFileURL
        func text(_ url: URL) -> String { (try? String(contentsOf: url, encoding: .utf8)) ?? "" }
        let chapters = ((try? FileManager.default.contentsOfDirectory(atPath: docs.path + "/manual")) ?? []).filter { $0.hasSuffix(".md") }.sorted()
        return Manual(files: chapters.map { ($0, text(docs.appending(path: "manual/" + $0))) } + [("features.md", text(docs.appending(path: "features.md")))])
    }()

    @Test func reading() {
        #expect(small.chapters.map(\.title) == ["First", "Second"] && small.chapters[0].introduction == "Hello.")
        #expect(small.topics.map(\.title) == ["Undo and redo", "Why can’t I?", "Rename"] && small.topics.map(\.chapter) == [0, 0, 1])
        #expect(small.topics.map(\.anchor) == ["undo-and-redo", "why-cant-i", "rename"])
        #expect(small.topics[0].keywords == "oops, revert" && !small.topics[0].text.contains("find:"))
        #expect(small.topics[1].text.contains("## not a topic"))
    }

    @Test func links() {
        #expect(small.target(of: "#undo-and-redo", in: 0)?.topic?.title == "Undo and redo" && small.target(of: "#rename", in: 0) == nil)
        #expect(small.target(of: "02-b.md#rename", in: 0)?.topic?.title == "Rename")
        #expect(small.target(of: "../02-b.md#rename", in: 0)?.topic?.title == "Rename")
        #expect(small.target(of: "02-b.md", in: 0)?.chapter == 1 && small.target(of: "other.md", in: 0) == nil)
    }

    @Test func searching() {
        func titles(_ query: String, inText: Bool = false) -> [String] { small.search(query, inText: inText).map { small.topics[$0].title } }
        #expect(titles("how do I undo") == ["Undo and redo"] && titles("OOPS") == ["Undo and redo"])
        #expect(titles("renaming") == ["Rename"] && titles("change nam") == ["Rename"])
        #expect(titles("press").isEmpty && titles("press", inText: true).count == 2)
        #expect(titles("undo bananas").isEmpty && titles("how do I").isEmpty && titles("").isEmpty)
        #expect(Manual.isQuestion("How do I rename?") && !Manual.isQuestion("how") && !Manual.isQuestion("new folder"))
    }

    @Test func shortcuts() {
        #expect(Manual.shortcuts(in: "Press ⇧⌘., then ⌘K. Or ⌘Return, ⌘, and ⌃⌘1 to ⌃⌘4, not ⌘ alone.") == ["⇧⌘.", "⌘K", "⌘↩", "⌘,", "⌃⌘1", "⌃⌘4"])
    }

    @Test func namedKeys() {
        func keys(_ text: String) -> [String] { Manual.namedKeys(in: text).map { String(text[$0]) } }
        #expect(keys("Press Space, → or fn F. Hold Option to copy.") == ["Space", "→", "fn F", "Option"])
        #expect(keys("Choose **Open in New Tab**, or press Tab. Show Next Tab.") == ["Tab"])
        #expect(keys("⌘↓ and (→) and Spaces and Commands").isEmpty)
        #expect(keys("⌃⇥ (Control and Tab)").isEmpty && keys("⇥\nTab\nAbove Caps Lock").isEmpty && keys("⌫ Delete and ⇥ Tab.").isEmpty && keys("⌘K\nReturn\nOpens") == ["Return"])
    }

    @Test func palette() {
        let search = PaletteSearch(folder: "/none", habits: FolderHabits(), index: nil, commands: ["Rename", "Undo"], manual: small, home: "/none")
        #expect(search.run("rename").manual == [2] && search.run("rename").commands == [0] && !search.run("rename").isQuestion)
        #expect(search.run("how do I undo").isQuestion && search.run("how do I undo").manual == [0])
        #expect(search.run("?").manual == [0, 1, 2] && search.run("? press").manual == [0, 2] && search.run("? rename").commands.isEmpty)
        let changed = PaletteSearch(folder: "/none", habits: FolderHabits(), index: nil, commands: ["What Changed"], manual: small, home: "/none")
        #expect(!changed.run("what changed").isQuestion && !changed.run("What ch").isQuestion && changed.run("what is undo").isQuestion)
        #expect(search.run("").manual.isEmpty && search.run(">rename").manual.isEmpty && search.run("re").manual.isEmpty)
    }

    @Test func theRealOneIsWhole() {
        #expect(real.chapters.count >= 8 && real.chapters.last?.file == "features.md")
        for chapter in real.chapters {
            #expect(!chapter.title.isEmpty && !chapter.topics.isEmpty, "\(chapter.file)")
            #expect(Set(chapter.topics.map(\.anchor)).count == chapter.topics.count, "two topics of \(chapter.file) have the same title")
            #expect(chapter.topics.allSatisfy { !$0.text.isEmpty }, "\(chapter.file)")
        }
        for (number, chapter) in real.chapters.enumerated() {
            for text in [chapter.introduction] + chapter.topics.map(\.text) {
                for match in text.matches(of: /\]\(([^)]+)\)/) where !match.1.hasPrefix("http") {
                    #expect(real.target(of: String(match.1), in: number) != nil, "\(chapter.file) links to \(match.1)")
                }
            }
        }
    }

    /// What people would type, and the page they should land on.
    @Test(arguments: [
        ("how do I undo", "Undo and redo"), ("dotfiles", "Hidden files"), ("cut", "Copy and move"), ("delete", "Delete files"),
        ("batch rename", "What FXer can’t do yet"), ("zip", "Compress and extract"), ("icon view", "Icons, list or columns"), ("column view", "Icons, list or columns"), ("claude code", "Start an AI agent"),
        ("empty trash", "Empty the Trash"), ("folder size", "Get Info"), ("chmod", "Get Info"), ("locked", "A file is locked"), ("rar", "An archive doesn’t open"),
        ("permission", "macOS keeps a folder private"), ("greyed out", "Why is something dimmed?"), ("git status", "See what changed"),
        ("node_modules", "node_modules and other generated folders"), ("command not found", "The terminal can’t find the command"),
        ("default editor", "Open in your editor or terminal"), ("newest", "Sort the list"), ("1 MB", "Previews of very large files"),
        ("limits", "What FXer can’t do yet"), ("finder differences", "Coming from Finder"),
    ])
    func finds(query: String, title: String) {
        let found = real.search(query, inText: true, limit: 3).map { real.topics[$0].title }
        #expect(found.contains(title), "\(query) finds \(found)")
    }
}
