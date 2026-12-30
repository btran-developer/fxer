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
            if ["Open In: ", "Open In Agent: ", "Run: "].contains(where: command.title.hasPrefix) { continue }
            let title = (command.title.split(separator: ": ").last.map(String.init) ?? command.title).replacing("…", with: "")
            if command.keys.isEmpty ? !text.localizedCaseInsensitiveContains(title) : !named.contains(command.keys) && !text.contains(command.keys) {
                problems.append("features.md: nothing about \(command.title) \(command.keys)")
            }
        }
        return problems
    }

    // MARK: docs/commands.txt

    /// Every command with its shortcut, also the second one of those that have two, as a line of `docs/commands.txt`.
    private static func listed() -> [String] {
        // Theirs depend on this Mac and on the project.
        let varying: Set = ["Open In", "Open In Agent", "Run"]
        func lines(_ menu: NSMenu, _ path: String) -> [String] {
            menu.items.flatMap { item -> [String] in
                let here = path + " ▸ " + item.title
                if varying.contains(item.title) { return ["- | \(here) ▸ …"] }
                if let submenu = item.submenu { return lines(submenu, here) }
                guard item.identifier == MainMenu.ours, let action = item.action, !usual.contains(item.title), !item.isHidden || item.allowsKeyEquivalentWhenHidden else { return [] }
                // macOS gives Full Screen the globe key, and a shifted bracket is still a bracket.
                let keys = action == #selector(NSWindow.toggleFullScreen(_:)) ? "⌃⌘F" : MenuCommands.keys(of: item).replacing("{", with: "[").replacing("}", with: "]")
                // Folders that somebody added to the sidebar.
                if keys.isEmpty, action == #selector(BrowserWindowController.goToPlace) { return [] }
                return ["\(keys.isEmpty ? "-" : keys) | \(here)"]
            }
        }
        let all = (NSApp.mainMenu?.items ?? []).flatMap { top in top.submenu.map { lines($0, $0.title) } ?? [] }
        // macOS adds a copy of our Full Screen, with our identifier. Nothing else may be there twice: `theListIsThere` would say so.
        return all.enumerated().filter { !$0.element.hasPrefix("⌃⌘F | ") || all.firstIndex(of: $0.element) == $0.offset }.map(\.element)
    }

    /// Compares the menus with the list that `ManualSyncTests` holds against the manual.
    /// - Parameter accepts: writes the list anew. Other words for a command go along, also when only its name changed, and a name that is gone is noted.
    static func list(at file: String, accepts: Bool) -> [String] {
        guard let old = try? String(contentsOfFile: file, encoding: .utf8) else { return ["\(file) can’t be read"] }
        let now = listed()
        guard now.count > 80 else { return ["only \(now.count) commands were found in the menus"] }
        let rows = old.split(separator: "\n").map(String.init).filter { !$0.hasPrefix("#") }
        func command(_ row: String) -> String { row.components(separatedBy: " | ").prefix(2).joined(separator: " | ") }
        func parts(_ row: String) -> (keys: String, path: String, words: String) {
            let all = row.components(separatedBy: " | ")
            return (all[0], all.count > 1 ? all[1] : "", all.count > 2 ? all[2] : "")
        }
        func name(_ path: String) -> String { (path.components(separatedBy: " ▸ ").last ?? "").replacing("…", with: "") }
        let known = rows.filter { !$0.hasPrefix("gone | ") }, before = Set(known.map(command)), paths = Set(now.map { parts($0).path }), names = Set(paths.map(name))
        if accepts {
            func words(_ line: String) -> String {
                let (keys, path, _) = parts(line)
                let same = known.map(parts).first { $0.path == path } ?? known.map(parts).first { $0.keys == keys && keys != "-" && !paths.contains($0.path) }
                return same.map { $0.words.isEmpty ? "" : " | " + $0.words } ?? ""
            }
            let gone = known.map { name(parts($0).path) }.filter { !names.contains($0) } + rows.filter { $0.hasPrefix("gone | ") }.map { parts($0).path }.filter { !names.contains($0) }
            let head = old.split(separator: "\n").filter { $0.hasPrefix("#") }.joined(separator: "\n")
            let commands = now.map { $0 + words($0) }, past = Set(gone).sorted().map { "gone | " + $0 }
            let text = ([head] + commands + past).joined(separator: "\n") + "\n"
            do { try text.write(toFile: file, atomically: true, encoding: .utf8) } catch { return ["\(file) can’t be written: \(error.localizedDescription)"] }
            print("\(file) says what the menus say now. scripts/test.sh names each place in the manual and in the app that doesn’t yet")
            return []
        }
        let wrong = now.filter { !before.contains($0) }.map { "the menus have “\($0)”, and \(file) doesn’t" } + before.subtracting(now).sorted().map { "\(file) has “\($0)”, and the menus don’t" }
        return wrong.isEmpty ? [] : wrong + ["when that is meant: scripts/check-manual.sh --accept, and then mend what scripts/test.sh names"]
    }

    /// Whether the manual stays below everything else in Cmd-K, unless somebody asks a question.
    static func palette(_ manual: Manual) -> [String] {
        let commands = MenuCommands.all(), titles = commands.map(\.title), searched = commands.map(\.searched)
        let folder = NSTemporaryDirectory()
        let with = PaletteSearch(folder: folder, habits: FolderHabits(), index: nil, commands: searched, manual: manual)
        let without = PaletteSearch(folder: folder, habits: FolderHabits(), index: nil, commands: searched)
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

    /// Return pressed before anything is found, as right after the start. Asked as above, and nothing is shown.
    static func returnKey() async -> [String] {
        let palette = Palette(), root = NSTemporaryDirectory() + "none"
        let rename = MenuCommands.Command(item: NSMenuItem(), title: "Rename", menu: "File", keys: "F2", obstacle: "Nothing selected")
        let names = FileIndex(root: root, found: ["src/rename.ts", "src/date.ts"].map { TreeWalker.Found(path: $0, isFolder: false) })
        var opened: [String] = [], problems: [String] = []
        palette.onOpen = { place, _ in opened.append(PathTools.name(of: place.location.path)) }
        palette.onTopic = { opened.append($0.title) }
        palette.onCommand = { opened.append($0.title) }
        func press(_ command: Selector) { _ = palette.control(palette.field, textView: NSTextView(), doCommandBy: command) }
        func type(_ text: String) {
            palette.field.stringValue = text
            palette.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification))
        }
        func expect(_ what: String, _ wanted: [String]) { if opened != wanted { problems.append("⌘K: \(what). It opened \(opened)") } }
        func begin(_ text: String) async {
            palette.readNames(of: root, commands: [rename])
            opened = []
            type(text)
            press(#selector(NSResponder.insertNewline(_:)))
            // Well below the time that Return waits for names.
            try? await Task.sleep(for: Theme.patience / 3)
        }
        func finish() async {
            palette.use(names)
            try? await Task.sleep(for: Theme.patience / 3)
        }
        // The app takes it over a moment after it is read.
        for _ in 0..<50 where ManualLibrary.manual == nil { try? await Task.sleep(for: .milliseconds(20)) }
        for question in ["? undo", " ? undo", "how do I undo"] {
            await begin(question)
            expect("“\(question)” opens its page without waiting", ["Undo and redo"])
        }
        await begin("? xylophone")
        await finish()
        expect("a question without an answer opens nothing", [])
        await begin("rename")
        expect("Return waits for the names of files", [])
        await finish()
        expect("then it opens the best match", ["rename.ts"])
        await begin("rename")
        type("rename-a")
        await finish()
        expect("typing on takes Return back", [])
        await begin("rename")
        press(#selector(NSResponder.moveDown(_:)))
        await finish()
        expect("so does choosing another row", [])
        return problems
    }

    static func report(list file: String, accepts: Bool) async -> Bool {
        // First, because asking a command whether it can run also changes its title.
        let menus = list(at: file, accepts: accepts), manual = await ManualLibrary.loading.value
        let problems = menus + problems(in: manual) + palette(manual) + (await returnKey()) + (await window(manual))
        problems.forEach { print("FAIL  \($0)") }
        print("\(manual.topics.count) topics in \(manual.chapters.count) chapters, \(problems.count) problems")
        return problems.isEmpty
    }
}
#endif
