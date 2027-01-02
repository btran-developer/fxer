#if DEBUG || FXER_TOOLS
import AppKit
import FXCore
import Synchronization

/// What came with 0.6.0: archives, icon view, Get Info, the Trash and agents.
extension SelfTest {
    static func newer(_ browser: BrowserWindowController, _ root: String, _ bin: String) async {
        let files = FileManager.default, model = browser.model, list = browser.list, center = OperationCenter.shared
        let work = root + "/newer"
        func write(_ path: String, _ text: String = "x") {
            try? files.createDirectory(atPath: PathTools.parent(of: work + "/" + path)!, withIntermediateDirectories: true)
            files.createFile(atPath: work + "/" + path, contents: Data(text.utf8))
        }
        func read(_ path: String) -> String? { files.contents(atPath: work + "/" + path).map { String(decoding: $0, as: UTF8.self) } }
        func has(_ path: String) -> Bool { files.fileExists(atPath: work + "/" + path) }
        func selected() -> [String] { list.selectedItems.map(\.name) }
        func go(_ path: String) async {
            model.open(path)
            _ = await check("goes to \(PathTools.name(of: path))", quiet: true) { model.path == path && model.phase == .ready }
        }
        func select(_ names: String...) async {
            guard await check("sees \(names.joined(separator: ", "))", quiet: true, { names.allSatisfy { name in list.rowKeys.contains(name) } }) else { return }
            list.table.selectRowIndexes(IndexSet(names.compactMap { list.rowKeys.firstIndex(of: $0) }), byExtendingSelection: false)
        }
        /// Through the menu, as a click would, with its reason for being grey.
        func choose(_ action: Selector) {
            guard browser.obstacle(to: action) == nil else { return }
            browser.perform(action, with: nil)
        }
        func still() -> Bool { center.active.isEmpty }

        await guards(browser, root)
        await storageView()
        await storageInWindow(browser, root, bin)

        // Archives.
        write("ship/hull/keel.txt", "oak")
        write("ship/sail.txt", "white")
        write("notes.txt", "n")
        await go(work)
        await select("ship", "notes.txt")
        choose(#selector(BrowserWindowController.compressSelection))
        await check("Compress makes one archive of the selection and selects it") { still() && selected() == ["Archive.zip"] && has("Archive.zip") }
        await press("z", .command)
        await check("Cmd-Z takes it away, and what went in stays") { !has("Archive.zip") && read("ship/sail.txt") == "white" && read("notes.txt") == "n" }
        await select("ship")
        choose(#selector(BrowserWindowController.compressSelection))
        await check("one folder gives its name") { still() && selected() == ["ship.zip"] }
        await press("d", .command)
        await check("(a second archive)") { still() && has("ship copy.zip") }
        await select("ship.zip")
        await press("o", .command)
        await check("opening an archive extracts it beside itself, next to what is there") { still() && read("ship 2/hull/keel.txt") == "oak" && read("ship/hull/keel.txt") == "oak" && selected() == ["ship 2"] }
        await press("z", .command)
        await check("Cmd-Z takes that away") { still() && !has("ship 2") && has("ship.zip") }
        await select("notes.txt")
        await check("Extract says why it can’t") { browser.obstacle(to: #selector(BrowserWindowController.extractSelection)) != nil }
        write("broken.zip", "not an archive")
        var said: [String] = []
        center.scriptedReport = { said.append($0) }
        await select("broken.zip")
        choose(#selector(BrowserWindowController.extractSelection))
        await check("a broken archive is said to be one, and leaves nothing") { still() && said.count == 1 && !has("broken") && !(files.subpaths(atPath: work) ?? []).contains { $0.contains(".fxer-partial") } }
        center.scriptedReport = nil
        if browser.window?.isVisible == true {
            await select("ship.zip")
            await press(" ")
            await check("the preview of an archive lists what is in it") { browser.previewPanel.isVisible && browser.previewPanel.preview.archive.table.numberOfRows == 4 }
            await press(" ")
        }

        // Icon view.
        for name in ["anchor.txt", "buoy.txt", "compass.txt", "dinghy.txt"] { write("bay/" + name, name) }
        write("bay/cove/shell.txt")
        write("bay/zone/reef.txt")
        write("bay/node_modules/pkg/index.js")
        write("bay/package.json", "{\"name\": \"bay\"}")
        await go(work + "/bay")
        await press("1", .command)
        guard await check("Cmd-1 shows icons, and they have the keyboard", { list.isGridShown && list.hasKeyboard && list.grid.visibleTiles.isEmpty == false }) else { return }
        let grid = list.grid
        await check("folders first, as in the list") { Array(list.rowKeys.prefix(3)) == ["cove", "zone", "anchor.txt"] }
        await select("cove")
        await press(right)
        await check("the right arrow goes to the next") { selected() == ["zone"] && grid.selectionIndexPaths == [[0, 1]] }
        await press(right, .shift)
        await check("Shift takes one more") { selected() == ["zone", "anchor.txt"] }
        await press(left)
        await check("and an arrow alone leaves it") { selected().count == 1 }
        await press("b")
        await check("typing selects") { selected() == ["buoy.txt"] }
        await press("a", .command)
        await check("Cmd-A selects all files") { selected().count == 7 }
        await select("zone")
        await press("\r")
        await check("Return opens a folder, in icons") { model.path == work + "/bay/zone" && model.phase == .ready && list.isGridShown }
        await press("[", .command)
        await check("and back selects it again") { model.path == work + "/bay" && selected() == ["zone"] && list.hasKeyboard }

        // The word that it takes long falls due just as the folder is there. It must not empty the list afterwards.
        let patience = BrowserModel.patience
        var emptied = 0
        for i in 0..<120 {
            BrowserModel.patience = .microseconds(i * 40)
            let name = i % 2 == 0 ? "cove" : "zone"
            model.open(work + "/bay/" + name)
            // Busy in small steps, so that both wait in line for their turn.
            for _ in 0..<12 { await Task.yield(); usleep(1000) }
            for _ in 0..<400 where model.path != work + "/bay/" + name || model.phase != .ready { try? await Task.sleep(for: .milliseconds(5)) }
            try? await Task.sleep(for: .milliseconds(5))
            if list.rowKeys != [i % 2 == 0 ? "shell.txt" : "reef.txt"] { emptied += 1 }
        }
        BrowserModel.patience = patience
        await check("a folder that is there just as it begins to take long keeps its files, \(emptied) of 120 don’t") { emptied == 0 }
        await go(work + "/bay")

        await select("buoy.txt")
        await press("F2")
        await check("F2 edits the name under the picture") { browser.window?.firstResponder is NSTextView }
        type("beacon")
        await press("\r")
        await check("Return renames, and it stays selected") { has("bay/beacon.txt") && !has("bay/buoy.txt") && selected() == ["beacon.txt"] && list.hasKeyboard }
        await press("z", .command)
        await check("Cmd-Z gives the old name back") { has("bay/buoy.txt") && !has("bay/beacon.txt") }

        await select("anchor.txt")
        await press("c", .command)
        await press("v", .command)
        await check("copy and paste") { still() && read("bay/anchor copy.txt") == "anchor.txt" && selected() == ["anchor copy.txt"] }
        await press("\u{8}", .command)
        await check("Cmd-Delete moves to the Trash") { still() && !has("bay/anchor copy.txt") }
        await press("z", .command)
        await check("and Cmd-Z brings it back") { still() && has("bay/anchor copy.txt") }

        var asked = 0
        write("bay/cove/anchor.txt", "older")
        func paste(_ resolution: Resolution) async {
            center.scriptedAnswer = { _ in asked += 1; return Decision(resolution) }
            await go(work + "/bay")
            await select("anchor.txt")
            await press("c", .command)
            await go(work + "/bay/cove")
            await press("v", .command)
        }
        await paste(.keepBoth)
        await check("a conflict asks here too") { still() && asked == 1 && read("bay/cove/anchor.txt") == "older" && read("bay/cove/anchor 2.txt") == "anchor.txt" }
        await paste(.replace)
        await check("Replace") { still() && read("bay/cove/anchor.txt") == "anchor.txt" }
        await press("z", .command)
        await check("and undo of it") { still() && read("bay/cove/anchor.txt") == "older" }
        center.scriptedAnswer = nil

        await go(work + "/bay")
        func drop(_ name: String, onto folder: String?, _ mask: NSDragOperation) async -> NSDragOperation {
            let drag = StandInDrag(paths: [work + "/bay/" + name], mask: mask), row = folder.flatMap { list.rowKeys.firstIndex(of: $0) }
            var answer = NSDragOperation()
            for _ in 0..<5 {
                answer = grid.validate?(drag, row) ?? []
                try? await Task.sleep(for: .milliseconds(40))
            }
            if answer != [] { _ = grid.accept?(drag, row) }
            return answer
        }
        _ = await drop("dinghy.txt", onto: "zone", [.copy, .move, .link, .generic])
        await check("dropping on a folder’s picture moves into it") { still() && has("bay/zone/dinghy.txt") && !has("bay/dinghy.txt") }
        await press("z", .command)
        await check("undone") { still() && has("bay/dinghy.txt") }
        let nowhere = await drop("dinghy.txt", onto: nil, [.copy, .move, .link, .generic])
        await check("dropping it where it is does nothing") { nowhere == [] }

        await check("generated folders are one quiet picture") { list.rowKeys.contains(ListRow.quiet.key) && !list.rowKeys.contains("node_modules") }
        list.toggleQuiet()
        await check("which opens") { list.rowKeys.contains("node_modules") }
        list.toggleQuiet()
        model.setFilter("com", subfolders: false)
        await check("the filter works on pictures") { model.phase == .ready && list.rowKeys.first == "compass.txt" && !list.rowKeys.contains("anchor.txt") && grid.numberOfItems(inSection: 0) == list.rowKeys.count }
        model.setFilter("", subfolders: false)
        await check("and ends") { list.rowKeys.contains("anchor.txt") }

        nameless = []
        audit("icons", browser.window)
        await check("everything among the icons has a name for VoiceOver: \(nameless.joined(separator: "; "))") { nameless.isEmpty }
        await check("and files say what they are") { grid.visibleTiles.first?.tile.accessibilityLabel()?.isEmpty == false }

        let side = Settings.iconSize
        await select("compass.txt")
        await press("=", .command)
        await check("Cmd-+ makes them larger") { Settings.iconSize > side && grid.visibleTiles.allSatisfy { $0.tile.side == Settings.iconSize } && selected() == ["compass.txt"] }
        await press("-", .command)
        await check("Cmd-− smaller again") { Settings.iconSize == side }
        await press("1", .command)
        await press("2", .command)
        await check("Cmd-2 is the list, with the same selection") { !list.isGridShown && selected() == ["compass.txt"] && list.hasKeyboard }
        await press("3", .command)
        await check("Cmd-3 columns") { list.showsColumns }
        await press("1", .command)
        await check("and icons from there") { list.isGridShown && selected() == ["compass.txt"] }
        await press("2", .command)
        await check("(list again)") { !list.isGridShown }

        // Get Info.
        await go(work)
        await select("notes.txt")
        await press("i", .command)
        let info = InfoPanel.shared.model
        await check("Cmd-I shows the selected file") { InfoPanel.isOpen && info.single?.name == "notes.txt" && info.info?.size == 1 && list.hasKeyboard }
        await check("with the app it opens in") { !info.apps.isEmpty && info.ownApp == nil && info.usualApp != nil }
        // SwiftUI describes only what is on the screen.
        if InfoPanel.shared.isVisible {
            nameless = []
            audit("Get Info", InfoPanel.shared)
            await check("everything in it has a name for VoiceOver: \(nameless.joined(separator: "; "))") { nameless.isEmpty }
        }
        await check("and no checksum unasked") { info.sum == .none }
        info.computeSum()
        await check("the checksum is right") { info.sum == .done("1b16b1df538ba12dc3f97edbb85caa7050d46c148134290feba80f8236c83db9") }
        info.copySum()
        await check("and can be copied") { FileClipboard.shared.pasteboard.string(forType: .string)?.hasPrefix("1b16b1df") == true }
        if let other = info.apps.first(where: { $0.id != info.usualApp?.id }) {
            info.open(with: other)
            await check("another app for this file only") { still() && info.ownApp?.id == other.id && Opener.isSet(on: work + "/notes.txt") && !Opener.isSet(on: work + "/ship/sail.txt") }
            await press("z", .command)
            await check("Cmd-Z gives it the usual one back") { still() && info.ownApp == nil && !Opener.isSet(on: work + "/notes.txt") }
        }
        info.lock(true)
        await check("locking") { still() && info.isLocked && ItemInfo.read(work + "/notes.txt")?.isLocked == true }
        said = []
        center.scriptedReport = { said.append($0) }
        await press("\u{8}", .command)
        await check("a locked file is not deleted, and the message leads to Get Info") { still() && has("notes.txt") && said.contains { $0.contains("Get Info (⌘I)") } }
        center.scriptedReport = nil
        await press("z", .command)
        await check("Cmd-Z unlocks it") { still() && !info.isLocked && ItemInfo.read(work + "/notes.txt")?.isLocked == false }
        let before = ItemInfo.read(work + "/notes.txt")?.mode
        if let read = info.info { info.set(mode: read.mode(giving: 2, 0)) }
        await check("permissions change") { still() && info.info?.level(2) == 0 && ItemInfo.read(work + "/notes.txt")?.level(2) == 0 }
        await press("z", .command)
        await check("and Cmd-Z puts them back") { still() && ItemInfo.read(work + "/notes.txt")?.mode == before }
        await select("ship")
        await check("it follows the selection, and counts a folder") { info.single?.name == "ship" && !info.isCounting && info.contents?.items == 3 && info.contents?.size == 8 && info.sum == .none }
        await select("ship", "notes.txt")
        await check("several are added up") { info.items.count == 2 && !info.isCounting && info.contents?.size == 9 }
        list.table.deselectAll(nil)
        await check("with nothing selected, the folder itself") { info.single?.path == work }
        await press("i", .command)
        await check("Cmd-I closes it") { !InfoPanel.isOpen }

        // The Trash. The pretend one, with a pretend Finder.
        let realPath = TrashPlace.path
        TrashPlace.path = bin
        let sidebar = browser.sidebar
        sidebar.reload()
        guard await check("the sidebar has the Trash", { sidebar.rows.last == .place(name: "Trash", symbol: Theme.Icon.trash, path: bin) }) else { return }
        let row = sidebar.rows.count - 1
        func dropOnTrash(_ name: String, _ mask: NSDragOperation) async -> NSDragOperation {
            let drag = StandInDrag(paths: [work + "/" + name], mask: mask)
            let answer = sidebar.tableView(sidebar.table, validateDrop: drag, proposedRow: row, proposedDropOperation: .on)
            if answer != [] { _ = sidebar.tableView(sidebar.table, acceptDrop: drag, row: row, dropOperation: .on) }
            return answer
        }
        write("wreck.txt", "w")
        _ = await dropOnTrash("wreck.txt", [.copy, .move, .link, .generic])
        await check("dropping on it moves to the Trash") { still() && !has("wreck.txt") && files.fileExists(atPath: bin + "/wreck.txt") }
        await press("z", .command)
        await check("with a way back") { still() && read("wreck.txt") == "w" }
        let copied = await dropOnTrash("wreck.txt", .copy)
        await check("nothing is ever copied there") { copied == [] && has("wreck.txt") }
        await go(bin)
        await check("inside, nothing is made or trashed again") {
            browser.obstacle(to: #selector(BrowserWindowController.newFolder)) != nil && browser.obstacle(to: #selector(BrowserWindowController.trashSelection)) == "Already in the Trash"
        }
        files.createFile(atPath: bin + "/old.zip", contents: Data("z".utf8))
        said = []
        center.scriptedReport = { said.append($0) }
        await select("old.zip")
        await press("o", .command)
        await check("and no archive is extracted there") { said.count == 1 && still() }
        center.scriptedReport = nil
        await go(work)

        let finder = PretendFinder(bin)
        TrashPlace.emptier = EmptyTrash(finder: finder.answer)
        files.createFile(atPath: bin + "/barnacle", contents: Data("b".utf8))
        var questions: [EmptyTrash.Question] = [], answer = EmptyTrash.Question.Button.cancel
        TrashPlace.scriptedAnswer = { questions.append($0); return answer }
        TrashPlace.scriptedReport = { said.append($0) }
        choose(#selector(BrowserWindowController.emptyTrash))
        await check("Empty Trash asks, with the count") { questions.count == 1 && questions.first?.message.contains("item") == true && TrashPlace.obstacle == nil }
        await check("and Cancel keeps everything") { files.fileExists(atPath: bin + "/barnacle") && finder.emptied == 0 }
        if let question = questions.first {
            let alert = TrashPlace.alert(for: question)
            await check("Return means Cancel, and Empty Trash has no key") { alert.buttons.map(\.title) == ["Cancel", "Empty Trash"] && alert.buttons[0].keyEquivalent == "\r" && alert.buttons[1].keyEquivalent.isEmpty && alert.buttons[1].hasDestructiveAction }
        }
        answer = .empty
        choose(#selector(BrowserWindowController.emptyTrash))
        await check("only the red button empties it") { TrashPlace.obstacle == nil && still() && finder.emptied == 1 && (try? files.contentsOfDirectory(atPath: bin))?.isEmpty == true }
        said = []
        finder.refuses = true
        choose(#selector(BrowserWindowController.emptyTrash))
        await check("without permission it says so and does nothing") { said.count == 1 && finder.emptied == 1 }
        await check("no shortcut leads there") { menuItem(#selector(BrowserWindowController.emptyTrash)).map(\.keyEquivalent) == "" }
        TrashPlace.scriptedAnswer = nil
        TrashPlace.scriptedReport = nil
        TrashPlace.emptier = nil
        TrashPlace.path = realPath
        sidebar.reload()

        // Agents.
        let agents = Agents.shared, usual = agents.found
        guard let quick = Agent.known.first(where: { $0.note != nil }), let careful = Agent.known.first(where: { $0.note == nil }) else { return }
        agents.found = [.init(agent: careful, path: "/usr/local/bin/" + careful.command), .init(agent: quick, path: "/usr/local/bin/" + quick.command)]
        var plans: [LaunchPlan] = []
        Launcher.shared.scripted = { plans.append($0) }
        await select("ship")
        await press("a", [.command, .control])
        await check("Ctrl-Cmd-A starts the agent in the selected folder") {
            // The script is written where this test cleans up.
            guard case .open(let paths, _)? = plans.first, let script = paths.first else { return false }
            return plans.count == 1 && Settings.agent == careful.name && script.hasPrefix(Launcher.shared.temporary + "/fxer-run-") && Launcher.shared.temporary != NSTemporaryDirectory()
        }
        await check("the menus list the agents that are here") { agentMenu().map(\.title) == [careful.name, quick.name] }
        await check("some act without asking, which is said before the first time") {
            quick.note.map { Agents.alert(for: quick, note: $0) }.map { $0.messageText.contains(quick.name) && $0.informativeText.contains("only once") } == true
        }
        if browser.window?.isVisible == true, let item = agentMenu().last {
            browser.openInAgent(item)
            await check("it is asked") { browser.window?.attachedSheet != nil && plans.count == 1 }
            await press("\r")
            await check("Return starts it, and it is remembered") { browser.window?.attachedSheet == nil && plans.count == 2 && Settings.agent == quick.name }
        } else {
            Settings.knownAgentNotes = [quick.name]
            if let item = agentMenu().last { browser.openInAgent(item) }
            await check("the one used last is remembered") { plans.count == 2 && Settings.agent == quick.name && agents.preferred?.agent == quick }
        }
        await check("an agent of one’s own can’t switch its questions off") { agents.add(name: "Mine", line: "claude --dangerously-skip-permissions") != nil && Settings.ownAgents.isEmpty }
        await check("nor have a name that is taken") { agents.add(name: careful.name, line: "mine") != nil }
        await check("others can be added") { agents.add(name: "Mine", line: "mine --quiet 'two words'") == nil && Settings.ownAgents.map(\.arguments) == [["--quiet", "two words"]] }
        agents.found = []
        await check("without any, the menu says so") { browser.obstacle(to: #selector(BrowserWindowController.openAgent)) != nil }
        agents.found = usual
        Launcher.shared.scripted = nil
        (Settings.ownAgents, Settings.agent, Settings.knownAgentNotes) = ([], nil, [])

        await handingOver(browser, work)
        await sinceLooked(browser, work)
        await foldedColumns(browser, work + "/folded")
        await quickArrows(browser, work)
        // The same with or without a screen, so only once. In full screen the toolbar is another one: see `SelfTest`.
        if isHidden { await check("the window is still not shown, so nothing below is left out") { browser.window?.isVisible == false } }
        if browser.window?.isVisible != true {
            await toolbars(browser, work)
            await settings(browser)
            await clicks(browser, work + "/clicks")
        }
        // Last, because closing its tab brings a hidden window up, as far as AppKit knows.
        await header(browser, work + "/header")
    }

    /// What `fxer selection` reads, and what goes to agents over the clipboard.
    private static func handingOver(_ browser: BrowserWindowController, _ work: String) async {
        let files = FileManager.default, model = browser.model, list = browser.list, sharing = SelectionSharing.shared
        let base = work + "/hand", store = SharedSelection(in: work + "/support")
        for path in ["src", "shots"] { try? files.createDirectory(atPath: base + "/" + path, withIntermediateDirectories: true) }
        for path in ["a.txt", "b.txt", "src/c.txt", "shots/one.png", "shots/two.png"] { files.createFile(atPath: base + "/" + path, contents: Data("x".utf8)) }
        func shared() -> [String]? {
            files.contents(atPath: store.path).map { String(decoding: $0, as: UTF8.self).split(separator: "\n", omittingEmptySubsequences: false).dropFirst(3).dropLast().map(String.init) }
        }
        func select(_ names: [String]) { list.table.selectRowIndexes(IndexSet(names.compactMap { list.rowKeys.firstIndex(of: $0) }), byExtendingSelection: false) }
        await check("a test run shares no selection by itself") { sharing.store == nil }
        sharing.store = store
        sharing.follow(browser)
        model.open(base)
        await check("the folder is shared, with nothing selected") { model.phase == .ready && list.selectedItems.isEmpty && shared() == [base] }
        select(["a.txt", "b.txt"])
        await check("and the selection") { shared() == [base, base + "/a.txt", base + "/b.txt"] }
        try? files.moveItem(atPath: base + "/b.txt", toPath: base + "/d.txt")
        await check("without what is gone") { shared()?.contains(base + "/b.txt") == false && shared()?.contains(base + "/a.txt") == true }
        model.open(base + "/src", selecting: ["c.txt"])
        await check("it follows into another folder") { shared() == [base + "/src", base + "/src/c.txt"] }
        let other = BrowserWindowController(path: base, style: .list)
        await check("(another window)", quiet: true) { other.model.phase == .ready }
        await check("a window that is not in front changes nothing") { shared() == [base + "/src", base + "/src/c.txt"] }
        sharing.follow(other)
        await check("the one in front counts") { shared() == [base] }
        sharing.closed(other, next: nil)
        await check("without a window there is no selection") { shared() == [""] }
        other.model.stop()
        other.list.stop()
        sharing.end()
        await check("and none after quitting") { !files.fileExists(atPath: store.path) }

        func copied() -> String? { FileClipboard.shared.pasteboard.string(forType: .string) }
        browser.scriptedScreenshots = base + "/shots"
        FileClipboard.shared.put(text: "before")
        browser.copyScreenshotPath(nil)
        try? await Task.sleep(for: .milliseconds(200))
        await check("without a screenshot the clipboard is left alone") { copied() == "before" }
        setxattr(base + "/shots/one.png", "com.apple.metadata:kMDItemIsScreenCapture", "x", 1, 0, 0)
        browser.copyScreenshotPath(nil)
        await check("the path of the latest screenshot is copied") { copied() == base + "/shots/one.png" }
        browser.scriptedScreenshots = nil
        browser.copyAgentNote(nil)
        await check("and the note for agents") { copied()?.contains("fxer selection") == true }
    }

    /// Everything that changed since somebody looked, and the way back.
    private static func sinceLooked(_ browser: BrowserWindowController, _ work: String) async {
        let files = FileManager.default, model = browser.model, list = browser.list, center = OperationCenter.shared, looking = Looking.shared
        let base = work + "/looked"
        func write(_ path: String, _ text: String) {
            try? files.createDirectory(atPath: PathTools.parent(of: base + "/" + path)!, withIntermediateDirectories: true)
            files.createFile(atPath: base + "/" + path, contents: Data(text.utf8))
        }
        func read(_ path: String) -> String? { files.contents(atPath: base + "/" + path).map { String(decoding: $0, as: UTF8.self) } }
        func keys() -> [String] { model.items.map { "\($0.change?.kind.letter ?? "?") " + ($0.location.map { $0 + "/" } ?? "") + $0.name } }
        func select(_ name: String) async { await pick(browser, name) }
        for (path, text) in [("plan.md", "one\ntwo\n"), (".env", "KEY=1\n"), ("src/main.ts", "let a = 1\n"), ("same.txt", "same")] { write(path, text) }

        await check("a test run keeps nothing by itself") { looking.store == nil && looking.folders.isEmpty }
        await looking.open(KeptFolders(in: work + "/support"))
        model.open(base)
        await check("(the folder)", quiet: true) { model.path == base && model.phase == .ready }
        await press("g", [.command, .option])
        await check("Opt-Cmd-G offers to track an ordinary folder, and does nothing yet") {
            model.changes?.scope == .sinceLooked && model.changes?.isRunning == false && list.shownState == .notKept("looked") && looking.folders.isEmpty
        }
        await check("a right-click offers neither to keep nor to discard yet") { offered() == [] }
        browser.keepTrack(nil)
        await check("once asked, there is nothing to review yet") { model.kept?.look != nil && model.items.isEmpty && list.shownState == .allSeen }

        write("plan.md", "one\n2\n")
        write("src/new.ts", "let b = 2\n")
        write("same.txt", "same")
        try? files.removeItem(atPath: base + "/.env")
        await check("then it lists what is new, changed and deleted, and not what was only saved again") { keys() == ["A src/new.ts", "M plan.md", "D .env"] }
        await select("plan.md")
        browser.sidePreview.show(list.selectedItems.first, in: nil)
        await check("with the difference since then") { if case .diff(let diff, _, _) = browser.sidePreview.content { diff.added == 1 && diff.removed == 1 } else { false } }
        await commenting(browser, list.selectedItems.first, base)

        await check("a right-click offers both, whichever app is in front") { offered() == ["Keep Change", "Discard Change"] }
        browser.toggleLooked(nil)
        await check("(the ordinary list)", quiet: true) { model.changes == nil && list.rowKeys.contains("plan.md") }
        await select("same.txt")
        await check("in the ordinary list not for a file that is the same") { list.selectedItems.map(\.name) == ["same.txt"] && offered() == [] }
        await select("plan.md")
        await check("but for one that changed") { list.selectedItems.map(\.name) == ["plan.md"] && offered() == ["Keep Change", "Discard Change"] }
        await check("right-click: a changed file has only what can be done with it, in groups: \(menu())") {
            menu() == ["Open", "Open in Editor", "Open In", "Get Info", "-", "Keep Change", "Discard Change", "Comment on File…", "-", "Rename", "Duplicate", "Compress", "Move to Trash", "-", "Cut", "Copy", "Copy As"]
        }
        await select("src")
        await check("right-click: a folder can be opened in the terminal and put in the sidebar: \(menu())") { ["Open in Terminal", "Add to Sidebar"].allSatisfy(menu().contains) && !menu().contains("Comment on File…") }
        list.table.deselectAll(nil)
        await check("right-click: empty space has what can be done with the folder: \(menu())") {
            menu().filter { $0 != "Paste" } == ["New Folder", "New File or Folder by Path…", "-", "Open in Editor", "Open in Terminal", "Open In", "-", "Sort By", "Copy As", "Get Info", "Add to Sidebar"]
        }
        await check("right-click: all of it goes to its own window") {
            let entries = list.table.menu?.items ?? [], inner = entries.compactMap(\.submenu).flatMap(\.items)
            return !entries.isEmpty && (entries + inner).allSatisfy { $0.action == nil || $0.target === browser || $0.submenu != nil }
        }
        await select("plan.md")
        browser.putBack(nil)
        await check("which is discarded from there, too") { still() && read("plan.md") == "one\ntwo\n" }
        await press("z", .command)
        await check("(undone)", quiet: true) { still() && read("plan.md") == "one\n2\n" }
        browser.toggleLooked(nil)
        await check("(back to the review)", quiet: true) { keys() == ["A src/new.ts", "M plan.md", "D .env"] }
        await select(".env")
        await check("(a deleted one)", quiet: true) { list.selectedItems.map(\.name) == [".env"] }
        browser.putBack(nil)
        await check("a deleted file comes back") { still() && read(".env") == "KEY=1\n" && keys() == ["A src/new.ts", "M plan.md"] }
        await press("z", .command)
        await check("Cmd-Z takes that back") { still() && read(".env") == nil && keys().count == 3 }
        await select("plan.md")
        browser.putBack(nil)
        await check("so does what was in a file") { still() && read("plan.md") == "one\ntwo\n" && keys() == ["A src/new.ts", "D .env"] }
        await check("and the next one is selected") { list.selectedItems.map(\.name) == [".env"] }
        // As when the folder is read only after the list of changes is up to date.
        model.refresh(selecting: [base + "/plan.md"])
        try? await Task.sleep(for: .milliseconds(500))
        await check("and stays selected when the folder is read late") { list.selectedItems.map(\.name) == [".env"] }
        await press("z", .command)
        await check("(undone)") { still() && read("plan.md") == "one\n2\n" && keys().count == 3 }

        await select("new.ts")
        await press("m", [.command, .shift])
        await check("Shift-Cmd-M keeps one, and goes on to the next") { keys() == ["M plan.md", "D .env"] && list.selectedItems.map(\.name) == ["plan.md"] }
        write("src/new.ts", "let b = 3\n")
        await check("changed again, it returns as changed") { keys() == ["M src/new.ts", "M plan.md", "D .env"] || keys() == ["M plan.md", "M src/new.ts", "D .env"] }
        browser.markAllSeen(nil)
        await check("all at once") { model.items.isEmpty && list.shownState == .allSeen && model.kept?.look?.lastMarked == 3 }
        browser.takeBackSeen(nil)
        await check("which can be taken back") { keys().count == 3 && model.kept?.look?.lastMarked == 0 }

        browser.toggleLooked(nil)
        await check("and it ends where it began") { model.changes == nil && list.rowKeys.contains("plan.md") }
        await check("the commands say why they can’t") {
            [#selector(BrowserWindowController.markSeen), #selector(BrowserWindowController.markAllSeen), #selector(BrowserWindowController.putBack)].allSatisfy { browser.obstacle(to: $0) != nil }
        }
        looking.scriptedAnswer = { false }
        browser.stopKeepingTrack(nil)
        try? await Task.sleep(for: .milliseconds(200))
        await check("stopping asks") { looking.folders.count == 1 }
        looking.scriptedAnswer = { true }
        browser.stopKeepingTrack(nil)
        await check("and leaves the files alone") { looking.folders.isEmpty && model.kept == nil && read("plan.md") == "one\n2\n" && looking.store?.all().isEmpty == true }
        looking.scriptedAnswer = nil
        await discardingLines(browser, work + "/lines")
        await trackedAgent(browser, work)
        await commentsApart(browser, work + "/apart")
        await talking(browser, work + "/talk")
        await looks(browser, work)
        await pictures(browser)
        await sides(browser, work + "/sides")
        await focus(browser, work + "/focus")
        await branches(browser, work + "/branches")
        await keepingPlace(work + "/place")
        looking.close()
        func still() -> Bool { center.active.isEmpty }
        func menu() -> [String] {
            guard let menu = list.table.menu else { return [] }
            menu.delegate?.menuNeedsUpdate?(menu)
            return menu.items.filter { !$0.isHidden }.map { $0.isSeparatorItem ? "-" : $0.title }
        }
        /// As a right-click does, just before the menu shows.
        func offered() -> [String] {
            guard let menu = list.table.menu else { return ["no menu"] }
            menu.delegate?.menuNeedsUpdate?(menu)
            return menu.items.filter { !$0.isHidden && [#selector(BrowserWindowController.markSeen), #selector(BrowserWindowController.putBack)].contains($0.action) }.map(\.title)
        }
    }

    /// A word on a line, for the agent.
    private static func commenting(_ browser: BrowserWindowController, _ item: FileItem?, _ root: String) async {
        // One of its own, because the window's may be folded away, and then has no lines to click.
        let view = PreviewView(), bar = browser.list.changesBar
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 500, height: 300), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = view
        view.show(item, in: nil)
        await check("(the difference)", quiet: true) { if case .diff = view.content { true } else { false } }
        await check("without a folder to review there is nothing to comment on") { !view.canComment }
        view.show(item, in: nil, reviewed: root)
        await check("the numbers beside a difference take comments") { view.canComment && view.code.onLines != nil }
        guard case .diff(let diff, _, _) = view.content, let added = diff.lines.firstIndex(where: { $0.kind == .added }) else { return }
        // Where a click on the numbers leads, by the mouse itself.
        var asked: ClosedRange<Int>?
        let usual = view.code.onLines
        view.code.onLines = { lines, _ in asked = lines }
        let place = view.code.reveal(added), point = view.code.numbers.convert(NSPoint(x: place.midX, y: place.midY), to: nil)
        for kind in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            guard let event = NSEvent.mouseEvent(with: kind, location: point, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) else { continue }
            if kind == .leftMouseDown { view.code.numbers.mouseDown(with: event) } else { view.code.numbers.mouseUp(with: event) }
        }
        await check("a click on a number means that line") { asked == added...added }
        view.code.onLines = usual
        view.commentForTest("Say it in words.", on: added...added)
        await check("a comment is marked on its line, and counted above the list") { view.code.marked == [added] && !bar.comments.isHidden && bar.comments.title == "Copy 1 Comment" }
        browser.copyComments(nil)
        await check("copied, it is one message with the file, the line and the words") {
            let text = FileClipboard.shared.pasteboard.string(forType: .string) ?? ""
            return text.contains(root) && text.contains("1. plan.md, line 2\n   > 2\n\n   Say it in words.") && bar.comments.isHidden
        }
        await check("and stays visible, as one that an agent has") { view.code.marked.isEmpty && view.code.asked == [added] && bar.choices.contains(.answers) && bar.choice.label(forSegment: bar.choices.count - 1) == "Answers  1" }
        // Beside the project, so that it isn't one of the changes there.
        let laidOut = root + "-numbers.json"
        FileManager.default.createFile(atPath: laidOut, contents: Data(#"{"a":1,"b":2}"#.utf8))
        view.show(FolderReader.item(at: laidOut), in: nil, reviewed: PathTools.parent(of: root))
        await check("JSON laid out for reading takes no comments on lines, and says why") {
            guard case .text(let text, _) = view.content else { return false }
            return text.lineCount == 4 && !view.canComment && view.code.whyNotOnLines?.contains("Comment on File") == true && view.code.numbers.toolTip == view.code.whyNotOnLines && !view.fileComment.isHidden
        }
        if let old = ReviewComment(path: "a", text: "As before") {
            await check("clicking beside the bubble says nothing when nothing was typed") { CommentEditor.forTest(old, saves: false) == nil && CommentEditor.forTest(old, typing: "Other", saves: false) == "Other" }
            await check("Return does, with the same words too") { CommentEditor.forTest(old, saves: true) == "As before" }
        }
        // A long name with much to say about it must not push the divider, which holds its place with 260.
        let box = NSView(frame: NSRect(x: 0, y: 0, width: 600, height: 300)), narrow = PreviewView()
        narrow.translatesAutoresizingMaskIntoConstraints = false
        box.addSubview(narrow)
        let width = narrow.widthAnchor.constraint(equalToConstant: 200)
        width.priority = .init(255)
        NSLayoutConstraint.activate([width, narrow.leadingAnchor.constraint(equalTo: box.leadingAnchor), narrow.topAnchor.constraint(equalTo: box.topAnchor), narrow.bottomAnchor.constraint(equalTo: box.bottomAnchor)])
        narrow.show(FolderReader.item(at: laidOut), in: nil, reviewed: PathTools.parent(of: root))
        await check("a file never makes its preview wider") {
            guard case .text = narrow.content else { return false }
            box.layoutSubtreeIfNeeded()
            return abs(narrow.frame.width - 200) < 1
        }
        narrow.stop()
        view.stop()
        await answers(browser, root)
        await reading(browser, root)
    }

    /// What became of the comment, and what else changed. Leaves the files as they were.
    private static func answers(_ browser: BrowserWindowController, _ root: String) async {
        let files = FileManager.default, model = browser.model, list = browser.list
        func write(_ path: String, _ text: String) { files.createFile(atPath: root + "/" + path, contents: Data(text.utf8)) }
        func rows() -> [String] { model.items.map { "\($0.name) \($0.change?.answer?.word ?? $0.change?.kind.letter ?? "?")" } }
        await check("(the moment is noted)", quiet: true) { model.kept?.look?.round == [] && model.kept?.look?.asked.count == 1 }
        await press("g", [.command, .control], queued: true)
        await check("Ctrl-Cmd-G lists the comment, and nothing that changed before it was copied") { model.changes?.scope == .answers && rows() == ["plan.md Not changed"] }
        write("plan.md", "one\nzwei\n")
        write("same.txt", "other")
        await check("then what became of it, and what changed without a comment") { rows() == ["plan.md Changed", "same.txt M"] }
        await check("with all the room for the words") { list.table.tableColumns.filter { !$0.isHidden }.map(\.title) == ["Name"] }
        await pick(browser, "the comment") { $0.items.first }
        let view = PreviewView()
        view.show(list.selectedItems.first, in: nil, reviewed: root)
        await check("with the words above the difference") {
            guard case .diff(let diff, _, _) = view.content else { return false }
            return !view.answerCard.isHidden && view.answerCard.words.stringValue == "1. “Say it in words.”" && diff.lines.contains { $0.kind == .added && $0.text == "zwei" }
        }
        view.stop()
        await check("the commands fit the row") {
            browser.obstacle(to: #selector(BrowserWindowController.settleComments)) == nil && browser.obstacle(to: #selector(BrowserWindowController.reply)) == nil
                && browser.obstacle(to: #selector(BrowserWindowController.putBack)) != nil && browser.obstacle(to: #selector(BrowserWindowController.markSeen)) != nil
        }
        // Only a window on the screen can show the bubble.
        if !isHidden {
            func bubble() -> String? { ((NSApp.keyWindow?.firstResponder as? NSTextView)?.delegate as? NSTextField)?.accessibilityLabel() }
            await press("r", [.command, .control], queued: true)
            await check("Ctrl-Cmd-R replies, in the card or a bubble") { bubble() == "Reply to comment 1" || bubble() == "Your reply" }
            await press("\u{1b}")
            await check("(closed)", quiet: true) { bubble() == nil && browser.window?.isKeyWindow == true }
            await press("c", [.command, .control], queued: true)
            await check("Ctrl-Cmd-C comments on what is selected") { bubble()?.hasPrefix("Comment on ") == true }
            await press("\u{1b}")
            await check("(closed, and nothing was said)", quiet: true) { bubble() == nil && browser.window?.isKeyWindow == true && Comments.shared.of(root).open.isEmpty }
        }
        await press("m", [.command, .control], queued: true)
        await check("settled, it leaves the list, and the rest stays") { rows() == ["same.txt M"] && list.selectedItems.map(\.name) == ["same.txt"] && Comments.shared.of(root).isEmpty }
        browser.putBack(nil)
        await check("what nobody asked for goes back to that moment") { files.contents(atPath: root + "/same.txt") == Data("same".utf8) && model.items.isEmpty && list.shownState == .noAnswers }
        write("plan.md", "one\n2\n")
        list.changesBar.chooseForTest(.sinceLooked)
        await check("and all changes are there as before") { model.changes?.scope == .sinceLooked && model.items.count == 3 && list.table.tableColumns.count { !$0.isHidden } == 3 }
        await pick(browser, "plan.md")
    }

    /// An agent gets the comments by itself, as `scripts/fxer review` asks for them.
    private static func reading(_ browser: BrowserWindowController, _ root: String) async {
        let files = FileManager.default, model = browser.model, sharing = CommentSharing.shared, near = root + "/near.txt"
        guard let work = PathTools.parent(of: root), let real = PathTools.realPath(root) else { return }
        func write(_ text: String) { files.createFile(atPath: near, contents: Data(text.utf8)) }
        await check("a test run shares no comments by itself") { sharing.store == nil }
        let store = SharedComments(in: work + "/support", requests: work + "/requests")
        func shared() -> String { files.contents(atPath: store.path).map { String(decoding: $0, as: UTF8.self) } ?? "" }
        sharing.store = store
        sharing.begin()
        write("first line\nsecond line\nthird line\n")
        await check("(a new file)", quiet: true) { model.kept?.look?.changes.contains { $0.path == "near.txt" } == true && files.fileExists(atPath: store.requests) }
        guard let comment = ReviewComment(path: "near.txt", lines: [.init(old: nil, new: 1, text: "first line")], text: "Say more.") else { return }
        Comments.shared.change(root) { $0.add(comment) }
        await check("a comment is there for agents, and still new") { shared().contains("=\(real)\nnew\n") && shared().contains("Say more.") }
        /// As the script does, all at once.
        func ask(_ text: String) { try? Data(text.utf8).write(to: URL(filePath: store.requests + "/\(getpid())"), options: .atomic) }
        try? await Task.sleep(for: .milliseconds(200))
        ask("/elsewhere\n")
        await check("(taken)", quiet: true) { !files.fileExists(atPath: store.requests + "/\(getpid())") }
        await check("who asks for another folder changes nothing") { Comments.shared.of(root).open.count == 1 && shared().contains("\nnew\n") }
        ask("\(real)\n")
        await check("once an agent asks, it is given, with the moment noted") {
            shared().contains("=\(real)\ngiven\n") && Comments.shared.of(root).open.isEmpty && model.kept?.look?.asked[comment.id] != nil
        }
        if let other = ReviewComment(path: "near.txt", text: "One more.") {
            Comments.shared.change(root) { $0.add(other) }
            try? await Task.sleep(for: .milliseconds(150))
            await check("a comment written meanwhile doesn't take their place") { shared().contains("\ngiven\n") && shared().contains("Say more.") && !shared().contains("One more.") }
            await check("but comes next") { shared().contains("\nnew\n") && shared().contains("One more.") }
            Comments.shared.change(root) { $0.change(other.id, to: "", isQuestion: false) }
        }
        write("first line\nsecond line\nTHIRD\n")
        browser.toggleAnswers(nil)
        await check("and its answer can be checked") { model.items.first?.change?.answer?.state == .nearby }
        // The window's own preview, which nobody touches while the agent answers.
        let showed = Settings.showsPreview, side = browser.sidePreview
        if !showed { browser.toggleSidePreview(nil) }
        await pick(browser, "the comment") { $0.items.first }
        await check("(the comment on show in the window)", quiet: true) { !side.answerCard.isHiddenOrHasHiddenAncestor && side.answerCard.words.stringValue == "1. “Say more.”" && side.answerCard.talk.isHidden }
        // Without messages, which are longer than the counts.
        await check("(the counts are back)", quiet: true) { browser.list.pathBar.shownText == browser.list.pathBar.countText }
        browser.window?.layoutIfNeeded()
        let width = side.frame.width
        // As `scripts/fxer answer` does.
        ask("\(real)\nanswer 7\nNobody has this one.\n")
        await check("(taken)", quiet: true) { !files.fileExists(atPath: store.requests + "/\(getpid())") }
        ask("\(real)\nanswer 1\nIt says more now.\n")
        await check("the agent's own words come to the comment, which still waits for a person") {
            model.items.first?.change?.answer?.comment.said == "It says more now." && model.items.first?.change?.answer?.state == .nearby && Comments.shared.of(root).listed.count == 1
        }
        await check("and FXer says that there is something to read") { browser.list.pathBar.shownText.hasPrefix("Your agent answered your comment.") }
        await check("the window's preview shows them by itself, below the comment and above what became of it") {
            browser.window?.layoutIfNeeded()
            let card = side.answerCard
            return !card.talk.isHiddenOrHasHiddenAncestor && card.talk.spoken == ["Your agent: It says more now."] && card.bounds.contains(card.talk.convert(card.talk.bounds, to: card).insetBy(dx: 2, dy: 0))
                && card.talk.frame.maxY < card.words.frame.minY && card.talk.frame.minY > card.story.frame.maxY && !browser.list.selectedItems.isEmpty
        }
        await check("and no message moves its edge") { browser.list.pathBar.shownText != browser.list.pathBar.countText && side.frame.width == width }
        ask("\(real)\nanswer 1\nIt says even more now.\n")
        await check("and its last words take the place of the first") { side.answerCard.talk.spoken == ["Your agent: It says even more now."] }
        ask("\(real)\nanswer 1\nIt says more now.\n")
        await check("(as before)", quiet: true) { side.answerCard.talk.spoken == ["Your agent: It says more now."] }
        if !showed { browser.toggleSidePreview(nil) }
        let view = PreviewView()
        view.show(model.items.first, in: nil, reviewed: root)
        await check("they stand below the comment, by whom they are") { !view.answerCard.talk.isHidden && view.answerCard.talk.spoken == ["Your agent: It says more now."] }
        await check("where only something beside it changed, the bubble stays at its own line") {
            guard case .diff(let diff, _, _) = view.content else { return false }
            return view.code.asked == Set([diff.lines.firstIndex { $0.new == 1 }].compactMap(\.self))
        }
        view.stop()
        Comments.shared.change(root) { $0.settle([comment.id]) }
        await check("settled, it is gone there, too") { !shared().contains("Say more.") }
        sharing.end()
        await check("and all of it after quitting") { !files.fileExists(atPath: store.path) }
        try? files.removeItem(atPath: near)
        model.showChanges(.sinceLooked)
        await check("(as before)", quiet: true) { model.changes?.scope == .sinceLooked && model.items.count == 3 }
        await pick(browser, "plan.md")
    }

    /// Starting an agent is enough to be able to review what it did.
    private static func trackedAgent(_ browser: BrowserWindowController, _ work: String) async {
        let files = FileManager.default, model = browser.model, looking = Looking.shared, agents = Agents.shared, usual = agents.found
        let project = work + "/tracked", plain = work + "/untracked"
        for path in [project + "/src", plain] { try? files.createDirectory(atPath: path, withIntermediateDirectories: true) }
        files.createFile(atPath: project + "/package.json", contents: Data("{}".utf8))
        guard let careful = Agent.known.first(where: { $0.note == nil }) else { return }
        agents.found = [.init(agent: careful, path: "/usr/local/bin/" + careful.command)]
        var started = 0
        Launcher.shared.scripted = { _ in started += 1 }
        model.open(plain)
        await check("(an ordinary folder)", quiet: true) { model.path == plain && model.phase == .ready }
        browser.openAgent(nil)
        await check("an agent in an ordinary folder starts nothing else") { started == 1 && looking.folders.isEmpty }
        model.open(project + "/src")
        await check("(a project)", quiet: true) { model.path == project + "/src" && model.phase == .ready && model.project?.root == project }
        Settings.tracksAgents = false
        browser.openAgent(nil)
        await check("nor in a project, if Settings say so") { started == 2 && looking.folders.isEmpty }
        Settings.tracksAgents = true
        browser.openAgent(nil)
        await check("otherwise the whole project is tracked by the time it starts") { started == 3 && looking.folders.map(\.root) == [project] && looking.folders.first?.phase == .ready }
        files.createFile(atPath: project + "/src/made.ts", contents: Data("let a = 1\n".utf8))
        browser.toggleLooked(nil)
        await check("and what it makes is there to review") { model.items.map(\.name) == ["made.ts"] }
        let bar = browser.list.changesBar, button = browser.list.projectBar.changes
        await check("the switch offers both lists, and says what this one is") {
            bar.choices == [.lastHour, .sinceLooked] && bar.choice.selectedSegment == 1 && bar.choice.label(forSegment: 1) == "To Review  1" && bar.note.stringValue.contains("since you last chose Keep")
        }
        await check("one button in the project bar says how many") { button.title == "1 to review" && button.isOn }
        // With all there can be, in the narrowest window: no button without its words, no number cut off.
        let full = ChangesBar(), room = NSView(frame: NSRect(x: 0, y: 0, width: 417, height: 68))
        let width = full.widthAnchor.constraint(equalToConstant: 417)
        full.translatesAutoresizingMaskIntoConstraints = false
        room.addSubview(full)
        NSLayoutConstraint.activate([width, full.leadingAnchor.constraint(equalTo: room.leadingAnchor), full.topAnchor.constraint(equalTo: room.topAnchor)])
        full.show(.sinceLooked, of: [(.sinceCommit, 12), (.sinceLooked, 34), (.answers, 5)], note: BrowserModel.ChangeScope.sinceLooked.note, count: 34, marked: 7, comments: 3)
        room.layoutSubtreeIfNeeded()
        await check("it all fits beside each other in the narrowest window") {
            [full.choice, full.seen, full.comments].allSatisfy { !$0.isHidden && $0.frame.width >= $0.intrinsicContentSize.width - 1 } && full.note.alphaValue == 0
        }
        width.constant = 781
        room.layoutSubtreeIfNeeded()
        await check("and in a wide one with what the list is about") { full.note.alphaValue == 1 && full.note.frame.width >= full.note.intrinsicContentSize.width - 1 }
        await press("g", .command)
        await check("Cmd-G leaves either list") { model.changes == nil && !button.isOn }
        await press("g", .command)
        await check("and comes back to the one that was on show") { model.changes?.scope == .sinceLooked }
        bar.chooseForTest(.lastHour)
        await check("the switch goes to the other") { model.changes?.scope == .lastHour && bar.choice.selectedSegment == 0 && !bar.scopes.isHidden && bar.seen.isHidden }
        await press("g", .command)
        await press("g", .command)
        await check("which is remembered, too") { model.changes?.scope == .lastHour }
        bar.chooseForTest(.sinceLooked)
        await check("(back)", quiet: true) { model.items.map(\.name) == ["made.ts"] && model.changes?.scope == .sinceLooked }
        browser.openAgent(nil)
        await check("a second start leaves that as it is") { started == 4 && looking.folders.count == 1 && model.items.map(\.name) == ["made.ts"] }
        browser.markAllSeen(nil)
        await check("(all kept)", quiet: true) { model.items.isEmpty && model.kept?.look?.changes.isEmpty == true }
        await press("g", .command)
        await press("g", .command)
        await check("with everything kept, Cmd-G opens the other list and not an empty one") { model.changes?.scope == .lastHour }
        await press("g", .command)
        files.createFile(atPath: project + "/src/more.ts", contents: Data("let b = 2\n".utf8))
        await check("(something new)", quiet: true) { model.changes == nil && model.kept?.look?.changes.count == 1 }
        await press("g", .command)
        await check("and To Review again once there is something, because that was somebody's choice") { model.changes?.scope == .sinceLooked && model.items.map(\.name) == ["more.ts"] }
        func opens(_ uncommitted: Int?, _ toReview: Int?, _ reviewsFirst: Bool) -> BrowserModel.ChangeScope {
            BrowserModel.usualChanges(first: .sinceCommit, uncommitted: uncommitted, toReview: toReview, reviewsFirst: reviewsFirst)
        }
        await check("in a repository, too, whichever of the two is empty") {
            opens(5, 0, true) == .sinceCommit && opens(5, 2, true) == .sinceLooked && opens(5, 2, false) == .sinceCommit
                && opens(0, 2, false) == .sinceLooked && opens(0, 0, true) == .sinceLooked && opens(nil, nil, false) == .sinceCommit
        }
        browser.toggleLooked(nil)
        looking.scriptedAnswer = { true }
        browser.stopKeepingTrack(nil)
        await check("(tidied up)", quiet: true) { looking.folders.isEmpty }
        looking.scriptedAnswer = nil
        agents.found = usual
        Launcher.shared.scripted = nil
        Settings.agent = nil
    }

    /// Arrow keys that come faster than the disk answers. Two folders of the same shape: one is selected, so the column
    /// beside it is there, and then the other, whose column can't be there yet when the keys come.
    private static func quickArrows(_ browser: BrowserWindowController, _ work: String) async {
        let files = FileManager.default, model = browser.model, list = browser.list, base = work + "/quick"
        for path in ["here/one", "there/one/deep"] { try? files.createDirectory(atPath: base + "/" + path, withIntermediateDirectories: true) }
        for path in ["there/one/deep/x.txt", "there/one/y.txt", "there/two.txt"] { files.createFile(atPath: base + "/" + path, contents: Data("x".utf8)) }
        let usual = list.style
        list.setStyle(.columns)
        func at() -> String { model.path + " " + list.selectedItems.map(\.name).joined(separator: ",") }
        func start(_ what: String) async {
            model.open(base, selecting: ["here"])
            await check(what, quiet: true) { at() == base + " here" && model.phase == .ready && list.columns.panes.last?.path == base + "/here" }
            browser.window?.makeFirstResponder(list.table)
            list.selectForTest("there")
        }
        await start("at the start")
        for _ in 0..<3 { await press(right) }
        await check("three right arrows at once go in three times") { at() == base + "/there/one/deep x.txt" && model.phase == .ready }
        await start("at the start again")
        await press(right)
        await press(right)
        await press(left)
        await check("and a left arrow takes one back") { model.path == base + "/there" && model.phase == .ready && list.selectedItems.map(\.name) == ["one"] }
        await start("and once more")
        for _ in 0..<6 { await press(right) }
        await check("they end at a file") { at() == base + "/there/one/deep x.txt" && model.phase == .ready }

        // Cmd-Delete right behind them: at once, and in the moment when the rows are there and the steps are not taken yet.
        let there = ["one", "one/deep", "one/deep/x.txt", "one/y.txt", "two.txt"].map { base + "/there/" + $0 }
        func isWhole() -> Bool { there.allSatisfy(files.fileExists) && OperationCenter.shared.active.isEmpty }
        await start("at the start for Cmd-Delete")
        for _ in 0..<2 { await press(right) }
        await press("\u{8}", .command)
        await check("Cmd-Delete right behind two arrows") { at() == base + "/there/one deep" && model.phase == .ready }
        await check("trashes nothing") { isWhole() }
        await start("and again")
        let arrival = list.onArrival
        var chosen: [String] = [], refused: [String?] = []
        list.onArrival = {
            arrival?()
            guard model.path == base + "/there" else { return }
            chosen = list.selectedItems.map(\.name)
            refused = [#selector(BrowserWindowController.trashSelection), #selector(BrowserWindowController.cut(_:)), #selector(BrowserWindowController.renameSelection),
                       #selector(BrowserWindowController.newFolder)].map(browser.obstacle(to:))
            browser.trashSelection(nil)
        }
        for _ in 0..<2 { await press(right) }
        await check("nor while the steps are still waiting") { at() == base + "/there/one deep" && model.phase == .ready }
        list.onArrival = arrival
        await check("when nothing is selected and commands say why") { isWhole() && chosen.isEmpty && refused.count == 4 && !refused.contains(nil) }
        list.setStyle(usual)
    }

    private static func menuItem(_ action: Selector) -> NSMenuItem? {
        func find(_ menu: NSMenu) -> NSMenuItem? { menu.items.lazy.compactMap { $0.action == action ? $0 : $0.submenu.flatMap(find) }.first }
        return NSApp.mainMenu.flatMap(find)
    }

    private static func agentMenu() -> [NSMenuItem] {
        menuItem(#selector(BrowserWindowController.openInAgent))?.menu?.items.filter { $0.action == #selector(BrowserWindowController.openInAgent) } ?? []
    }

    /// Plays Finder with a folder.
    private nonisolated final class PretendFinder: Sendable {
        private let folder: String
        private let state = Mutex((emptied: 0, refuses: false))
        init(_ folder: String) { self.folder = folder }
        var emptied: Int { state.withLock { $0.emptied } }
        var refuses: Bool { get { state.withLock { $0.refuses } } set { state.withLock { $0.refuses = newValue } } }

        @Sendable func answer(_ script: String) throws -> EmptyTrash.Reply {
            if refuses { return .init(status: 1, output: "", errors: "Not authorized to send Apple events to Finder. (-1743)") }
            let names = try FileManager.default.contentsOfDirectory(atPath: folder)
            switch script {
            case EmptyTrash.lookScript: return .init(status: 0, output: "\(names.count)\nfalse\n1\n0\n", errors: "")
            case EmptyTrash.emptyScript:
                for name in names { try FileManager.default.removeItem(atPath: folder + "/" + name) }
                state.withLock { $0.emptied += 1 }
                return .init(status: 0, output: "", errors: "")
            default: return .init(status: 0, output: "\(names.count)\n" + names.prefix(5).joined(separator: "\n") + "\n", errors: "")
            }
        }
    }
}
#endif
