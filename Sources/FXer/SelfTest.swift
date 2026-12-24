#if DEBUG || FXER_TOOLS
import AppKit
import FXCore

/// Drives the real window with real key events. Writes only inside the folder it is given.
enum SelfTest {
    private static var failures = 0
    private static var checks = 0

    static func run(in root: String) async -> Bool {
        guard (try? FileManager.default.contentsOfDirectory(atPath: root))?.isEmpty == true else {
            print("the test folder must exist and be empty")
            return false
        }
        let root = PathTools.realPath(root) ?? root
        let files = FileManager.default
        func write(_ name: String) { files.createFile(atPath: root + "/" + name, contents: Data("x".utf8)) }
        for name in ["alpha", "beta", "beta/inner", "doomed", "nothing"] {
            try? files.createDirectory(atPath: root + "/" + name, withIntermediateDirectories: true)
        }
        for i in 1...200 { write("file\(i).txt") }
        write(".secret")
        FileClipboard.shared.pasteboard = NSPasteboard.withUniqueName()

        // A pretend Trash next to the test folder. The real one is never used.
        let bin = (PathTools.parent(of: root) ?? root) + "/trash"
        try? files.createDirectory(atPath: bin, withIntermediateDirectories: true)
        OperationCenter.shared.trash = FolderTrash { _ in bin }

        let browser = AppDelegate.shared.openWindow(at: root)
        NSApp.activate()
        let model = browser.model, table = browser.list.table
        func names() -> [String] { browser.list.selectedItems.map(\.name) }
        func select(_ name: String) {
            if let row = model.items.firstIndex(where: { $0.name == name }) { table.selectRowIndexes([row], byExtendingSelection: false) }
        }

        await check("opens the folder") { model.phase == .ready && model.items.count == 204 }
        guard await check("the window has the keyboard", { browser.window?.isKeyWindow == true }) else {
            print("FXer could not come to the front, so key events cannot be tested")
            return false
        }
        await check("folders first, natural order") {
            model.items.prefix(6).map(\.name) == ["alpha", "beta", "doomed", "nothing", "file1.txt", "file2.txt"]
        }

        await check("Tab leads from the list to the sidebar and back") {
            var view = table.nextValidKeyView, seen = 0
            while let next = view, next !== table, next !== browser.sidebar.table, seen < 50 { view = next.nextValidKeyView; seen += 1 }
            return view === browser.sidebar.table
        }
        await press("b")
        await check("typing selects") { names() == ["beta"] }
        await press("\r")
        await check("Return opens a folder") { model.path == root + "/beta" && model.items.map(\.name) == ["inner"] }
        await press(up, .command)
        await check("Cmd-Up goes up and selects where we were") { model.path == root && names() == ["beta"] }
        await press(down, .command)
        await check("Cmd-Down opens") { model.path == root + "/beta" && model.phase == .ready }
        await press("[", .command)
        await check("Cmd-[ goes back") { model.path == root && model.phase == .ready }
        await press("]", .command)
        await check("Cmd-] goes forward") { model.path == root + "/beta" && model.phase == .ready }
        await press("[", .command)
        await check("back restores the selection") { model.path == root && names() == ["beta"] }
        await press("o", .command)
        await check("Cmd-O opens") { model.path == root + "/beta" && model.phase == .ready }
        await press("[", .command)
        await check("back again") { model.path == root && model.phase == .ready }

        await press(".", [.command, .shift])
        await check("Cmd-Shift-. shows hidden files") { model.items.contains { $0.name == ".secret" } }
        await press(".", [.command, .shift])
        await check("and hides them again") { !model.items.contains { $0.name == ".secret" } }

        select("beta")
        await press("c", [.command, .shift])
        await check("Cmd-Shift-C copies the path") { FileClipboard.shared.pasteboard.string(forType: .string) == root + "/beta" }

        // Live updates, scrolled to the middle with something selected.
        select("file100.txt")
        table.scrollRowToVisible(table.selectedRow)
        try? await Task.sleep(for: .milliseconds(200))
        func offsetOfSelection() -> CGFloat {
            table.rect(ofRow: max(0, table.selectedRow)).minY - (table.enclosingScrollView?.contentView.bounds.minY ?? 0)
        }
        let before = offsetOfSelection()
        write("aaa-new.txt")
        await check("a new file appears by itself") { model.items.contains { $0.name == "aaa-new.txt" } }
        await check("the selection survives") { names() == ["file100.txt"] }
        await check("the rows do not jump") { abs(offsetOfSelection() - before) < 1 }
        try? files.removeItem(atPath: root + "/aaa-new.txt")
        await check("a deleted file disappears") { !model.items.contains { $0.name == "aaa-new.txt" } }

        browser.list.sort(by: .size)
        await check("sorting by another column") { model.order == ItemOrder(.size, ascending: false) }
        browser.list.sort(by: .name)
        await check("and back to name") { model.order == ItemOrder() && model.items.first?.name == "alpha" }

        select("file1.txt")
        await press(" ")
        await check("Space opens the preview") { browser.previewPanel.isVisible && browser.previewPanel.preview.title.stringValue == "file1.txt" }
        await check("which shows the text") { browser.previewPanel.preview.code.text.string == "x" }
        await press(down)
        await check("arrow keys move on, and the preview follows") { names() == ["file2.txt"] && browser.previewPanel.preview.title.stringValue == "file2.txt" }
        await press(" ")
        await check("Space closes it, and the list has the keyboard") { !browser.previewPanel.isVisible && browser.window?.isKeyWindow == true }

        await press("g", [.command, .shift])
        await check("Cmd-Shift-G asks for a path") { browser.palette.isVisible && NSApp.keyWindow?.firstResponder is NSTextView }
        type("alpha/../nothing")
        await press("\r")
        await check("and goes there") { !browser.palette.isVisible && model.path == root + "/nothing" && model.phase == .ready }

        model.open(root + "/doomed")
        await check("opens the folder to delete") { model.phase == .ready && model.path.hasSuffix("doomed") }
        try? files.removeItem(atPath: root + "/doomed")
        await check("a deleted folder says so") { model.phase == .failed(.notFound) }
        model.open(root)

        let windows = NSApp.windows.count { $0.windowController is BrowserWindowController }
        await press("t", .command)
        await check("Cmd-T adds a tab here") {
            browser.window?.tabbedWindows?.count == 2
                && (NSApp.keyWindow?.windowController as? BrowserWindowController)?.model.path == root
        }
        await press("w", .command)
        await check("Cmd-W closes it") { (browser.window?.tabbedWindows?.count ?? 1) == 1 && browser.window?.isVisible == true }
        await press("n", .command)
        await check("Cmd-N opens a separate window") {
            NSApp.windows.count { $0.windowController is BrowserWindowController && $0.isVisible } == windows + 1
                && (browser.window?.tabbedWindows?.count ?? 1) == 1
        }

        browser.window?.makeKeyAndOrderFront(nil)
        await operations(browser, root, bin)
        await flow(browser, root)
        await projects(browser, root)

        print("\(checks - failures) of \(checks) checks passed")
        return failures == 0
    }

    // MARK: Changing files

    private static func operations(_ browser: BrowserWindowController, _ root: String, _ bin: String) async {
        let files = FileManager.default, model = browser.model, table = browser.list.table, center = OperationCenter.shared
        let work = root + "/work"
        func write(_ path: String, _ text: String) {
            try? files.createDirectory(atPath: PathTools.parent(of: work + "/" + path)!, withIntermediateDirectories: true)
            files.createFile(atPath: work + "/" + path, contents: Data(text.utf8))
        }
        func read(_ path: String) -> String? { files.contents(atPath: work + "/" + path).map { String(decoding: $0, as: UTF8.self) } }
        func has(_ path: String) -> Bool { files.fileExists(atPath: work + "/" + path) }
        func selected() -> [String] { browser.list.selectedItems.map(\.name) }
        func select(_ names: String...) async {
            let found = await check("sees \(names.joined(separator: ", "))", quiet: true) { names.allSatisfy { name in model.items.contains { $0.name == name } } }
            guard found else { return }
            // The table learns of new rows in the same step as the model.
            table.selectRowIndexes(IndexSet(model.items.indices.filter { names.contains(model.items[$0].name) }), byExtendingSelection: false)
        }
        func go(_ path: String) async {
            model.open(path)
            _ = await check("goes to \(PathTools.name(of: path))", quiet: true) { model.path == path && model.phase == .ready }
        }
        func isEditing() -> Bool { browser.window?.firstResponder is NSTextView }
        func undoTitle() -> String? {
            NSApp.mainMenu?.items.first { $0.submenu?.title == "Edit" }?.submenu?.update()
            return NSApp.mainMenu?.items.first { $0.submenu?.title == "Edit" }?.submenu?.items.first?.title
        }

        write("one.txt", "1")
        write("two.txt", "2")
        write("target/inside", "i")
        await go(work)

        await select("one.txt")
        await press("c", .command)
        await press("v", .command)
        await check("Cmd-C, Cmd-V here makes a copy and selects it") { read("one copy.txt") == "1" && selected() == ["one copy.txt"] }
        await check("the menu names it") { undoTitle() == "Undo Copy of “one.txt”" }
        await press("z", .command)
        await check("Cmd-Z takes it back") { !has("one copy.txt") && read("one.txt") == "1" }
        await press("z", [.command, .shift])
        await check("Shift-Cmd-Z does it again") { read("one copy.txt") == "1" }

        await select("one copy.txt", "two.txt")
        await press("x", .command)
        await check("Cmd-X dims, and moves nothing yet") { FileClipboard.shared.isCut(work + "/two.txt") && has("two.txt") }
        await press("\u{1b}")
        await check("Escape cancels the cut") { !FileClipboard.shared.isCut && !FileClipboard.shared.hasFiles && has("two.txt") }
        await press("x", .command)
        await go(work + "/target")
        await press("v", .command)
        await check("Cmd-V moves what was cut") { read("target/two.txt") == "2" && has("target/one copy.txt") && !has("two.txt") && !has("one copy.txt") }
        await check("and the cut is over") { !FileClipboard.shared.isCut && !FileClipboard.shared.hasFiles }
        await press("z", .command)
        await check("undo moves them back") { read("two.txt") == "2" && !has("target/two.txt") }

        await go(work)
        await select("two.txt")
        await press("c", .command)
        await go(work + "/target")
        await press("v", [.command, .option])
        await check("Opt-Cmd-V moves what was copied") { read("target/two.txt") == "2" && !has("two.txt") }
        await press("z", .command)
        await check("undone") { has("two.txt") }

        await go(work)
        await select("one.txt")
        await press("d", .command)
        await check("Cmd-D duplicates") { has("one copy 2.txt") }
        await select("one copy 2.txt")
        await press("\u{8}", .command)
        await check("Cmd-Delete moves to the Trash") { !has("one copy 2.txt") && files.fileExists(atPath: bin + "/one copy 2.txt") }
        await press("z", .command)
        await check("and undo brings it back") { read("one copy 2.txt") == "1" }

        // Renaming.
        await select("two.txt")
        await press("F2")
        await check("F2 edits the name without the extension") {
            isEditing() && (browser.window?.firstResponder as? NSTextView)?.selectedRange().length == 3
        }
        type("zwei")
        await press("\r")
        await check("Return renames") { read("zwei.txt") == "2" && !has("two.txt") && selected() == ["zwei.txt"] && !isEditing() }
        await press("F2")
        await check("editing again") { isEditing() }
        type("never")
        await press("\u{1b}")
        await check("Escape keeps the old name") { !isEditing() && has("zwei.txt") && !has("never.txt") }
        await press("F2")
        await check("and again") { isEditing() }
        await press("\u{8}", .command)
        await check("Cmd-Delete while typing leaves the file alone") { has("zwei.txt") && isEditing() }
        write("meanwhile.txt", "m")
        try? await Task.sleep(for: .milliseconds(700))
        await check("live updates do not interrupt typing") { isEditing() }
        await press("\u{1b}")
        await check("and catch up afterwards") { model.items.contains { $0.name == "meanwhile.txt" } && table.numberOfRows == model.items.count }
        var problems: [String] = []
        center.scriptedReport = { problems.append($0) }
        await select("zwei.txt")
        await press("F2")
        await check("once more") { isEditing() }
        (browser.window?.firstResponder as? NSTextView)?.selectAll(nil)
        type("one.txt")
        await press("\r")
        await check("a taken name is refused") { problems.count == 1 && read("one.txt") == "1" && read("zwei.txt") == "2" }

        Settings.returnRenames = true
        await select("zwei.txt")
        await press("\r")
        await check("Return renames when set so") { isEditing() }
        await press("\u{1b}")
        Settings.returnRenames = false

        await press("n", [.command, .shift])
        await check("Shift-Cmd-N makes a folder and asks its name") { has("untitled folder") && isEditing() }
        type("fresh")
        await press("\r")
        await check("which it gets") { has("fresh") && !has("untitled folder") }

        await press("n", [.command, .option])
        await check("Opt-Cmd-N asks for a path") { NSApp.keyWindow?.sheetParent === browser.window && NSApp.keyWindow?.firstResponder is NSTextView }
        type("../escape.txt")
        await press("\r")
        try? await Task.sleep(for: .milliseconds(300))
        await check("refuses to leave the folder") { browser.window?.attachedSheet != nil && !files.fileExists(atPath: root + "/escape.txt") }
        (NSApp.keyWindow?.firstResponder as? NSTextView)?.selectAll(nil)
        type("src/utils/date.ts")
        await press("\r")
        await check("and makes the missing folders") { read("src/utils/date.ts") == "" && browser.window?.attachedSheet == nil && selected() == ["src"] }
        await check("the window has the keyboard back") { browser.window?.isKeyWindow == true }

        // Conflicts.
        write("target/one.txt", "existing")
        var asked = 0
        func paste(_ resolution: Resolution) async {
            center.scriptedAnswer = { _ in asked += 1; return Decision(resolution) }
            await go(work)
            await select("one.txt")
            await press("c", .command)
            await go(work + "/target")
            await press("v", .command)
        }
        await paste(.skip)
        await check("a conflict asks, and Skip changes nothing") { asked == 1 && center.active.isEmpty && read("target/one.txt") == "existing" }
        await paste(.keepBoth)
        await check("Keep Both keeps both") { read("target/one.txt") == "existing" && read("target/one 2.txt") == "1" }
        await paste(.replace)
        await check("Replace sends the old one to the Trash") {
            read("target/one.txt") == "1" && files.contents(atPath: bin + "/one.txt") == Data("existing".utf8)
        }
        await press("z", .command)
        await check("and undo restores it") { read("target/one.txt") == "existing" }

        // Undo refuses when the file is no longer what FXer made.
        await go(work)
        await select("one.txt")
        await press("d", .command)
        await check("one more copy") { center.active.isEmpty && selected().first?.hasPrefix("one copy") == true }
        let copy = selected().first ?? ""
        write(copy, "precious edits")
        problems = []
        await press("z", .command)
        await check("undo refuses to throw away edits") { problems.count == 1 && read(copy) == "precious edits" }

        // Drag and drop, with a stand-in for the mouse.
        func drag(_ names: [String], onto name: String?, _ mask: NSDragOperation) async -> NSDragOperation {
            let drag = StandInDrag(paths: names.map { work + "/" + $0 }, mask: mask)
            let row = name.flatMap { name in model.items.firstIndex { $0.name == name } } ?? -1
            var answer = browser.list.tableView(table, validateDrop: drag, proposedRow: row, proposedDropOperation: .on)
            // The disks are looked up in the background, as during a real drag.
            for _ in 0..<5 {
                try? await Task.sleep(for: .milliseconds(40))
                answer = browser.list.tableView(table, validateDrop: drag, proposedRow: row, proposedDropOperation: .on)
            }
            if answer != [] { _ = browser.list.tableView(table, acceptDrop: drag, row: row, dropOperation: .on) }
            return answer
        }
        let everything: NSDragOperation = [.copy, .move, .link, .generic]
        _ = await drag(["zwei.txt"], onto: "fresh", everything)
        await check("dropping on a folder moves on the same disk") { read("fresh/zwei.txt") == "2" && !has("zwei.txt") }
        _ = await drag(["one.txt"], onto: "fresh", .copy)
        await check("with Option it copies") { read("fresh/one.txt") == "1" && has("one.txt") }
        let nowhere = await drag(["one.txt"], onto: nil, everything)
        await check("dropping where it already is does nothing") { nowhere == [] }
        let inside = await drag(["fresh"], onto: "fresh", everything)
        await check("a folder can’t be dropped on itself") { inside == [] && has("fresh/one.txt") }
        let hover = StandInDrag(paths: [work + "/one.txt"], mask: everything)
        if let row = model.items.firstIndex(where: { $0.name == "target" }) {
            _ = browser.list.tableView(table, validateDrop: hover, proposedRow: row, proposedDropOperation: .on)
        }
        await check("hovering over a folder opens it") { model.path == work + "/target" }

        // The same onto the sidebar.
        await go(work)
        let sidebar = browser.sidebar
        SidebarViewController.fixedRows = [.header("Favourites"), .place(name: "Fresh", symbol: "folder", path: work + "/fresh")]
        sidebar.reload()
        func dropOnPlace(_ name: String, _ mask: NSDragOperation, row: Int = 1) async -> NSDragOperation {
            let drag = StandInDrag(paths: [work + "/" + name], mask: mask)
            var answer = NSDragOperation()
            for _ in 0..<5 {
                answer = sidebar.tableView(sidebar.table, validateDrop: drag, proposedRow: row, proposedDropOperation: .on)
                try? await Task.sleep(for: .milliseconds(40))
            }
            if answer != [] { _ = sidebar.tableView(sidebar.table, acceptDrop: drag, row: row, dropOperation: .on) }
            return answer
        }
        write("side.txt", "s")
        _ = await dropOnPlace("side.txt", everything)
        await check("dropping on a sidebar folder moves") { read("fresh/side.txt") == "s" && !has("side.txt") && center.active.isEmpty }
        await press("z", .command)
        await check("and Cmd-Z brings it back") { has("side.txt") && !has("fresh/side.txt") && center.active.isEmpty }
        write("fresh/side.txt", "older")
        center.scriptedAnswer = { _ in Decision(.keepBoth) }
        _ = await dropOnPlace("side.txt", .copy)
        await check("with Option it copies, and conflicts ask") { read("fresh/side.txt") == "older" && read("fresh/side 2.txt") == "s" && has("side.txt") }
        let onHeader = await dropOnPlace("side.txt", everything, row: 0)
        await check("a heading takes no drops") { onHeader == [] }

        await check("nothing half-finished is left") {
            !(files.subpaths(atPath: root) ?? []).contains { $0.contains(".fxer-partial") } && center.active.isEmpty
        }
        center.scriptedAnswer = nil
        center.scriptedReport = nil
    }

    // MARK: Palette, filter, Copy As, Open In

    private static func flow(_ browser: BrowserWindowController, _ root: String) async {
        let files = FileManager.default, model = browser.model, table = browser.list.table, palette = browser.palette, bar = browser.list.filterBar
        let project = root + "/project"
        for folder in [".git", "src/utils", "node_modules/date", "it's here"] {
            try? files.createDirectory(atPath: project + "/" + folder, withIntermediateDirectories: true)
        }
        for file in ["src/main.ts", "src/utils/date.ts", "src/utils/dates.test.ts", "node_modules/date/date.js", "date.md", "readme.md"] {
            files.createFile(atPath: project + "/" + file, contents: Data("x".utf8))
        }
        var plans: [LaunchPlan] = []
        Launcher.shared.scripted = { plans.append($0) }
        func entries() -> [Palette.Entry] { palette.rows.compactMap { if case .entry(let entry) = $0 { entry } else { nil } } }
        func headers() -> [String] { palette.rows.compactMap { if case .header(let title) = $0 { title } else { nil } } }
        func selected() -> [String] { browser.list.selectedItems.map(\.name) }
        func copied() -> String? { FileClipboard.shared.pasteboard.string(forType: .string) }
        func focused(_ view: NSView) -> Bool { browser.window?.isKeyWindow == true && browser.window?.firstResponder === view }

        model.open(project)
        await check("opens a project") { model.path == project && model.phase == .ready }
        table.deselectAll(nil)
        browser.window?.makeFirstResponder(table)

        await press("k", .command)
        await check("Cmd-K opens with places and commands") {
            palette.isVisible && headers() == ["Recent and Frequent", "Commands"] && entries().contains { $0.title == "New Tab" && $0.trailing == "⌘T" }
        }
        await check("what can't run is dimmed and says why") {
            entries().contains { $0.title == "Rename" && !$0.isEnabled && $0.detail == "Nothing selected" }
                && entries().contains { $0.title == "Copy As: GitHub Link" && !$0.isEnabled && $0.detail == "Not in a Git repository" }
        }
        await press("\u{1b}")
        await check("Escape closes it and the list has the keyboard") { !palette.isVisible && focused(table) }

        await press("k", .command)
        type("utils")
        await press("\r") // At once, before the rows for it can be there.
        await check("Return right after typing opens the match") { model.path == project + "/src/utils" && !palette.isVisible && focused(table) }
        model.open(project)
        await check("back to the project") { model.path == project && model.phase == .ready }
        await press("k", .command)
        type("date.t")
        await check("finds files of the project, not generated ones") {
            entries().contains { $0.title == "date.ts" && $0.detail == "src/utils" } && !entries().contains { $0.title == "date.js" }
        }
        await press("\r", .command)
        await check("Cmd-Return shows it in its folder") { model.path == project + "/src/utils" && selected() == ["date.ts"] }

        await press("k", .command)
        type("src/main.ts:12:5")
        await press("\r")
        await check("a path with a line opens there in the editor") {
            plans == [.run(executable: "/Applications/Zed.app/Contents/MacOS/cli", arguments: [project + "/src/main.ts:12:5"])]
        }
        await press("k", .command)
        type("\"" + project + "/it's here\"")
        await press("\r")
        await check("a quoted path works") { model.path == project + "/it's here" }
        await press("k", .command)
        type("/no/such/place")
        await check("a wrong path says so") { entries().contains { $0.title == "Nothing there" && !$0.isEnabled } }
        await press("\u{1b}")
        await press("k", .command)
        type("> new folder")
        await press("\r")
        await check("a command runs on the list") { files.fileExists(atPath: project + "/it's here/untitled folder") && browser.window?.firstResponder is NSTextView }
        await press("\u{1b}")

        // Filter.
        model.open(project)
        await check("in the project again") { model.path == project && model.phase == .ready }
        await press("f", .command)
        await check("Cmd-F shows the field") { !bar.isHidden && bar.field.currentEditor() != nil }
        type("DATE")
        await check("it filters as you type, with a count") { model.items.map(\.name) == ["date.md"] && bar.status.stringValue == "1 of 5" && selected() == ["date.md"] }
        bar.subfolders.performClick(nil)
        await check("subfolders too, with where each one is") {
            Set(model.items.map(\.key)) == ["date.md", "src/utils/date.ts", "src/utils/dates.test.ts"] && model.items.contains { $0.location == "src/utils" }
        }
        await check("and says what it skipped") { bar.status.stringValue == "3 matches · Skipped .git, node_modules" }
        files.createFile(atPath: project + "/src/date2.ts", contents: nil)
        await press("k", .command)
        await press("\u{1b}")
        browser.refreshFolder(nil)
        await check("a refresh searches again") { model.items.contains { $0.key == "src/date2.ts" } }
        if let row = model.items.firstIndex(where: { $0.name == "dates.test.ts" }) { table.selectRowIndexes([row], byExtendingSelection: false) }
        await press("d", .command)
        await check("files are changed where they are") { files.fileExists(atPath: project + "/src/utils/dates.test copy.ts") }
        await press("\r", .command)
        await check("Cmd-Return shows a result in its folder") { model.path == project + "/src/utils" && selected() == ["dates.test.ts"] && bar.isHidden }
        await press("f", .command)
        type("nothing like this")
        await check("no match") { model.items.isEmpty && bar.status.stringValue == "0 of 3" }
        await press("\u{1b}")
        await check("Escape clears the filter") { model.items.count == 3 && bar.isHidden && focused(table) }
        await press("d")
        await check("plain typing still selects") { selected() == ["date.ts"] }

        // Copy As and Open In, through the menus.
        func choose(_ menu: String, _ title: String) {
            guard let command = MenuCommands.all().first(where: { $0.title == title && $0.menu == menu }), command.obstacle == nil, let action = command.item.action else { return }
            NSApp.sendAction(action, to: command.item.target, from: command.item)
        }
        choose("Edit", "Copy As: Path in Project")
        await check("copies the path in the project") { copied() == "src/utils/date.ts" }
        choose("Edit", "Copy As: Markdown Link")
        await check("copies a Markdown link") { copied() == "[date.ts](src/utils/date.ts)" }
        choose("Edit", "Copy As: File Name")
        await check("copies the name") { copied() == "date.ts" }
        model.open(project + "/it's here")
        await check("a name with a quote") { model.path.hasSuffix("it's here") && model.phase == .ready }
        table.deselectAll(nil)
        choose("Edit", "Copy As: Path for the Shell")
        await check("copies it safe for the shell") { copied() == "'" + project + "/it'\\''s here'" }

        plans = []
        await press("e", [.command, .shift])
        await check("Shift-Cmd-E opens the editor here") { plans == [.open(paths: [project + "/it's here"], app: "/Applications/Zed.app")] }
        model.open(project, selecting: ["readme.md"])
        await check("a file selected") { selected() == ["readme.md"] }
        await press("t", [.command, .shift])
        await check("Shift-Cmd-T opens the terminal in its folder") { plans.last == .open(paths: [project], app: "/Applications/Ghostty.app") }
        choose("File", "Open In: Terminal")
        await check("or any other one") { plans.last == .open(paths: [project], app: "/Applications/Terminal.app") }

        await press("/", .command)
        await check("Cmd-/ lists the shortcuts of the menus") {
            let rows = ShortcutsView.current().flatMap(\.rows)
            return ShortcutsWindow.window?.isKeyWindow == true && rows.contains { $0.title.hasPrefix("Filter") && $0.keys == "⌘F" }
                && rows.contains { $0.title == "Rename" && $0.keys == "F2" } && rows.contains { $0.title == "Go to Anything…" && $0.keys == "⌘K" }
        }
        await press("/", .command)
        await check("and again closes it") { ShortcutsWindow.window?.isVisible == false && browser.window?.isKeyWindow == true }

        // No two items may share a shortcut.
        let keys = MenuCommands.all().map(\.keys).filter { !$0.isEmpty }
        await check("no shortcut is used twice") { Set(keys).count == keys.count }
        Launcher.shared.scripted = nil
    }

    // MARK: Projects

    private static func projects(_ browser: BrowserWindowController, _ root: String) async {
        let files = FileManager.default, model = browser.model, list = browser.list, table = list.table, bar = list.projectBar
        let base = root + "/repos", app = base + "/app"
        func write(_ path: String, _ text: String) {
            try? files.createDirectory(atPath: PathTools.parent(of: base + "/" + path)!, withIntermediateDirectories: true)
            files.createFile(atPath: base + "/" + path, contents: Data(text.utf8))
        }
        func git(_ arguments: String...) async {
            let process = Process()
            process.executableURL = URL(filePath: Git.executable!)
            process.arguments = ["-C", app, "-c", "user.name=T", "-c", "user.email=t@example.com", "-c", "init.defaultBranch=main", "-c", "commit.gpgsign=false"] + arguments
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            await withCheckedContinuation { continuation in
                process.terminationHandler = { _ in continuation.resume() }
                try? process.run()
            }
        }
        func names() -> [String] { model.items.map(\.name) }
        func selected() -> [String] { list.selectedItems.map(\.name) }
        func shownText() -> String { browser.previewPanel.preview.code.text.string }
        func quietRow() -> Int? { list.rowKeys.firstIndex(of: ListRow.quiet.key) }

        write("app/package.json", #"{"scripts": {"dev": "vite", "a;touch RAN": "x", "-rf": "y"}}"#)
        write("app/yarn.lock", "")
        write("app/src/main.ts", "let a = 1\nlet b = 2\n")
        write("app/src/gone.ts", "old\n")
        write("app/build/kept.txt", "tracked\n")
        write("app/README.md", "# Hello\n\n![pic](https://example.com/x.png) [site](https://example.com) [file](file:///etc/hosts)\n")
        write("app/.gitignore", "node_modules\ndist\n.env\n.DS_Store\n")
        await git("init", "-q")
        await git("add", "-A")
        await git("commit", "-qm", "x")
        write("app/node_modules/p/index.js", String(repeating: "x", count: 200_000))
        write("app/dist/main.js", "x")
        write("app/.env", "A=1")
        write("app/.DS_Store", "x")
        write("plain/build/a.txt", "x")
        write("loose/Cargo.toml", "")
        write("loose/src/main.rs", "fn main() {}")

        // Header.
        model.open(base + "/plain")
        await check("no header in an ordinary folder, nor folding") { model.path == base + "/plain" && model.phase == .ready && bar.isHidden && names() == ["build"] && quietRow() == nil }
        model.open(app)
        await check("a header in a project") {
            !bar.isHidden && bar.name.title == "app" && bar.stack.stringValue == "Node · yarn" && bar.branch.stringValue == "main" && bar.changes.title == "Clean" && !bar.run.isHidden
        }
        model.open(app + "/src")
        await check("deep inside too") { model.path == app + "/src" && model.phase == .ready && !bar.isHidden && bar.name.title == "app" }
        await press(up, [.command, .shift])
        await check("Shift-Cmd-Up goes to its root") { model.path == app && model.phase == .ready }

        // Quiet folders and dotfiles.
        await check("generated folders fold away, a tracked one stays") { model.quiet.map(\.name) == ["dist", "node_modules"] && names().contains("build") && !names().contains("dist") }
        await check("useful dotfiles show, others stay hidden") { names().contains(".env") && names().contains(".gitignore") && !names().contains(".git") && !names().contains(".DS_Store") }
        await check("the ignored one is dimmed") { model.items.first { $0.name == ".env" }.map { model.gitMark(for: $0).isIgnored } == true && model.items.first { $0.name == ".gitignore" }.map { model.gitMark(for: $0).isIgnored } == false }
        await check("the folded row is last") { quietRow() == table.numberOfRows - 1 }
        await check("sizes arrive") { model.quiet.allSatisfy { QuietSizes.shared.size(of: $0.path)?.isFinal == true } && (QuietSizes.shared.size(of: app + "/node_modules")?.bytes ?? 0) > 200_000 }
        browser.window?.makeFirstResponder(table)
        if let row = quietRow() { table.selectRowIndexes([row], byExtendingSelection: false) }
        await press(right)
        await check("the right arrow unfolds it") { table.numberOfRows == names().count + 3 }
        await press(left)
        await check("the left arrow folds it") { table.numberOfRows == names().count + 1 }
        await press("\r")
        await check("Return works too") { table.numberOfRows == names().count + 3 }
        await press("\r")
        AppDelegate.shared.toggleQuietFolders(nil)
        await check("the View menu turns it off") { quietRow() == nil && names().contains("dist") && !names().contains(".env") }
        AppDelegate.shared.toggleQuietFolders(nil)
        await check("and on again") { quietRow() != nil }

        var asked = ""
        browser.scriptedTrash = { asked = $0; return false }
        browser.trashGenerated(nil)
        await check("moving them to the Trash asks first, with sizes") { asked.contains("dist:") && asked.contains("node_modules:") && !asked.contains("tracks") }
        await check("No leaves them") { files.fileExists(atPath: app + "/dist/main.js") }
        await git("add", "-f", "dist/main.js")
        asked = ""
        browser.trashGenerated(nil)
        await check("and warns when git tracks some") { asked.contains("git tracks 1 file") || (asked != "" && model.quiet.map(\.name) == ["node_modules"]) }
        await check("a folder with tracked files unfolds by itself") { model.quiet.map(\.name) == ["node_modules"] && names().contains("dist") }
        await git("rm", "-q", "--cached", "dist/main.js")
        await check("and folds again") { model.quiet.map(\.name) == ["dist", "node_modules"] }
        browser.scriptedTrash = { _ in true }
        browser.trashGenerated(nil)
        await check("Yes moves them") { !files.fileExists(atPath: app + "/dist") && !files.fileExists(atPath: app + "/node_modules") && quietRow() == nil && OperationCenter.shared.active.isEmpty }
        await press("z", .command)
        await check("and Cmd-Z brings them back") { files.fileExists(atPath: app + "/node_modules/p/index.js") && files.fileExists(atPath: app + "/dist/main.js") && quietRow() != nil }

        // Run. Nothing is started: the launcher only writes down what it would do.
        var plans: [LaunchPlan] = []
        Launcher.shared.scripted = { plans.append($0) }
        let items = MainMenu.runItems(for: browser).filter { $0.representedObject is RunCommand }
        await check("Run shows exact commands") { items.map(\.title) == ["yarn run dev", "yarn run 'a;touch RAN'", "yarn run -rf"] && items[0].subtitle == "vite" }
        await check("and refuses names that are options") { items.last?.action == nil && items[1].action != nil }
        await check("nothing runs by itself") { plans.isEmpty }
        if items.count == 3 { browser.runCommand(items[1]) }
        await check("choosing one hands the terminal a script of our own") {
            guard case .open(let paths, let app)? = plans.first, let path = paths.first, let script = files.contents(atPath: path) else { return false }
            let text = String(decoding: script, as: UTF8.self)
            return app == "/Applications/Ghostty.app" && path.hasSuffix("/run.command") && !path.contains("touch") && text.contains("\nyarn run 'a;touch RAN'\n")
        }
        if case .open(let paths, _)? = plans.first, let folder = paths.first.flatMap(PathTools.parent) , folder.contains("fxer-run-") { try? files.removeItem(atPath: folder) }
        let known = Launcher.shared.apps
        Launcher.shared.apps = KnownApp.all.filter { $0.id == "dev.warp.Warp-Stable" }.map { Launcher.App(known: $0, path: "/Applications/Warp.app", executable: nil) }
        plans = []
        if let first = items.first { browser.runCommand(first) }
        await check("a terminal that can't be told gets the folder, and the command is copied") {
            FileClipboard.shared.pasteboard.string(forType: .string) == "yarn run dev" && plans.count == 1
        }
        Launcher.shared.apps = known
        Launcher.shared.scripted = nil

        // Marks, by themselves as files change.
        write("app/src/main.ts", "let a = 1\nlet b = 3\n")
        try? files.removeItem(atPath: app + "/src/gone.ts")
        write("app/new.txt", "fresh\n")
        await check("marks appear by themselves") {
            let marks = Dictionary(uniqueKeysWithValues: model.items.map { ($0.name, model.gitMark(for: $0)) })
            return marks["new.txt"]?.kind == .untracked && marks["src"]?.hasChangesInside == true && marks["README.md"]?.kind == nil && bar.changes.title == "3 changes"
        }

        // What changed.
        func width(_ column: ItemOrder.Column) -> CGFloat { table.tableColumn(withIdentifier: .init(column.rawValue))?.width ?? 0 }
        let widths = (width(.name), width(.modified), width(.size))
        await press("g", .command)
        await check("Cmd-G lists what changed, in groups") {
            model.changes?.isRunning == false && names() == ["gone.ts", "main.ts", "new.txt"] && list.rowKeys.first == "/heading/Not Staged" && !list.changesBar.isHidden
        }
        await check("names get the room of the hidden column, and dates stay in view") {
            width(.name) > widths.0 && width(.modified) == widths.1 && width(.size) == widths.2
                && table.rect(ofColumn: table.column(withIdentifier: .init("size"))).maxX <= table.visibleRect.maxX
        }
        await check("the first is selected, and a deleted file can't be opened or trashed") {
            selected() == ["gone.ts"] && browser.obstacle(to: #selector(BrowserWindowController.openSelection)) == "This file was deleted"
                && browser.obstacle(to: #selector(BrowserWindowController.trashSelection)) != nil
        }
        await press(" ")
        await check("Space shows what was in it") { browser.previewPanel.isVisible && shownText().hasSuffix("old") }
        await press(down)
        await check("and the difference for the next") { selected() == ["main.ts"] && shownText().contains("let b = 2\nlet b = 3") && browser.previewPanel.preview.detail.stringValue.contains("+1  −1") }
        await git("add", "src/main.ts")
        await check("staging elsewhere moves it to its group") { list.rowKeys.contains("/heading/Staged") && model.items.first { $0.name == "main.ts" }?.change?.section == .staged }
        await press("\u{1b}")
        await check("Escape closes the preview first") { !browser.previewPanel.isVisible && model.changes != nil }
        await press("\u{1b}")
        await check("and then goes back to the folder") { model.changes == nil && names().contains("package.json") && list.changesBar.isHidden }
        print("note  column widths before and after: \(widths), \((width(.name), width(.modified), width(.size)))")
        await check("with every column in view again") {
            width(.name) >= 160 && width(.modified) == widths.1 && width(.size) == widths.2
                && table.rect(ofColumn: table.column(withIdentifier: .init("kind"))).maxX <= table.visibleRect.maxX
        }
        await git("add", "-A")
        await git("commit", "-qm", "y")
        await press("g", .command)
        await check("a commit makes it clean") { model.changes?.isRunning == false && model.items.isEmpty && bar.changes.title == "Clean" }
        await press("g", .command)
        await check("Cmd-G goes back") { model.changes == nil }

        // Preview.
        func preview(_ name: String) { list.selectForTest(name) }
        preview("README.md")
        await press(" ")
        await check("Markdown is rendered") {
            guard case .markdown? = browser.previewPanel.preview.content, let text = browser.previewPanel.preview.prose.textStorage else { return false }
            var links: [String] = [], attachments = 0
            text.enumerateAttributes(in: NSRange(location: 0, length: text.length)) { attributes, _, _ in
                if let link = attributes[.link] as? URL { links.append(link.absoluteString) }
                if attributes[.attachment] != nil { attachments += 1 }
            }
            return text.string.hasPrefix("Hello\n") && links == ["https://example.com"] && attachments == 0
        }
        preview("package.json")
        await check("JSON is laid out") { shownText().hasPrefix("{\n  \"scripts\": {") }
        write("app/blob.dat", "\0\0\0")
        await check("a binary file appears") { names().contains("blob.dat") }
        preview("blob.dat")
        await check("and is left to Quick Look") { if case .quickLook? = browser.previewPanel.preview.content { true } else { false } }
        write("app/large.log", String(repeating: "line of text\n", count: 400_000))
        await check("a large file appears") { names().contains("large.log") }
        preview("large.log")
        await check("and is cut, saying so") { browser.previewPanel.preview.detail.stringValue.contains("The first 1 MB of 5.2 MB") }
        await press(" ")
        await press("p", [.command, .shift])
        await check("Shift-Cmd-P shows the preview beside the list") { browser.sidePreview.superview != nil && browser.sidePreview.title.stringValue == "large.log" && browser.sidePreview.frame.width >= 280 }
        await press("p", [.command, .shift])

        // Without git.
        model.open(base + "/loose")
        await check("a project without git") { model.path == base + "/loose" && model.phase == .ready && bar.stack.stringValue == "Rust" && bar.branch.isHidden && bar.changes.title == "Recent files" }
        await press("g", .command)
        await check("lists recently modified files") { model.changes?.scope == .lastHour && Set(names()) == ["Cargo.toml", "main.rs"] && !list.changesBar.scopes.isHidden }
        await press("\u{1b}")

        // Stack marks and rest.
        model.open(base)
        await check("folders with projects are recognised") { StackMarks.shared.known(base + "/app") == "JS" && StackMarks.shared.known(base + "/loose") == "Rs" && StackMarks.shared.known(base + "/plain") == nil }
        model.open(app)
        await check("back in the project") { model.path == app && model.status != nil }
        // A file event can still arrive late. Were reading to cause events, there would be a reading about every half second.
        var count = Repository.readings, history: [Int] = [], calm = 0
        let explained = Repository.reasons.count
        for _ in 0..<16 where calm < 8 {
            try? await Task.sleep(for: .milliseconds(500))
            history.append(Repository.readings - count)
            calm = Repository.readings == count ? calm + 1 : 0
            count = Repository.readings
        }
        print("note  git readings in each half second at rest: \(history), because: \(Repository.reasons.dropFirst(explained).map { $0.replacingOccurrences(of: root, with: "~") })")
        await check("git comes to rest when nothing happens") { calm >= 8 }
        await check("no lock is left") { !files.fileExists(atPath: app + "/.git/index.lock") }

        // No two items may share a shortcut.
        let keys = MenuCommands.all().map(\.keys).filter { !$0.isEmpty }
        await check("no shortcut is used twice, still") { Set(keys).count == keys.count }
    }

    /// Files held over the window, as AppKit would describe them.
    private final class StandInDrag: NSObject, NSDraggingInfo {
        let draggingPasteboard = NSPasteboard.withUniqueName()
        let draggingSourceOperationMask: NSDragOperation
        var draggingFormation = NSDraggingFormation.none
        var animatesToDestination = false
        var numberOfValidItemsForDrop = 1
        let draggingDestinationWindow: NSWindow? = nil
        let draggingLocation = NSPoint.zero
        let draggedImageLocation = NSPoint.zero
        let draggedImage: NSImage? = nil
        let draggingSource: Any? = nil
        let draggingSequenceNumber = 1
        let springLoadingHighlight = NSSpringLoadingHighlight.none

        init(paths: [String], mask: NSDragOperation) {
            draggingSourceOperationMask = mask
            super.init()
            draggingPasteboard.clearContents()
            draggingPasteboard.writeObjects(paths.map { URL(filePath: $0) as NSURL })
        }

        func slideDraggedImage(to screenPoint: NSPoint) {}
        func resetSpringLoading() {}
        func enumerateDraggingItems(
            options: NSDraggingItemEnumerationOptions, for view: NSView?, classes: [AnyClass],
            searchOptions: [NSPasteboard.ReadingOptionKey: Any], using block: @escaping (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void
        ) {}
    }

    // MARK: Helpers

    private static let left = String(UnicodeScalar(NSLeftArrowFunctionKey)!)
    private static let right = String(UnicodeScalar(NSRightArrowFunctionKey)!)
    private static let up = String(UnicodeScalar(NSUpArrowFunctionKey)!)
    private static let down = String(UnicodeScalar(NSDownArrowFunctionKey)!)
    private static let codes: [String: UInt16] = [
        up: 126, down: 125, "\r": 36, " ": 49, "b": 11, "c": 8, "g": 5, "n": 45, "o": 31, "t": 17, "w": 13, "[": 33, "x": 7, "v": 9, "d": 2, "z": 6, "\u{8}": 51, "\u{1b}": 53, "F2": 120, "k": 40, "f": 3, "/": 44, "e": 14, "a": 0, "r": 15, "p": 35, left: 123, right: 124, "]": 30, ".": 47,
    ]

    private static func press(_ key: String, _ modifiers: NSEvent.ModifierFlags = []) async {
        await keyboard()
        // Made from hardware key codes (US layout), so AppKit translates them as it does real typing.
        for isDown in [true, false] {
            guard let code = codes[key], let made = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: isDown) else { continue }
            made.flags = CGEventFlags(rawValue: UInt64((key == "F2" ? modifiers.union(.function) : modifiers).rawValue))
            if let event = NSEvent(cgEvent: made) { NSApp.sendEvent(event) }
        }
    }

    private static func type(_ text: String) {
        (NSApp.keyWindow?.firstResponder as? NSTextView)?.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
    }

    /// Key events sent while another app is in front go nowhere, and every later check would then fail for no fault of
    /// FXer's. So wait for the keyboard, ask for it once, and if someone else keeps it, end the run and say why.
    private static func keyboard() async {
        func isOurs() -> Bool { NSApp.isActive && NSApp.keyWindow != nil }
        guard !isOurs() else { return }
        let begin = ContinuousClock.now
        for tick in 0..<600 {
            if tick == 40 { NSApp.activate() }
            try? await Task.sleep(for: .milliseconds(50))
            if isOurs() {
                print("note  another app had the keyboard for \(Int((ContinuousClock.now - begin) / .milliseconds(1))) ms; waited")
                return
            }
        }
        print("STOPPED after \(checks) checks, \(failures) failed: \(NSWorkspace.shared.frontmostApplication?.localizedName ?? "another app")",
              "took the keyboard and kept it. Run the test again without using the Mac for a minute.")
        exit(2)
    }

    /// Waits up to three seconds for something to become true, not counting time without the keyboard.
    @discardableResult
    private static func check(_ what: String, quiet: Bool = false, _ condition: () -> Bool) async -> Bool {
        if !quiet { checks += 1 }
        for _ in 0..<60 {
            await keyboard()
            if condition() {
                if !quiet { print("ok    \(what)") }
                return true
            }
            try? await Task.sleep(for: .milliseconds(50))
        }
        if quiet { checks += 1 }
        failures += 1
        print("FAIL  \(what)")
        let browser = NSApp.windows.compactMap { $0.windowController as? BrowserWindowController }.first
        print("      key: \(NSApp.keyWindow?.title ?? "-"), focus: \(NSApp.keyWindow?.firstResponder.map { String(describing: Swift.type(of: $0)) } ?? "-"),",
              "sheet: \(browser?.window?.attachedSheet != nil), active: \(OperationCenter.shared.active.map(\.title)),",
              "clipboard: \(FileClipboard.shared.paths.map(PathTools.name)), at: \(browser?.model.path ?? "-"), selected: \(browser?.list.selectedItems.map(\.name) ?? [])")
        return false
    }
}
#endif
