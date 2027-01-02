#if DEBUG || FXER_TOOLS
import AppKit
import FXCore

/// Drives the real window with real key events. Writes only inside the folder it is given.
enum SelfTest {
    private static var failures = 0
    private static var checks = 0

    /// The checks that need no window on the screen: what came with 0.6.0. For when the Mac is locked or in use.
    private(set) static var isHidden = false

    private static func runHidden(_ root: String) async -> Bool {
        // Nothing slides while the Mac is locked or its display is off, and whoever waits for the end of a slide waits for ever.
        if let why = darkness {
            Motion.isStill = true
            print("      \(why), so this run is without movement")
        }
        isHidden = true
        NSApp.setActivationPolicy(.prohibited)
        FileClipboard.shared.pasteboard = NSPasteboard.withUniqueName()
        let bin = (PathTools.parent(of: root) ?? root) + "/trash"
        try? FileManager.default.createDirectory(atPath: bin, withIntermediateDirectories: true)
        OperationCenter.shared.trash = FolderTrash { _ in bin }
        Launcher.shared.temporary = PathTools.parent(of: root) ?? root
        let browser = BrowserWindowController(path: root, style: .list)
        // The app doesn't know this window, and tells its own ones.
        OperationCenter.shared.onFilesChanged = { [weak browser] in browser?.filesDidChange() }
        keepTo(PathTools.parent(of: root) ?? root, browser.window)
        browser.window?.setFrame(NSRect(x: 200, y: 200, width: 1100, height: 700), display: true)
        browser.window?.makeFirstResponder(browser.list.table)
        // One part alone, while working on it.
        if CommandLine.arguments.contains("--only-branches") { await branches(browser, root + "/branches") } else if CommandLine.arguments.contains("--only-focus") { await Looking.shared.open(KeptFolders(in: root + "-support")); await focus(browser, root + "/focus") } else if CommandLine.arguments.contains("--only-toolbar") { await toolbars(browser, root) } else if CommandLine.arguments.contains("--only-looks") { await looks(browser, root); await pictures(browser) } else { await newer(browser, root, bin) }
        print("\(checks - failures) of \(checks) checks passed, with a window that was never shown")
        return failures == 0
    }

    /// As in the run that shows its windows, for the clicks in those that it never shows.
    static func asOnScreen(_ act: () -> Void) {
        let before = isHidden
        isHidden = false
        act()
        isHidden = before
    }

    /// The storage view needs no folder and no browser.
    static func storageAlone() async -> Bool {
        isHidden = true
        NSApp.setActivationPolicy(.prohibited)
        await storageView()
        print("\(checks - failures) of \(checks) checks passed")
        return failures == 0
    }

    static func run(in root: String) async -> Bool {
        guard (try? FileManager.default.contentsOfDirectory(atPath: root))?.isEmpty == true else {
            print("the test folder must exist and be empty")
            return false
        }
        let root = PathTools.realPath(root) ?? root
        let files = FileManager.default
        func write(_ name: String) { files.createFile(atPath: root + "/" + name, contents: Data("x".utf8)) }
        if CommandLine.arguments.contains("--without-keyboard") { return await runHidden(root) }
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
        Launcher.shared.temporary = PathTools.parent(of: root) ?? root

        let browser = AppDelegate.shared.openWindow(at: root)
        keepTo(PathTools.parent(of: root) ?? root, browser.window)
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
        // It shows the real home, where no key of a check may arrive. `flow` needs a second one, and closes it.
        others(browser).forEach { $0.model.open(root) }
        _ = await check("(the other window shows the checks’ folder)", quiet: true) { !others(browser).isEmpty && others(browser).allSatisfy { $0.model.path == root && $0.model.phase == .ready } }

        browser.window?.makeKeyAndOrderFront(nil)
        await operations(browser, root, bin)
        await flow(browser, root)
        await projects(browser, root)
        await columns(browser, root)
        await handson(browser, root)
        await daily(browser, root)
        await manual(browser)
        await newer(browser, root, bin)
        // The sky has a step of its own, which needs no screen: sky-check.sh.

        print("\(checks - failures) of \(checks) checks passed")
        return failures == 0
    }

    /// Closed ones can stay in the app's list for a while.
    private static func others(_ browser: BrowserWindowController) -> [BrowserWindowController] {
        NSApp.windows.compactMap { $0.windowController as? BrowserWindowController }.filter { $0 !== browser && $0.window?.isVisible == true }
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
            var answer = browser.list.tables.tableView(table, validateDrop: drag, proposedRow: row, proposedDropOperation: .on)
            // The disks are looked up in the background, as during a real drag.
            for _ in 0..<5 {
                try? await Task.sleep(for: .milliseconds(40))
                answer = browser.list.tables.tableView(table, validateDrop: drag, proposedRow: row, proposedDropOperation: .on)
            }
            if answer != [] { _ = browser.list.tables.tableView(table, acceptDrop: drag, row: row, dropOperation: .on) }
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
            _ = browser.list.tables.tableView(table, validateDrop: hover, proposedRow: row, proposedDropOperation: .on)
        }
        await check("hovering over a folder opens it") { model.path == work + "/target" }

        // The same onto the sidebar.
        await go(work)
        let sidebar = browser.sidebar
        Settings.favourites = [work + "/fresh"]
        sidebar.reload()
        await check("the sidebar shows the person's own places") { sidebar.rows.prefix(2) == [.header("Favourites"), .place(name: "fresh", symbol: Theme.Icon.folder, path: work + "/fresh")] }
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

    // MARK: Manual

    private static func manual(_ browser: BrowserWindowController) async {
        let manual = await ManualLibrary.loading.value
        await check("the manual fits the app") { ManualCheck.problems(in: manual).isEmpty }
        for problem in ManualCheck.problems(in: manual) { print("note  \(problem)") }
        await check("Cmd-K finds the same first as without the manual") { ManualCheck.palette(manual).isEmpty }
        let palette = browser.palette
        func first() -> String? { palette.rows.lazy.compactMap { if case .entry(let entry) = $0, entry.isEnabled { entry.title } else { nil } }.first }
        browser.window?.makeKeyAndOrderFront(nil)
        browser.window?.makeFirstResponder(browser.list.table)
        await press("k", .command)
        type("new folder")
        await check("New Folder comes first in Cmd-K") { palette.isVisible && first() == "New Folder" }
        await press("\u{1b}")
        await press("k", .command)
        type("how do I undo")
        await check("a question is answered by the manual") { first() == "Undo and redo" }
        await press("\r")
        await check("Return opens the manual there") {
            ManualWindowController.shared?.window?.isKeyWindow == true && ManualWindowController.shared?.here.last == "Undo and redo"
        }
        guard let shown = ManualWindowController.shared else { return }
        let start = shown.here
        await press("f", .command)
        await check("Cmd-F goes to the search") { shown.field.currentEditor() != nil }
        type("rename")
        await check("it searches while you type") { shown.listed.first == "Rename" }
        await press(down)
        await check("Down opens the first result and the search keeps the keyboard") { shown.here.last == "Rename" && shown.field.currentEditor() != nil }
        let second = shown.listed.dropFirst().first
        await press(down)
        await check("Down again opens the next") { shown.here.last == second }
        await press(up)
        await check("Up goes back to it") { shown.here.last == "Rename" }
        await press("\u{1b}")
        await check("Escape empties the search") { shown.field.stringValue.isEmpty && shown.window?.isVisible == true }
        for _ in 0..<3 { await press("[", .command) }
        await check("Cmd-[ goes back to where it began") { shown.here == start }
        await press("]", .command)
        await check("Cmd-] goes forward") { shown.here.last == "Rename" }
        audit("the manual", shown.window)
        await press("\u{1b}")
        await check("Escape closes the manual, and the files have the keyboard") { shown.window?.isVisible == false && browser.window?.isKeyWindow == true }

        // Through the queue, where macOS would take keys that it wants for itself.
        guard !isHidden else { return }
        var opened: [String] = []
        let watch = NotificationCenter.default.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: nil) { note in
            nonisolated(unsafe) let object = note.object
            MainActor.assumeIsolated {
                guard let menu = object as? NSMenu else { return }
                opened.append(menu.title)
            }
        }
        await press("/", [.command, .option], queued: true)
        for _ in 0..<40 where opened.isEmpty && shown.window?.isKeyWindow != true { try? await Task.sleep(for: .milliseconds(50)) }
        print("note  after Opt-Cmd-/: menus \(opened), key window \(NSApp.keyWindow?.title ?? "none"), windows \(NSApp.windows.filter(\.isVisible).map { "\(Swift.type(of: $0)) \($0.title)" })")
        // An open menu has the keyboard, and the test could not go on.
        if !opened.isEmpty { NSApp.mainMenu?.cancelTrackingWithoutAnimation(); NSApp.helpMenu?.cancelTrackingWithoutAnimation() }
        await check("Opt-Cmd-/ opens the manual") { shown.window?.isKeyWindow == true }
        await check("and no menu") { opened.isEmpty }
        NotificationCenter.default.removeObserver(watch)
        if shown.window?.isKeyWindow == true { await press("\u{1b}") }
        await check("the files have the keyboard again") { shown.window?.isVisible == false && browser.window?.isKeyWindow == true }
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
            palette.isVisible && headers() == ["Recent and Frequent", "Open Tabs", "Commands"] && entries().contains { $0.title == "New Tab" && $0.trailing == "⌘T" }
        }
        await check("what can't run is dimmed and says why") {
            entries().contains { $0.title == "Rename" && !$0.isEnabled && $0.detail == "Nothing selected" }
                && entries().contains { $0.title == "Copy As: GitHub Link" && !$0.isEnabled && $0.detail == "Not in a Git repository" }
        }
        await press("\u{1b}")
        await check("Escape closes it and the list has the keyboard") { !palette.isVisible && focused(table) }
        // It was there for Open Tabs.
        others(browser).forEach { $0.window?.close() }

        // As the first time after the start, when no names are known. A recent folder matches, but badly.
        palette.forgetNames()
        await press("k", .command)
        type("utils")
        await press("\r") // At once, before the rows for it can be there.
        await check("Return right after typing opens the match") { model.path == project + "/src/utils" && !palette.isVisible && focused(table) }
        // The command New Tab fits a little, and is all there is until the many names here are read.
        let crowd = root + "/crowd"
        try? files.createDirectory(atPath: root + "/elsewhere", withIntermediateDirectories: true)
        for folder in 0..<40 {
            try? files.createDirectory(atPath: crowd + "/shelf \(folder)", withIntermediateDirectories: true)
            for file in 0..<100 { files.createFile(atPath: crowd + "/shelf \(folder)/box \(file)", contents: nil) }
        }
        try? files.createDirectory(atPath: crowd + "/shelf 39/newt", withIntermediateDirectories: true)
        for path in [root + "/elsewhere", crowd] {
            model.open(path)
            await check("visits \(PathTools.name(of: path))") { model.path == path && model.phase == .ready }
        }
        await press("k", .command)
        type("newt")
        await press("\r")
        await press(down)
        try? await Task.sleep(for: Theme.patience + .milliseconds(500))
        await check("an arrow key takes a waiting Return back") { palette.isVisible && model.path == crowd }
        await press("\u{1b}")
        // Another folder and back, so that the names are read anew.
        for path in [root + "/elsewhere", crowd] {
            model.open(path)
            await check("goes to \(PathTools.name(of: path))") { model.path == path && model.phase == .ready }
            await press("k", .command)
            if path != crowd { await press("\u{1b}") }
        }
        type("newt")
        await press("\r")
        await check("Return at once waits for the names, and opens the best match") { model.path == crowd + "/shelf 39/newt" && !palette.isVisible }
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
        await check("a quoted path works") { model.path == project + "/it's here" && model.phase == .ready }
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
        await check("or any other one") { plans.last == .open(paths: [project], app: "/System/Applications/Utilities/Terminal.app") }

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
        let files = FileManager.default, model = browser.model, list = browser.list, table = list.table, bar = list.projectBar, header = browser.scene.name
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
            !bar.isHidden && header.words.said == "app ⌄" && model.project?.madeWith == "Node · yarn" && bar.branch.stringValue == "main" && bar.changes.title == "All clean" && !bar.run.isHidden
        }
        model.open(app + "/src")
        await check("deep inside too") { model.path == app + "/src" && model.phase == .ready && !bar.isHidden && header.words.said == "app / src ⌄" }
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
        await check("and the difference for the next") { selected() == ["main.ts"] && shownText().contains("let b = 2\nlet b = 3") && browser.previewPanel.preview.heading.facts.contains("+1  −1") }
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
        await check("a commit makes it clean") { model.changes?.isRunning == false && model.items.isEmpty && bar.changes.title == "All clean" }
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
        await check("and is cut, saying so") { { (notice: CutNotice) in !notice.isHidden && notice.frame.height > 30 && notice.label.stringValue == "Only the first 1 MB of 5.2 MB is shown" && notice.button.title.hasPrefix("Open in ") }(browser.previewPanel.preview.notice) }
        await press(" ")
        await press("p", [.command, .shift])
        await check("Shift-Cmd-P shows the preview beside the list") { browser.sidePreview.superview != nil && browser.sidePreview.title.stringValue == "large.log" && browser.sidePreview.frame.width >= 280 }
        await press("p", [.command, .shift])

        // Without git.
        model.open(base + "/loose")
        await check("a project without git") { model.path == base + "/loose" && model.phase == .ready && model.project?.madeWith == "Rust" && bar.branch.isHidden && bar.changes.title == "Recent files" }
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

    // MARK: Columns

    private static func columns(_ browser: BrowserWindowController, _ root: String) async {
        let files = FileManager.default, model = browser.model, list = browser.list, view = list.columns
        let base = root + "/columns"
        func write(_ path: String) {
            try? files.createDirectory(atPath: PathTools.parent(of: base + "/" + path)!, withIntermediateDirectories: true)
            files.createFile(atPath: base + "/" + path, contents: Data("text\n".utf8))
        }
        func shown() -> [String] { view.panes.map { PathTools.name(of: $0.path) } }
        func selected() -> [String] { list.selectedItems.map(\.name) }
        func names(_ index: Int) -> [String] { view.panes.indices.contains(index) ? view.panes[index].rows.compactMap(\.item?.name) : [] }
        func hasKeyboard() -> Bool { browser.window?.firstResponder === list.table }
        for path in ["a/one/deep/x.txt", "a/one/y.txt", "a/two.txt", "b/package.json", "b/node_modules/p.js", "b/index.js", "c.txt", "a/a name long enough to need a wider column than the others do.txt"] { write(path) }
        try? files.createDirectory(atPath: base + "/void", withIntermediateDirectories: true)

        // Room for every column. What gives way in a small window is checked later.
        let frame = browser.window?.frame, room = browser.window?.screen?.visibleFrame.width ?? 1430
        guard room >= 1430 else { return print("      columns: LEFT OUT, because this display is \(Int(room)) points wide and they need 1430. Nothing is wrong with FXer.") }
        if let window = browser.window { window.setFrame(NSRect(x: window.screen?.visibleFrame.minX ?? 0, y: window.frame.minY, width: min(1430, window.screen?.visibleFrame.width ?? 1430), height: window.frame.height), display: true) }
        defer { if let frame { browser.window?.setFrame(frame, display: true) } }
        model.open(base, selecting: ["a"])
        await check("a folder for columns") { model.path == base && model.phase == .ready && selected() == ["a"] }
        browser.window?.makeFirstResponder(list.table)
        await press("3", .command)
        await check("Cmd-3 shows columns, with the selected folder's content beside it") {
            !view.isHidden && shown() == ["columns", "a"] && names(1).first == "one" && selected() == ["a"] && hasKeyboard()
        }
        await press(right)
        await check("the right arrow goes in, to the first item") { model.path == base + "/a" && selected() == ["one"] && shown() == ["columns", "a", "one"] && hasKeyboard() }
        await press(right)
        await press(right)
        await check("and on, as fast as you type") { model.path == base + "/a/one/deep" && selected() == ["x.txt"] && model.phase == .ready }
        await check("a file shows its preview at the end") { view.preview is PreviewView && (view.preview as? PreviewView)?.title.stringValue == "x.txt" && (view.preview?.frame.width ?? 0) >= 280 }
        await press(left)
        await check("the left arrow goes back, to the folder it came from") { model.path == base + "/a/one" && selected() == ["deep"] && shown() == ["columns", "a", "one", "deep"] }
        await press(left)
        await press(down)
        await check("down in between") { model.path == base + "/a" && selected() == ["a name long enough to need a wider column than the others do.txt"] && shown() == ["columns", "a"] }
        await check("dividers have a strip of their own") { view.panes.allSatisfy { $0.divider.frame.minX >= $0.scroll.frame.maxX && $0.divider.frame.width >= 8 } }
        await check("a column is as wide as its names, within limits") { view.panes.count == 2 && view.panes[0].frame.width == view.panes[0].fittingWidth && view.panes[0].frame.width < Theme.columnWidths.upperBound && view.panes[1].frame.width == Theme.columnWidths.upperBound }
        if view.panes.count == 2 {
            view.panes[1].divider.onDrag?(-100)
            await check("dragging a divider sets the width") { view.panes[1].frame.width == Theme.columnWidths.upperBound - 100 }
            view.panes[1].divider.onFit?()
            await check("a double click fits it again") { view.panes[1].frame.width == Theme.columnWidths.upperBound }
        }

        // Another column by click, and changes on the disk.
        if let first = view.panes.first, let row = first.rows.firstIndex(where: { $0.item?.name == "b" }) {
            browser.window?.makeFirstResponder(first.table)
            first.table.selectRowIndexes([row], byExtendingSelection: false)
        }
        await check("a click in another column works there") { model.path == base && selected() == ["b"] && shown() == ["columns", "b"] }
        await check("generated folders fold in every column") { view.panes.last?.rows.last?.key == ListRow.quiet.key && !names(1).contains("node_modules") }
        write("b/new.txt")
        await check("changes show in a column beside") { names(1).contains("new.txt") && selected() == ["b"] }
        write("d.txt")
        await check("and in the one in use") { names(0).contains("d.txt") && selected() == ["b"] && shown() == ["columns", "b"] }

        // The same operations.
        await press(right)
        await check("into the project") { model.path == base + "/b" && selected() == ["index.js"] }
        await press("d", .command)
        await check("Cmd-D duplicates in a column") { files.fileExists(atPath: base + "/b/index copy.js") && selected() == ["index copy.js"] }
        await press("F2")
        await check("F2 renames there") { browser.window?.firstResponder is NSTextView }
        type("other")
        await press("\r")
        await check("and it is renamed") { files.fileExists(atPath: base + "/b/other.js") && selected() == ["other.js"] && hasKeyboard() }
        await press("z", .command)
        await check("Cmd-Z takes the name back") { files.fileExists(atPath: base + "/b/index copy.js") && OperationCenter.shared.active.isEmpty }
        await press("z", .command)
        await check("Cmd-Z twice takes both back") { !files.fileExists(atPath: base + "/b/other.js") && !files.fileExists(atPath: base + "/b/index copy.js") && OperationCenter.shared.active.isEmpty }
        let drag = StandInDrag(paths: [base + "/c.txt"], mask: [.copy, .move, .link, .generic]), target = view.panes.first
        if let target, let row = target.rows.firstIndex(where: { $0.item?.name == "a" }) {
            var answer: NSDragOperation = []
            for _ in 0..<5 {
                answer = list.tables.tableView(target.table, validateDrop: drag, proposedRow: row, proposedDropOperation: .on)
                try? await Task.sleep(for: .milliseconds(40))
            }
            if answer != [] { _ = list.tables.tableView(target.table, acceptDrop: drag, row: row, dropOperation: .on) }
        }
        await check("dropping onto another column moves there") { files.fileExists(atPath: base + "/a/c.txt") && !files.fileExists(atPath: base + "/c.txt") && OperationCenter.shared.active.isEmpty }
        await press("f", .command)
        type("new")
        await check("the filter works on the column in use") { names(1) == ["new.txt"] && model.path == base + "/b" }
        await press("\u{1b}")
        await check("and ends") { names(1).count > 1 }
        browser.window?.makeFirstResponder(list.table)
        await press("g", .command)
        await check("changes are a list") { view.isHidden && model.changes != nil }
        await press("g", .command)
        await check("and then the columns are back") { !view.isHidden && model.changes == nil && shown().first == "columns" && list.table.superview != nil }
        await press("[", .command)
        await check("Cmd-[ goes back through columns") { model.path == base && model.phase == .ready }
        model.open(base, selecting: ["void"])
        await press(right)
        await check("an empty folder") { model.path == base + "/void" && model.phase == .ready && hasKeyboard() }
        await press(left)
        await check("can be left again") { model.path == base && selected() == ["void"] }
        await press(left)
        await check("left of the first column is the enclosing folder") { model.path == root && selected() == ["columns"] && shown() == [PathTools.name(of: root), "columns"] }
        model.open(base + "/a/one/deep", selecting: ["x.txt"])
        await check("going deep fills in the way") { shown().suffix(4) == ["columns", "a", "one", "deep"] && view.panes.dropLast().allSatisfy { $0.selectedItems.count == 1 } && selected() == ["x.txt"] }
        await press("2", .command)
        await check("Cmd-2 is a list again, in the same place") { view.isHidden && model.path == base + "/a/one/deep" && selected() == ["x.txt"] && hasKeyboard() && view.panes.isEmpty }
    }

    // MARK: What a person found by hand in 0.5.0

    private static func handson(_ browser: BrowserWindowController, _ root: String) async {
        guard let window = browser.window, let split = browser.scene.children.first as? NSSplitViewController, let screen = window.screen?.visibleFrame else {
            // Never without a word: everything below would be missing, and the run would still look good.
            checks += 1
            failures += 1
            return print("FAIL  the window is not put together as expected, so nothing found by hand was checked")
        }
        let files = FileManager.default, model = browser.model, list = browser.list, base = root + "/hands"
        func write(_ path: String, _ text: String = "x", age: Double = 0) {
            let path = base + "/" + path
            try? files.createDirectory(atPath: PathTools.parent(of: path)!, withIntermediateDirectories: true)
            files.createFile(atPath: path, contents: Data(text.utf8))
            try? files.setAttributes([.modificationDate: Date.now.addingTimeInterval(-age)], ofItemAtPath: path)
        }
        func age(_ path: String, _ age: Double) { try? files.setAttributes([.modificationDate: Date.now.addingTimeInterval(-age)], ofItemAtPath: base + "/" + path) }
        func git(_ folder: String, _ arguments: String...) {
            guard let tool = Git.executable else { return }
            let process = Process()
            process.executableURL = URL(filePath: tool)
            process.arguments = ["-C", base + "/" + folder, "-c", "user.name=T", "-c", "user.email=t@example.com", "-c", "commit.gpgsign=false", "-c", "init.defaultBranch=main"] + arguments
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            try? process.run()
            process.waitUntilExit()
        }
        write("sort/new.txt", age: 10)
        write("sort/old.txt", age: 5_000)
        write("sort/recent folder/x")
        write("sort/ancient folder/x")
        age("sort/recent folder", 60)
        age("sort/ancient folder", 90_000)
        write("one/two/three/four/five/six/seven/code.ts", (1...80).map { "const value\($0) = " + String(repeating: "somethingLong + ", count: 14) + "1" }.joined(separator: "\n"))
        write("both/Cargo.toml")
        write("both/web/package.json", "{}")
        git("both", "init", "-q")
        git("both", "add", ".")
        git("both", "commit", "-qm", "x")
        git("both", "worktree", "add", "-q", base + "/side", "-b", "side")
        write("side/web/extra.txt")

        // Keys, as real ones arrive.
        model.open(base + "/sort")
        await check("a folder to sort") { model.path == base + "/sort" && model.phase == .ready }
        window.makeFirstResponder(list.table)
        for (key, column) in [("2", ItemOrder.Column.modified), ("3", .size), ("4", .kind), ("1", .name)] {
            await press(key, [.command, .control], queued: true)
            await check("Ctrl-Cmd-\(key) sorts by \(column.rawValue)") { model.order.column == column }
        }
        list.sort(by: .modified)
        if model.order.ascending { list.sort(by: .modified) }
        await check("by date, folders and files are mixed: what is newest comes first") { model.order == ItemOrder(.modified, ascending: false) && model.items.map(\.name) == ["new.txt", "recent folder", "old.txt", "ancient folder"] }
        AppDelegate.shared.toggleFoldersFirst(nil)
        await check("Folders First puts them on top again") { model.items.map(\.name) == ["recent folder", "ancient folder", "new.txt", "old.txt"] }
        AppDelegate.shared.toggleFoldersFirst(nil)
        list.sort(by: .name)
        await check("by name they are on top anyway") { model.items.map(\.name) == ["ancient folder", "recent folder", "new.txt", "old.txt"] }
        let side = split.splitViewItems[0]
        for (name, keys) in [("Opt", NSEvent.ModifierFlags.option), ("Ctrl", .control)] {
            await press("s", [.command, keys], queued: true)
            await check("\(name)-Cmd-S hides the sidebar") { side.isCollapsed }
            await press("s", [.command, keys], queued: true)
            await check("and shows it") { !side.isCollapsed }
        }
        // The corner, with the mouse.
        let before = window.frame, start = NSRect(x: screen.minX, y: screen.maxY - 520, width: 900, height: 500), room = screen.width - 910
        for (columns, preview) in [(false, false), (false, true), (true, false), (true, true)] {
            list.setStyle(columns ? .columns : .list)
            if Settings.showsPreview != preview { browser.toggleSidePreview(nil) }
            model.open(base + "/one/two/three/four/five/six/seven", selecting: ["code.ts"])
            window.setFrame(start, display: true)
            try? await Task.sleep(for: .milliseconds(300))
            let begin = window.frame.width
            await dragCorner(of: window, by: room)
            await check("the corner pulls the \(columns ? "columns" : "list")\(preview ? " with a preview" : "") as wide as the screen") { window.frame.width >= begin + room - 3 }
            await dragCorner(of: window, by: -room)
            await check("and back") { window.frame.width <= 902 }
        }
        if Settings.showsPreview { browser.toggleSidePreview(nil) }

        // Columns, deep down.
        list.setStyle(.columns)
        window.setFrame(start, display: true)
        model.open(base)
        await check("the top of a deep folder") { model.path == base && model.phase == .ready && list.columns.panes.contains { $0.path == base } }
        model.open(base + "/one/two/three/four/five/six/seven", selecting: ["code.ts"])
        let view = list.columns, code = list.columnPreview.code
        await check("eight levels fit, as strips, with room for the code") {
            view.panes.count >= 8 && view.panes.contains(where: \.isStrip) && view.showsPreview && view.preview!.frame.width >= 300 && abs(view.preview!.frame.maxX - view.bounds.width) < 1
                && list.columnPreview.title.stringValue == "code.ts" && view.panes.last!.frame.width >= ColumnLayout.narrowest
        }
        func sideways(_ view: NSView) -> [NSScrollView] { ((view as? NSScrollView).map { $0.hasHorizontalScroller && !$0.isHiddenOrHasHiddenAncestor ? [$0] : [] } ?? []) + view.subviews.flatMap(sideways) }
        await check("nothing scrolls sideways") { sideways(view).isEmpty && code.wraps && code.text.frame.width <= code.scroll.contentSize.width + 1 }
        await check("the preview begins at its top") { code.scroll.contentView.bounds.minY == 0 }
        list.columnPreview.wrap.performClick(nil)
        await check("unwrapped, only the code does") { sideways(view) == [code.scroll] && code.text.frame.width > code.scroll.contentSize.width }
        list.columnPreview.wrap.performClick(nil)
        await check("and wrapped again it does not") { sideways(view).isEmpty && code.text.frame.width <= code.scroll.contentSize.width + 1 }
        let strip = view.panes.last(where: \.isStrip)
        let place = strip?.path
        if let strip { _ = strip.strip.accessibilityPerformPress() }
        await check("a strip opens when it is chosen") { place != nil && model.path == place && view.panes.first { $0.path == place }?.isStrip == false }
        model.open(base + "/one/two/three/four/five/six/seven", selecting: ["code.ts"])
        await check("back down") { model.path.hasSuffix("/seven") && view.showsPreview && list.table.window != nil }
        window.makeFirstResponder(list.table)
        await press(left)
        await check("so does the left arrow") { model.path.hasSuffix("/six") && view.panes.first { $0.path.hasSuffix("/six") }?.isStrip == false }
        let wide = view.preview?.frame.width ?? 0
        window.setFrame(NSRect(x: start.minX, y: start.minY, width: min(1500, screen.width), height: 500), display: true)
        model.open(base + "/one/two/three/four/five/six/seven", selecting: ["code.ts"])
        await check("a wider window gives the preview more") { model.path.hasSuffix("/seven") && view.preview!.frame.width > max(300, wide * 0.8) && sideways(view).isEmpty }
        let held = view.preview!.frame.width
        view.panes.last?.divider.onDrag?(60)
        await check("its edge can be moved") { abs(view.preview!.frame.width - (held - 60)) < 2 && Settings.previewShare != nil }
        view.panes.last?.divider.onFit?()
        await check("and a double click puts it back") { Settings.previewShare == nil && abs(view.preview!.frame.width - held) < 2 }
        list.setStyle(.list)

        // Scroll bars.
        model.open(root)
        await check("a long list") { model.path == root && list.table.numberOfRows > 150 }
        let always = UserDefaults.standard.string(forKey: "AppleShowScrollBars") == "Always"
        func bars(_ view: NSView) -> [NSScrollView] { ((view as? NSScrollView).map { [$0] } ?? []) + view.subviews.flatMap(bars) }
        await check("scroll bars only show while scrolling") { bars(window.contentView!).allSatisfy { $0.scrollerStyle == (always ? .legacy : .overlay) } }
        let quiet = list.table.enclosingScrollView as? QuietScrollView
        list.table.scrollRowToVisible(0)
        await check("the edge fades where there is more") { quiet.map { ($0.beyond[.maxY] ?? 0) > 100 && ($0.beyond[.minY] ?? 9) < 1 && $0.strength(at: .maxY) == 1 && $0.strength(at: .minY) == 0 } == true }
        list.table.scrollRowToVisible(list.table.numberOfRows - 1)
        await check("and not at the end") { quiet.map { $0.strength(at: .maxY) == 0 && $0.strength(at: .minY) == 1 } == true }

        // Places in the sidebar.
        let sidebar = browser.sidebar, usual = Settings.favourites
        Settings.favourites = [base + "/one", base + "/both"]
        sidebar.reload()
        func places() -> [String] { sidebar.rows.compactMap { if case .place(let name, _, let path) = $0, path.hasPrefix(base) { name } else { nil } } }
        func choose(_ title: String, at row: Int) {
            let menu = NSMenu()
            sidebar.fill(menu, for: row)
            if let index = menu.items.firstIndex(where: { $0.title == title }) { menu.performActionForItem(at: index) }
        }
        await check("places of one's own") { places() == ["one", "both"] }
        model.open(base, selecting: ["sort"])
        await check("a folder to add") { model.path == base && list.selectedItems.map(\.name) == ["sort"] }
        window.makeFirstResponder(list.table)
        await press("t", [.command, .control], queued: true)
        await check("Ctrl-Cmd-T adds it") { places() == ["one", "both", "sort"] }
        choose("Move Up", at: 3)
        await check("Move Up") { places() == ["one", "sort", "both"] }
        choose("Remove from Sidebar", at: 1)
        await check("Remove from Sidebar") { places() == ["sort", "both"] && files.fileExists(atPath: base + "/one") }
        await press("z", .command)
        await check("Cmd-Z brings it back") { places() == ["one", "sort", "both"] }
        await press("z", [.command, .shift])
        await check("and Shift-Cmd-Z takes it away again") { places() == ["sort", "both"] }
        let drag = StandInDrag(paths: [base + "/side"], mask: .every)
        var answer = NSDragOperation()
        for _ in 0..<5 {
            answer = sidebar.tableView(sidebar.table, validateDrop: drag, proposedRow: 2, proposedDropOperation: .above)
            try? await Task.sleep(for: .milliseconds(40))
        }
        if answer != [] { _ = sidebar.tableView(sidebar.table, acceptDrop: drag, row: 2, dropOperation: .above) }
        await check("a folder dropped between two becomes a place, and stays where it is") { answer == .copy && places() == ["sort", "side", "both"] && files.fileExists(atPath: base + "/side/web") }
        await check("and is in the Go menu") { MenuCommands.all(for: browser).contains { $0.title == "side" && $0.menu == "Go" } }
        Settings.favourites = usual
        Places.forgetSteps()
        NotificationCenter.default.post(name: Places.didChange, object: nil)

        // Tabs.
        AppDelegate.shared.openTab(at: base + "/one", beside: window)
        AppDelegate.shared.openTab(at: base + "/sort", beside: NSApp.mainWindow)
        func front() -> String? { (NSApp.mainWindow?.windowController as? BrowserWindowController)?.model.path }
        await check("three tabs") { window.tabbedWindows?.count == 3 && front() == base + "/sort" && NSApp.keyWindow === NSApp.mainWindow }
        await press("\t", .control, queued: true)
        await check("Ctrl-Tab goes to the next tab, around the end") { front() == base }
        await press("\t", [.control, .shift], queued: true)
        await check("Ctrl-Shift-Tab goes back") { front() == base + "/sort" }
        await press("[", [.command, .shift], queued: true)
        await check("Shift-Cmd-[ goes to the one before") { front() == base + "/one" }
        await press("]", [.command, .shift], queued: true)
        await check("Shift-Cmd-] to the next") { front() == base + "/sort" }
        await press("k", .command)
        if let palette = (NSApp.mainWindow?.windowController as? BrowserWindowController)?.palette {
            func tabs() -> [String] { palette.rows.compactMap { if case .entry(let entry) = $0, case .tab = entry.action { entry.title } else { nil } } }
            await check("Cmd-K lists the other tabs") { palette.isVisible && Set(tabs()).isSuperset(of: ["hands", "one"]) && !tabs().contains("sort") }
            type("one")
            await check("and finds them") { tabs() == ["one"] }
            if let row = palette.rows.firstIndex(where: { if case .entry(let entry) = $0, case .tab = entry.action { true } else { false } }) { palette.table.selectRowIndexes([row], byExtendingSelection: false) }
            await press("\r")
            await check("Return goes there") { front() == base + "/one" && window.tabbedWindows?.count == 3 }
        }
        let shown = NSApp.windowsMenu?.items.filter { !$0.isHidden }.map(\.title) ?? []
        if shown.count(where: { $0 == "Show Next Tab" }) != 1 { print("      Window menu: \(shown)") }
        await check("the Window menu shows both once") { ["Show Next Tab", "Show Previous Tab"].allSatisfy { title in shown.count(where: { $0 == title }) == 1 } }
        for other in window.tabbedWindows ?? [] where other !== window { other.close() }
        window.makeKeyAndOrderFront(nil)
        await check("one tab again") { NSApp.keyWindow === window && (window.tabbedWindows?.count ?? 1) == 1 }

        // Worktrees, and several languages.
        model.open(base)
        await check("the badge knows both languages") { StackMarks.shared.languages(base + "/both") == ["Rs", "JS"] }
        model.open(base + "/side/web")
        let bar = list.projectBar
        await check("a worktree says so") { model.path == base + "/side/web" && !bar.isHidden && browser.scene.name.button.toolTip?.contains("This folder is a worktree") == true && model.repository?.worktrees.map(\.name) == ["both", "side"] }
        let menu = browser.projectMenu(), trees = menu.items.filter { $0.representedObject is Worktree }
        await check("its menu shows all of them, with branch and changes") {
            trees.count == 2 && menu.items.contains { $0.title == "Worktrees" } && trees[1].name == "side" && trees[1].state == .on && trees[0].count == "clean" && trees[1].count == "1 change"
        }
        if let first = trees.first { menu.performActionForItem(at: menu.index(of: first)) }
        await check("and goes to the same folder in another") { model.path == base + "/both/web" && browser.scene.name.button.toolTip?.contains("2 worktrees") == true }

        // Once only: it takes over the screen.
        window.setFrame(before, display: true)
        window.makeFirstResponder(list.table)
        await press("f", [.command, .control], queued: true)
        await check("Ctrl-Cmd-F fills the screen") { window.styleMask.contains(.fullScreen) }
        try? await Task.sleep(for: .seconds(1.2))
        await sidebarButtonInFullScreen(browser)
        await press("f", [.command, .control], queued: true)
        await check("and leaves it") { !window.styleMask.contains(.fullScreen) }
        await check("with the sky in one piece again") { browser.scene.fullScreen.strip == nil && browser.scene.sky.part == nil && window.titlebarAppearsTransparent }
        try? await Task.sleep(for: .seconds(1.2))
        window.setFrame(before, display: true)
        window.makeKeyAndOrderFront(nil)
        await check("the window is as it was") { window.isKeyWindow && abs(window.frame.width - before.width) < 1 }
    }

    private static var dragMoves: [NSEvent] = []

    /// A real drag, through AppKit's own resizing: the button goes down at the corner, moves, and comes up.
    private static func dragCorner(of window: NSWindow, by distance: CGFloat) async {
        await keyboard()
        let from = NSPoint(x: window.frame.maxX - 2, y: window.frame.minY + 2)
        func event(_ type: NSEvent.EventType, _ x: CGFloat, _ number: Int) -> NSEvent? {
            NSEvent.mouseEvent(with: type, location: NSPoint(x: x - window.frame.minX, y: from.y - window.frame.minY), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                               windowNumber: window.windowNumber, context: nil, eventNumber: number, clickCount: 1, pressure: 1)
        }
        let steps = 16
        // Resizing runs the event loop itself, so the moves have to come from a timer. They are made before it starts.
        var moves = (1...steps + 2).compactMap { event(.leftMouseDragged, from.x + distance * min(1, CGFloat($0) / CGFloat(steps)), $0) }
        moves += [event(.leftMouseUp, from.x + distance, steps + 3)].compactMap(\.self)
        dragMoves = moves
        let timer = Timer(timeInterval: 0.02, repeats: true) { _ in
            MainActor.assumeIsolated { if !dragMoves.isEmpty { NSApp.postEvent(dragMoves.removeFirst(), atStart: false) } }
        }
        RunLoop.main.add(timer, forMode: .common)
        RunLoop.main.add(timer, forMode: .eventTracking)
        if let down = event(.leftMouseDown, from.x, 0) { NSApp.postEvent(down, atStart: false) }
        try? await Task.sleep(for: .milliseconds(800))
        timer.invalidate()
    }

    // MARK: Daily use

    private static func daily(_ browser: BrowserWindowController, _ root: String) async {
        let files = FileManager.default, app = AppDelegate.shared, center = OperationCenter.shared, table = browser.list.table
        let base = root + "/daily"
        func write(_ path: String) {
            try? files.createDirectory(atPath: PathTools.parent(of: base + "/" + path)!, withIntermediateDirectories: true)
            files.createFile(atPath: base + "/" + path, contents: Data(path.utf8))
        }
        for path in ["a.txt", "b.txt", "c/d.txt", "c/e.txt", "Tool.app/Contents/Info.plist"] { write(path) }
        func front() -> BrowserWindowController? { NSApp.mainWindow?.windowController as? BrowserWindowController }
        func all() -> [BrowserWindowController] { NSApp.windows.filter(\.isVisible).compactMap { $0.windowController as? BrowserWindowController } }

        // Asked by other apps.
        browser.model.open(base)
        await check("a folder for daily use") { browser.model.path == base && browser.model.phase == .ready }
        app.show([base + "/b.txt"])
        await check("a file asked for by another app is selected, in the tab that shows its folder") { front() === browser && browser.list.selectedItems.map(\.name) == ["b.txt"] }
        app.show([base + "/c/d.txt", base + "/c/e.txt"])
        await check("two in another folder open it in one new tab") { front() !== browser && front()?.model.path == base + "/c" && front()?.list.selectedItems.count == 2 && (browser.window?.tabbedWindows?.count ?? 1) == 2 }
        app.show([base + "/Tool.app"])
        await check("an app is selected, not opened") { front() === browser && browser.list.selectedItems.map(\.name) == ["Tool.app"] }
        app.show([base + "/c"])
        await check("a folder opens") { front()?.model.path == base + "/c" }
        app.show([base + "/gone"])
        await check("nothing happens for what is not there") { front()?.model.path == base + "/c" && (browser.window?.tabbedWindows?.count ?? 1) == 2 }

        // Tabs come back.
        front()?.list.setStyle(.columns)
        await check("columns in one tab only") { front()?.list.style == .columns && browser.list.style == .list }
        Settings.style = .list
        browser.list.selectForTest("a.txt")
        let session = app.session()
        await check("windows and tabs are noted") {
            session.windows.contains { $0.tabs.map(\.path) == [base, base + "/c"] && $0.tabs.map(\.style) == [.list, .columns] && $0.front == 1 && $0.tabs[0].selection == ["a.txt"] }
        }
        front()?.window?.close()
        let known = all()
        try? files.removeItem(atPath: base + "/c")
        await app.reopen(SavedSession(windows: session.windows.filter { $0.tabs.first?.path == base }))
        let new = all().filter { made in !known.contains { $0 === made } }
        await check("and come back, with view and selection, a deleted folder as the nearest one") {
            let tabs = (front()?.window?.tabbedWindows ?? []).compactMap { $0.windowController as? BrowserWindowController }
            return tabs.count == 2 && tabs[0].model.path == base && tabs[0].list.selectedItems.map(\.name) == ["a.txt"] && tabs[1].model.path == base && tabs[1].list.style == .columns && front() === tabs[1]
        }
        for controller in (front()?.window?.tabbedWindows ?? []).compactMap({ $0.windowController as? BrowserWindowController }) + new { controller.window?.close() }
        browser.window?.makeKeyAndOrderFront(nil)
        browser.window?.makeFirstResponder(browser.list.table)
        await check("the first window is in front again") { front() === browser && browser.window?.isKeyWindow == true }

        // Undo after quitting.
        center.store = UndoStore(path: (PathTools.parent(of: root) ?? root) + "/notes/undo.json")
        browser.list.selectForTest("b.txt")
        await press("\u{8}", .command)
        await check("something to undo later") { !files.fileExists(atPath: base + "/b.txt") && center.active.isEmpty }
        center.startOver()
        var asked: [String] = [], answer = false
        center.scriptedConfirmation = { asked.append($0.name); return answer }
        await check("undo is there after quitting") { center.ledger.undo.last?.isEarlier == true && center.ledger.undo.last?.name == "Move of “b.txt” to Trash" }
        await press("z", .command)
        await check("it asks first, and No changes nothing") { asked.count == 1 && !files.fileExists(atPath: base + "/b.txt") && center.ledger.undo.last?.isEarlier == true && !center.isReverting }
        answer = true
        await press("z", .command)
        await check("Yes brings the file back") { files.fileExists(atPath: base + "/b.txt") && center.active.isEmpty }
        await check("what comes after needs no question") { center.ledger.redo.last?.isEarlier == false }
        center.store = nil
        center.scriptedConfirmation = nil

        // Quitting while a question is open.
        write("e/a.txt")
        browser.list.selectForTest("a.txt")
        await press("c", .command)
        browser.model.open(base + "/e")
        await check("a folder with the same name in it") { browser.model.path == base + "/e" && browser.model.phase == .ready }
        await press("v", .command)
        await check("the question is a sheet") { browser.window?.attachedSheet != nil && center.active.count == 1 }
        await app.stopWorking()
        await check("quitting answers it with Cancel, and nothing changed") {
            center.active.isEmpty && browser.window?.attachedSheet == nil && files.contents(atPath: base + "/e/a.txt") == Data("e/a.txt".utf8) && (try? files.contentsOfDirectory(atPath: base + "/e").count) == 1
        }

        // The menu bar: no two items share keys, and each reaches something.
        browser.model.open(root + "/repos/app", selecting: ["README.md"])
        await check("a project for the menus") { browser.model.path == root + "/repos/app" && browser.model.status != nil }
        browser.window?.makeFirstResponder(browser.list.table)
        var keys: [String: [String]] = [:], dead: [String] = []
        func look(_ menu: NSMenu) {
            for item in menu.items {
                if let submenu = item.submenu { look(submenu); continue }
                // AppKit adds a few of its own, some of them twice.
                guard let action = item.action, item.identifier == MainMenu.ours else { continue }
                if NSApp.target(forAction: action, to: item.target, from: item) == nil { dead.append(item.title) }
                if !item.keyEquivalent.isEmpty { keys["\(item.keyEquivalentModifierMask.intersection([.command, .shift, .option, .control]).rawValue) \(item.keyEquivalent.unicodeScalars.map(\.value))", default: []].append(item.title) }
            }
        }
        if let menu = NSApp.mainMenu { look(menu) }
        let clashing = keys.values.filter { $0.count > 1 }
        if !dead.isEmpty || !clashing.isEmpty { print("      dead: \(dead), clashing: \(clashing)") }
        await check("no menu item is dead, and no shortcut is taken twice") { keys.count > 40 && dead.isEmpty && clashing.isEmpty }

        // Motion.
        if Motion.isOn {
            browser.model.open(root)
            await check("a folder with many files") { browser.model.path == root && browser.model.phase == .ready && table.numberOfRows > 200 }
            var moved = 0
            browser.list.sort(by: .modified)
            await check("rows glide to their new places") {
                table.enumerateAvailableRowViews { row, _ in if row.layer?.animationKeys()?.isEmpty == false { moved += 1 } }
                return moved > 3
            }
            var order: [CGFloat] = []
            for row in 0..<3 { if let layer = table.rowView(atRow: row, makeIfNecessary: false)?.layer { order.append(layer.position.y) } }
            await check("in the direction rows are counted") { order.count == 3 && order == order.sorted() && order[0] < order[2] }
            browser.list.sort(by: .name)
        }

        // Settings that reach outside, here in a place of their own.
        let viewer = SystemSetup.viewer, real = CFPreferencesCopyValue("NSFileViewer" as CFString, kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) as? String
        app.showWelcome(nil)
        await check("the welcome screen opens from Help") { WelcomeWindow.window?.isKeyWindow == true }
        await check("the switch works, and not on the Mac's own setting") {
            viewer.turnOn() && viewer.isOn && real == CFPreferencesCopyValue("NSFileViewer" as CFString, kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) as? String
        }
        viewer.turnOff()
        audit("welcome", WelcomeWindow.window)
        await press("\r")
        await check("Return closes it") { WelcomeWindow.window?.isVisible == false }
        await press(",", .command)
        await check("Settings open") { SettingsWindow.window?.isKeyWindow == true }
        audit("settings", SettingsWindow.window)
        await themeKeys(SettingsWindow.window)
        await press("w", .command)
        await check("and close") { SettingsWindow.window?.isVisible == false && browser.window?.isKeyWindow == true }

        // For VoiceOver: whatever can be used has a name.
        browser.model.open(root + "/repos/app", selecting: ["README.md"])
        await check("a project for the audit") { browser.model.path == root + "/repos/app" && browser.model.status != nil }
        browser.showFilter(nil)
        audit("list", browser.window)
        await press("\u{1b}")
        await press("3", .command)
        try? await Task.sleep(for: .milliseconds(400))
        audit("columns", browser.window)
        await press("2", .command)
        await press("k", .command)
        try? await Task.sleep(for: .milliseconds(300))
        audit("palette", browser.palette.contentView.window)
        await press("\u{1b}")
        await check("everything that can be used has a name") { nameless.isEmpty }
        nameless.forEach { print("      no name: \($0)") }
    }

    static var nameless: [String] = []

    static func audit(_ place: String, _ window: NSWindow?) {
        var seen = 0
        func walk(_ element: Any, _ depth: Int) {
            guard depth < 40, let element = element as? any NSAccessibilityProtocol else { return }
            if element.isAccessibilityElement() {
                seen += 1
                let usable: [NSAccessibility.Role] = [.button, .checkBox, .radioButton, .popUpButton, .menuButton, .textField, .link, .image, .splitter, .table, .progressIndicator]
                // VoiceOver has its own words for the window's red, yellow and green buttons.
                let isWindowButton = [.closeButton, .minimizeButton, .zoomButton, .fullScreenButton].contains(element.accessibilitySubrole() ?? .unknown)
                if let role = element.accessibilityRole(), usable.contains(role), !isWindowButton, element.isAccessibilityEnabled() {
                    let words = [element.accessibilityLabel(), element.accessibilityTitle(), element.accessibilityValue() as? String, element.accessibilityHelp(), element.accessibilityPlaceholderValue(),
                                 (element.accessibilityTitleUIElement() as? any NSAccessibilityProtocol).map { _ in "titled" }]
                    if !words.contains(where: { $0?.isEmpty == false }) { nameless.append("\(place): \(role.rawValue) \(Swift.type(of: element)) at \(element.accessibilityFrame())") }
                }
            }
            for child in element.accessibilityChildren() ?? [] { walk(child, depth + 1) }
        }
        if let window { walk(window, 0) }
        checks += 1
        if seen > 5 { print("ok    looked at \(seen) elements of \(place)") } else { failures += 1; print("FAIL  only \(seen) elements in \(place)") }
    }

    /// Files held over the window, as AppKit would describe them.
    final class StandInDrag: NSObject, NSDraggingInfo {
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

    static let left = String(UnicodeScalar(NSLeftArrowFunctionKey)!)
    static let right = String(UnicodeScalar(NSRightArrowFunctionKey)!)
    static let up = String(UnicodeScalar(NSUpArrowFunctionKey)!)
    static let down = String(UnicodeScalar(NSDownArrowFunctionKey)!)
    static let codes: [String: UInt16] = [
        up: 126, down: 125, "\r": 36, " ": 49, "b": 11, "c": 8, "g": 5, "n": 45, "o": 31, "t": 17, "w": 13, "[": 33, "x": 7, "v": 9, "d": 2, "z": 6, "\u{8}": 51, "\u{1b}": 53, "F2": 120, "k": 40, "m": 46, "f": 3, "/": 44, "e": 14, "a": 0, "r": 15, "p": 35, "i": 34, "=": 24, "-": 27, left: 123, right: 124, "]": 30, ".": 47, "2": 19, "3": 20, ",": 43, "s": 1, "1": 18, "4": 21, "\t": 48,
    ]

    /// - Parameter queued: through the app's own queue of events, the way real ones come.
    static func press(_ key: String, _ modifiers: NSEvent.ModifierFlags = [], queued: Bool = false) async {
        if isHidden { return pressHidden(key, modifiers) }
        await keyboard()
        if let objection = objection(to: key, modifiers, in: NSApp.keyWindow) { return onRefusal(objection) }
        // Made from hardware key codes (US layout), so AppKit translates them as it does real typing.
        for isDown in [true, false] {
            guard let code = codes[key], let made = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: isDown) else { continue }
            made.flags = CGEventFlags(rawValue: UInt64((key == "F2" ? modifiers.union(.function) : modifiers).rawValue))
            if let event = NSEvent(cgEvent: made) { queued ? NSApp.postEvent(event, atStart: false) : NSApp.sendEvent(event) }
        }
    }

    /// Shortcuts find their item in the menu bar, which acts on the hidden window as it would on the one in front.
    private static func pressHidden(_ key: String, _ modifiers: NSEvent.ModifierFlags) {
        guard let window = hiddenWindow, let code = codes[key], let made = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: true) else { return }
        made.flags = CGEventFlags(rawValue: UInt64((key == "F2" ? modifiers.union(.function) : modifiers).rawValue))
        guard let event = NSEvent(cgEvent: made) else { return }
        if let objection = objection(to: key, modifiers, in: window) { return onRefusal(objection) }
        if key == "F2" || !modifiers.isDisjoint(with: [.command, .control]), let item = menuItem(for: key, modifiers), let action = item.action {
            let editor = window.firstResponder as? NSTextView
            if editor?.responds(to: action) == true { editor?.tryToPerform(action, with: item); return }
            guard let browser = window.windowController as? BrowserWindowController, !browser.responds(to: action) || browser.validateMenuItem(item) else { return }
            window.firstResponder?.tryToPerform(action, with: item)
        } else if let editor = window.firstResponder as? NSTextView, key == "\r" || key == "\u{1b}" {
            // Without a window in front there is no text input that would turn the key into this.
            editor.doCommand(by: key == "\r" ? #selector(NSResponder.insertNewline(_:)) : #selector(NSResponder.cancelOperation(_:)))
        } else {
            window.sendEvent(event)
        }
    }

    private static var hiddenWindow: NSWindow? { own }

    static func type(_ text: String) {
        ((isHidden ? hiddenWindow : NSApp.keyWindow)?.firstResponder as? NSTextView)?.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
    }

    /// Why nobody could see a window now, as macOS says it. `FXER_PRETEND_DARK` is for trying what follows from it.
    static var darkness: String? {
        if CGDisplayIsAsleep(CGMainDisplayID()) != 0 || ProcessInfo.processInfo.environment["FXER_PRETEND_DARK"] != nil { return "the display is asleep" }
        return (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool == true ? "the Mac is locked" : nil
    }

    /// Nothing is in front then, and every later check on the screen would fail for no fault of FXer's.
    static func stopInTheDark(after checks: Int, failed: Int) {
        guard let why = darkness else { return }
        print("STOPPED after \(checks) checks, \(failed) failed: \(why). Run it again with the Mac awake and unlocked.")
        exit(2)
    }

    /// Key events sent while another app is in front go nowhere, and every later check would then fail for no fault of
    /// FXer's. So wait for the keyboard, ask for it once, and if someone else keeps it, end the run and say why.
    static func keyboard() async {
        if isHidden { return }
        stopInTheDark(after: checks, failed: failures)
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
    static func check(_ what: String, quiet: Bool = false, _ condition: () -> Bool) async -> Bool {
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
              "clipboard: \(FileClipboard.shared.paths.map(PathTools.name)), at: \(browser?.model.path ?? "-"), selected: \(browser?.list.selectedItems.map(\.name) ?? []), palette: \(browser?.palette.isVisible == true ? browser!.palette.rows.prefix(4).map { String(describing: $0).prefix(90) } : [])")
        // Late and never are different faults. Asked only for the first ones, because the others mostly follow from them.
        guard failures <= 3 else { return false }
        let phase = browser.map { "\($0.model.phase), \($0.list.rowKeys.count) rows" } ?? "no window", began = ContinuousClock.now
        while !condition(), ContinuousClock.now - began < .seconds(10) { try? await Task.sleep(for: .milliseconds(50)) }
        print("      after three seconds: \(phase); \(condition() ? "it became true \((ContinuousClock.now - began) / .seconds(1)) s later" : "still not true ten seconds later")")
        return false
    }
}
#endif
