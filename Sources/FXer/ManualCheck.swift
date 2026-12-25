#if DEBUG || FXER_TOOLS
import AppKit
import FXCore

/// Whether the manual still describes this app. Compares it with the menu bar, where every action is.
enum ManualCheck {
    /// Work as the text says, and are not in a menu, or are there twice.
    private static let elsewhere: Set<String> = ["⌘↓", "⌃⌘S", "⌃⌘F", "⇧⌘[", "⇧⌘]"]
    /// AppKit's own, which need no explaining.
    private static let usual: Set<String> = [
        "About FXer", "Hide FXer", "Hide Others", "Show All", "Quit FXer", "Minimize", "Zoom", "Select All",
    ]

    static func problems(in manual: Manual) -> [String] {
        guard !manual.topics.isEmpty else { return ["the manual is empty"] }
        let commands = MenuCommands.all(), keys = Set(commands.map(\.keys))
        var problems: [String] = []
        for chapter in manual.chapters {
            for (title, text) in [("introduction", chapter.introduction)] + chapter.topics.map({ ($0.title, $0.text) }) {
                for wrong in Manual.shortcuts(in: text).subtracting(keys).subtracting(elsewhere).sorted() {
                    problems.append("\(chapter.file), \(title): no command has \(wrong)")
                }
            }
        }
        guard let list = manual.chapters.first(where: { $0.file == "features.md" }) else { return problems + ["features.md is missing"] }
        let text = ([list.introduction] + list.topics.map(\.text)).joined(separator: "\n"), named = Manual.shortcuts(in: text)
        for command in commands where !usual.contains(command.title) {
            // Folders, apps and a project's commands are not features by themselves.
            if command.menu == "Go", command.keys.isEmpty { continue }
            if ["Open In: ", "Run: "].contains(where: command.title.hasPrefix) { continue }
            let title = (command.title.split(separator: ": ").last.map(String.init) ?? command.title).replacing("…", with: "")
            if command.keys.isEmpty ? !text.localizedCaseInsensitiveContains(title) : !named.contains(command.keys) && !text.contains(command.keys) {
                problems.append("features.md: nothing about \(command.title) \(command.keys)")
            }
        }
        return problems
    }

    /// Whether the manual stays below everything else in Cmd-K, unless somebody asks a question.
    static func palette(_ manual: Manual) -> [String] {
        let titles = MenuCommands.all().map(\.title)
        let folder = NSTemporaryDirectory()
        let with = PaletteSearch(folder: folder, habits: FolderHabits(), index: nil, commands: titles, manual: manual)
        let without = PaletteSearch(folder: folder, habits: FolderHabits(), index: nil, commands: titles)
        var problems: [String] = []
        for title in titles + ["new folder", "new tab", "hidden", "terminal", "copy path", "undo", "settings"] {
            let query = title.replacing("…", with: ""), new = with.run(query), old = without.run(query)
            if new.isQuestion || new.commands != old.commands || new.places != old.places { problems.append("⌘K: “\(query)” no longer finds the same first") }
        }
        for query in ["how do I undo", "how to rename"] where !with.run(query).isQuestion || with.run(query).manual.isEmpty {
            problems.append("⌘K: “\(query)” is not answered by the manual")
        }
        return problems
    }

    /// The window itself, asked in the way AppKit does after a key was pressed. The keys are up to SelfTest.
    static func window(_ manual: Manual) async -> [String] {
        ManualWindowController.show()
        try? await Task.sleep(for: .milliseconds(300))
        guard let shown = ManualWindowController.shared, let window = shown.window else { return ["the manual did not open"] }
        var problems: [String] = []
        func expect(_ what: String, _ isRight: Bool) { if !isRight { problems.append("window: \(what). It shows \(shown.here), \(shown.listed.prefix(3))") } }
        func press(_ command: Selector) { _ = shown.control(shown.field, textView: NSTextView(), doCommandBy: command) }
        let titles = manual.chapters.map(\.title)

        expect("starts with the chapters", shown.listed == titles && shown.here == [titles[0]])
        // Every link, back and forth.
        for (number, chapter) in manual.chapters.enumerated() {
            shown.open(chapter: number)
            var links: [URL] = []
            if let text = shown.page.textStorage {
                text.enumerateAttribute(.link, in: NSRange(location: 0, length: text.length)) { link, _, _ in if let link = link as? URL { links.append(link) } }
            }
            let written = ([chapter.introduction] + chapter.topics.map(\.text)).joined().matches(of: /\]\([^)]+\)/).count
            expect("\(chapter.file) has \(written) links and \(links.count) can be clicked", links.count >= written)
            for link in links where !(link.scheme ?? "").hasPrefix("http") {
                let before = shown.here
                guard let target = manual.target(of: link.relativeString, in: number) else { expect("\(link) leads nowhere", false); continue }
                let there = [titles[target.chapter]] + (target.topic.map { [$0.title] } ?? [])
                expect("\(link) can be clicked", shown.textView(shown.page, clickedOnLink: link, at: 0))
                expect("\(link) leads to \(there)", shown.here == there)
                shown.goBack(nil)
                expect("back from \(link)", shown.here == before)
                shown.goForward(nil)
                expect("forward to \(link)", shown.here == there)
                shown.goBack(nil)
            }
        }
        shown.find("undo")
        let found = shown.listed
        expect("undo finds its topic first", found.first == "Undo and redo" && found.count > 1)
        press(#selector(NSResponder.moveDown(_:)))
        expect("Down opens the first result", shown.here.last == found.first)
        press(#selector(NSResponder.moveDown(_:)))
        expect("Down again opens the second", shown.here.last == found[1])
        press(#selector(NSResponder.moveUp(_:)))
        expect("Up goes back to the first", shown.here.last == found.first)
        shown.find("rename")
        press(#selector(NSResponder.insertNewline(_:)))
        expect("Return opens the best result", shown.here.last == shown.listed.first)
        shown.find("xylophone")
        expect("nonsense finds nothing", shown.listed.isEmpty)
        press(#selector(NSResponder.cancelOperation(_:)))
        expect("Escape empties the search", shown.field.stringValue.isEmpty && shown.listed == titles && window.isVisible)
        press(#selector(NSResponder.cancelOperation(_:)))
        expect("Escape closes the window", !window.isVisible)
        return problems
    }

    static func report() async -> Bool {
        let manual = await ManualLibrary.loading.value
        let problems = problems(in: manual) + palette(manual) + (await window(manual))
        problems.forEach { print("FAIL  \($0)") }
        print("\(manual.topics.count) topics in \(manual.chapters.count) chapters, \(problems.count) problems")
        return problems.isEmpty
    }
}
#endif
