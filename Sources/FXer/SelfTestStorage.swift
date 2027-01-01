#if DEBUG || FXER_TOOLS
import AppKit
import FXCore

/// As Storage in a window, with a made-up home in the test's own folder. `StorageCheck` has the view by itself.
extension SelfTest {
    /// For a picture: `folder` is the home, too.
    static func showStorage(_ browser: BrowserWindowController, home: String, kind: String?, choosing path: String?) async {
        StoragePlace.home = home
        // The same on every Mac, whatever somebody chose there. The row about folders that macOS asks about has pictures of its own.
        Settings.countsAsked = true
        browser.showAsStorage(nil)
        while browser.list.isCounting { try? await Task.sleep(for: .milliseconds(50)) }
        guard let view = browser.list.storageView else { return }
        view.choose(StorageKind.allCases.first { $0.title.lowercased().hasSuffix(kind ?? "?") })
        if let path { view.select([home + "/" + path]) }
        try? await Task.sleep(for: .seconds(1))
    }

    static func storageInWindow(_ browser: BrowserWindowController, _ root: String, _ bin: String) async {
        typealias Browser = BrowserWindowController
        guard let window = browser.window else { return }
        let files = FileManager.default, model = browser.model, list = browser.list, center = OperationCenter.shared
        let home = root + "/storage", usual = list.style, before = model.path, realHome = StoragePlace.home
        StoragePlace.home = home
        let choice = (Settings.countsAsked, Settings.foldersRead)
        (Settings.countsAsked, Settings.foldersRead) = (false, [])
        defer {
            StoragePlace.home = realHome
            (Settings.countsAsked, Settings.foldersRead) = choice
        }
        func write(_ path: String, _ kilobytes: Int) {
            try? files.createDirectory(atPath: PathTools.parent(of: home + "/" + path)!, withIntermediateDirectories: true)
            files.createFile(atPath: home + "/" + path, contents: Data(repeating: 7, count: kilobytes * 1_000))
        }
        func has(_ path: String) -> Bool { files.fileExists(atPath: home + "/" + path) }
        for name in ["harbor", "tide"] {
            write("\(name)/package.json", 1)
            write("\(name)/node_modules/pkg/index.js", name == "harbor" ? 900 : 700)
        }
        write("harbor/src/main.ts", 40)
        write("Pictures/boat.png", 500)
        write("wreck.txt", 60)
        write("anchor.txt", 30)
        // Not on the list of folders that tools make: only its place in the count says what it is.
        let modules = home + "/harbor/node_modules", others = home + "/tide/node_modules"

        /// Through the menu, as a click would.
        func choose(_ action: Selector) { if browser.obstacle(to: action) == nil { browser.perform(action, with: nil) } }
        func still() -> Bool { center.active.isEmpty }
        func view() -> StorageView? { list.storageView }
        func isCounted(_ path: String) -> Bool { view()?.count?.isFinished == true && view()?.count?.root == path && model.path == path && model.phase == .ready }
        func go(_ path: String) async {
            model.open(path)
            _ = await check("(storage: \(PathTools.name(of: path)))", quiet: true) { model.path == path && model.phase == .ready }
        }
        list.setStyle(.list)
        await go(home)
        _ = await check("(storage: the list)", quiet: true) { list.rowKeys.contains("wreck.txt") }

        // Opening it.
        list.selectForTest("wreck.txt")
        await check("as storage: nothing is made or counted before somebody asks") { view() == nil && list.selectedItems.map(\.name) == ["wreck.txt"] }
        window.makeFirstResponder(list.keyboardView)
        await press("4", .command)
        // Without it, everything below would mean the files of the list, and open one in another app.
        guard await check("as storage: ⌘4 shows it, and counts", { isCounted(home) && list.style == .storage && view()?.isHidden == false && list.whole.isHidden }) else { return }
        await check("as storage: what macOS asks about is left out, and one row says so") { view()?.rows.map(\.name) == ["harbor", "tide", "wreck.txt", "anchor.txt"] && view()?.notice.isHidden == false && view()?.notice.folders == [home + "/Pictures"] }
        window.layoutIfNeeded()
        click(view()?.notice.button)
        await check("as storage: its button counts them, too, and that is remembered") { isCounted(home) && Settings.countsAsked && view()?.notice.isHidden == true && view()?.rows.contains { $0.name == "Pictures" } == true }
        await check("as storage: with the largest first") { view()?.rows.map(\.name) == ["harbor", "tide", "Pictures", "wreck.txt", "anchor.txt"] }
        await check("as storage: what was selected still is") { list.selectedItems.map(\.path) == [home + "/wreck.txt"] }
        await check("as storage: it has the keyboard") { list.hasKeyboard && window.firstResponder === view()?.places }
        await check("as storage: new windows go on with a list") { Settings.style == .list }
        await check("as storage: a restored tab is a list, and a new one, too") { browser.saved.style == .list && FolderStyle.storage.inNewTab(else: Settings.style) == .list && FolderStyle.icons.inNewTab(else: .list) == .icons }

        // The list behind it has nothing that could be meant.
        view()?.places.deselectAll(nil)
        write("late.txt", 1)
        await check("as storage: the list behind it has no rows, also after a change on the disk") { model.items.contains { $0.name == "late.txt" } && list.rowKeys.isEmpty && list.table.selectedRowIndexes.isEmpty }
        let onFiles: [Selector] = [#selector(Browser.trashSelection), #selector(Browser.copy(_:)), #selector(Browser.cut(_:)), #selector(Browser.openSelection), #selector(Browser.togglePreview), #selector(Browser.toggleQuickLook),
                                   #selector(Browser.revealSelection), #selector(Browser.renameSelection), #selector(Browser.duplicateSelection), #selector(Browser.compressSelection), #selector(Browser.extractSelection), #selector(Browser.commentOnFile)]
        let loose = onFiles.filter { browser.obstacle(to: $0) != "Nothing selected" }
        await check("as storage: with nothing chosen, no action finds anything\(loose.isEmpty ? "" : ": but \(loose)")") { loose.isEmpty && list.selectedItems.isEmpty && browser.sharedSelection.paths.isEmpty && browser.subjects.map(\.path) == [home] }

        // From deep below, with another one of the same name.
        view()?.choose(.madeByTools)
        await check("as storage: made by tools") { view()?.rows.map(\.path) == [modules, others] }
        view()?.select([others])
        await check("as storage: every action gets the full path of the chosen row, and only that") {
            list.selectedItems.map(\.path) == [others] && browser.sharedSelection.paths == [others] && browser.subjects.map(\.path) == [others] && browser.favourite == others
        }
        await check("as storage: with what a list knows about it") { list.selectedItems.first.map { $0.modified > .distantPast && $0.isFolder } == true }
        browser.copy(nil)
        await check("as storage: Copy, too") { FileClipboard.shared.paths == [others] }
        let newOnes: [Selector] = [#selector(Browser.newFolder), #selector(Browser.newItemByPath), #selector(Browser.paste(_:)), #selector(Browser.pasteMoving), #selector(Browser.showFilter), #selector(Browser.renameSelection), #selector(Browser.duplicateSelection), #selector(Browser.sortByColumn)]
        await check("as storage: what has no place here says why") { newOnes.allSatisfy { browser.obstacle(to: $0) != nil } }
        browser.showFilter(nil)
        browser.renameSelection(nil)
        await check("as storage: and does nothing") { list.filterBar.isHidden && window.firstResponder === view()?.places }
        browser.toggleSidePreview(nil)
        await check("as storage: the preview is of the chosen row") { browser.sidePreview.shownPath == others }
        browser.toggleSidePreview(nil)

        // The Trash.
        let size = view()?.count?.counted
        await press("\u{8}", .command)
        await check("as storage: ⌘⌫ moves that one to the Trash, and not its neighbour") { still() && !has("tide/node_modules") && has("harbor/node_modules") && has("wreck.txt") }
        await check("as storage: its row goes without a new count, and the footer says so") {
            view()?.rows.map(\.path) == [modules] && view()?.kind == .madeByTools && view()?.footer.hasPrefix("In the Trash. Empty it to free up to") == true && list.selectedItems.isEmpty
        }
        await press("z", .command)
        await check("as storage: Undo brings it back, to the byte") { still() && has("tide/node_modules") && view()?.rows.map(\.path) == [modules, others] && view()?.count?.counted == size }
        view()?.select([modules])
        window.layoutIfNeeded()
        click(view()?.trash)
        await check("as storage: so does the button") { still() && !has("harbor/node_modules") && has("tide/node_modules") && view()?.rows.map(\.path) == [others] }
        // While Undo is under way it isn't in the Trash anymore, and that must not be taken for emptying it.
        center.undo(in: window)
        list.storage.foundTrashEmptyForTest()
        await check("as storage: and Undo again") { still() && has("harbor/node_modules") && view()?.rows.map(\.path) == [modules, others] }

        // Places.
        view()?.letGo()
        view()?.select([home + "/harbor"])
        let first = view()?.count
        choose(#selector(Browser.openSelection))
        await check("as storage: opening a folder stays in it") { isCounted(home + "/harbor") && view()?.rows.map(\.name).prefix(2) == ["node_modules", "src"] }
        view()?.select([home + "/harbor/src"])
        await check("as storage: (src is chosen)") { list.selectedItems.map(\.name) == ["src"] }
        browser.goBack(nil)
        await check("as storage: going back needs no new count, and the row is still chosen") { isCounted(home) && view()?.count == first && list.selectedItems.map(\.path) == [home + "/harbor"] }
        browser.goForward(nil)
        await check("as storage: forward, too") { isCounted(home + "/harbor") && list.selectedItems.map(\.path) == [home + "/harbor/src"] }
        await go(home + "/tide")
        list.storage.take(.nothing(at: home), UUID())
        await check("as storage: what is still on its way from a count that was left is not shown") { isCounted(home + "/tide") && view()?.count?.root == home + "/tide" }
        browser.goUp(nil)
        await check("as storage: going up chooses the folder it came from") { isCounted(home) && list.selectedItems.map(\.path) == [home + "/tide"] }
        write("gull.txt", 300)
        await press("r", .command)
        await check("as storage: ⌘R counts again") { isCounted(home) && view()?.rows.contains { $0.name == "gull.txt" } == true }

        // Leaving it.
        list.countAgain()
        let wasCounting = list.isCounting
        list.setStyle(.list)
        let isCounting = list.isCounting
        await check("as storage: another view ends the counting") { wasCounting && !isCounting && view() == nil && !list.whole.isHidden }
        await check("as storage: and the list has its rows again, with the same one selected") { list.rowKeys.contains("wreck.txt") && list.selectedItems.map(\.name) == ["tide"] }
        list.setStyle(.storage)
        model.open(home + "/harbor")
        list.countAgain()
        model.open(home + "/Pictures")
        await check("as storage: a count of a place that was left never shows in the next") { isCounted(home + "/Pictures") && view()?.rows.map(\.name) == ["boat.png"] }
        await go(home)
        _ = await check("(storage: home)", quiet: true) { isCounted(home) }

        // What is above it.
        view()?.select([home + "/wreck.txt"])
        model.showChanges(.lastHour)
        model.showChanges(.sinceLooked)
        await check("as storage: a list of changes comes as a list, with nothing selected from behind") { view() == nil && !list.whole.isHidden && !list.selectedItems.contains { $0.name == "wreck.txt" && $0.change == nil } }
        model.endChanges()
        await check("as storage: and then it is there again") { isCounted(home) && list.rowKeys.isEmpty }
        model.showChanges(.sinceLooked)
        browser.showAsStorage(nil)
        await check("as storage: asking for it ends the changes") { model.changes == nil && view() != nil }

        // Without the choice, only what was read already.
        Settings.countsAsked = false
        try? files.createDirectory(atPath: home + "/Downloads", withIntermediateDirectories: true)
        await press("r", .command)
        await check("as storage: without that choice it is left out again") { isCounted(home) && view()?.notice.folders == [home + "/Downloads", home + "/Pictures"] }
        await go(home + "/Downloads")
        await check("as storage: a folder that somebody opens is counted, and known from then on") { Settings.foldersRead == [home + "/Downloads"] && !Settings.countsAsked }
        await go(home + "/Pictures")
        await check("as storage: (Pictures)") { isCounted(home + "/Pictures") && view()?.rows.map(\.name) == ["boat.png"] }
        await go(home)
        await press("r", .command)
        await check("as storage: Pictures is not, because more in it can ask") { isCounted(home) && view()?.notice.folders == [home + "/Pictures"] }
        Settings.countsAsked = true
        await press("r", .command)
        _ = await check("(storage: all of it)", quiet: true) { isCounted(home) && view()?.notice.isHidden == true }

        // Going to a file.
        view()?.choose(.photosAndVideos)
        view()?.select([home + "/Pictures/boat.png"])
        choose(#selector(Browser.revealSelection))
        await check("as storage: Show in Enclosing Folder shows it as a list, selected") { model.path == home + "/Pictures" && view() == nil && list.style == .list && list.selectedItems.map(\.path) == [home + "/Pictures/boat.png"] }
        list.setStyle(.storage)
        browser.show(home, selecting: ["anchor.txt"])
        await check("as storage: so does what others ask to see") { model.path == home && list.style == .list && list.selectedItems.map(\.name) == ["anchor.txt"] }

        // Gone, and emptied.
        list.setStyle(.storage)
        await go(home)
        write("gone/a.txt", 5)
        model.open(home + "/gone")
        _ = await check("(storage: gone)", quiet: true) { isCounted(home + "/gone") }
        try? files.removeItem(atPath: home + "/gone")
        await check("as storage: a folder that goes says so") { view()?.problem == .failed(.notFound) && list.selectedItems.isEmpty }
        await go(home)
        _ = await check("(storage: home again)", quiet: true) { isCounted(home) }
        view()?.letGo()
        // Put back in Finder, which FXer hears of only when somebody comes back to it.
        let whole = view()?.count, back = ["wreck.txt", "anchor.txt"].map { home + "/" + $0 }
        func inTrash(_ path: String) -> String? { center.ledger.trashed.last { $0.path == path }?.inTrash }
        view()?.select(Set(back))
        choose(#selector(Browser.trashSelection))
        await check("as storage: two go to the Trash") { still() && !has("wreck.txt") && !has("anchor.txt") && (view()?.count?.inTrash ?? 0) > 0 && view()?.rows.contains { back.contains($0.path) } == false }
        for (path, left) in zip(back, [1, 0]) {
            if let place = inTrash(path) { try? files.moveItem(atPath: place, toPath: path) }
            NotificationCenter.default.post(name: NSApplication.didBecomeActiveNotification, object: NSApp)
            await check("as storage: \(PathTools.name(of: path)), put back in Finder, has its row again, and \(left) still in the Trash") {
                view()?.rows.contains { $0.path == path } == true && view()?.rows.filter { back.contains($0.path) }.count == 2 - left && ((view()?.count?.inTrash ?? 0) > 0) == (left > 0)
            }
        }
        await check("as storage: with both back, the numbers are what they were") { view()?.count == whole && view()?.footer.hasPrefix("Counted") == true }
        view()?.letGo()
        view()?.select([back[1]])
        choose(#selector(Browser.trashSelection))
        let went = await check("as storage: and it can go again, to the same place in the Trash") { still() && !has("anchor.txt") && view()?.rows.contains { $0.path == back[1] } == false && (view()?.count?.inTrash ?? 0) > 0 }
        // Otherwise ⌘Z would mean the step before, and a question about it would wait for an answer that nobody gives.
        if went { await press("z", .command) }
        await check("as storage: and come back by Undo") { still() && has("anchor.txt") && view()?.count == whole }
        view()?.letGo()
        let inBin = Set((try? files.contentsOfDirectory(atPath: bin)) ?? [])
        view()?.select([home + "/wreck.txt"])
        choose(#selector(Browser.trashSelection))
        await check("as storage: (in the Trash)") { still() && (view()?.count?.inTrash ?? 0) > 0 }
        // The test's own, as Finder would.
        for name in (try? files.contentsOfDirectory(atPath: bin)) ?? [] where !inBin.contains(name) { try? files.removeItem(atPath: bin + "/" + name) }
        NotificationCenter.default.post(name: NSApplication.didBecomeActiveNotification, object: NSApp)
        await check("as storage: once the Trash is emptied, the footer no longer speaks of it") { view()?.count?.inTrash == 0 && view()?.rows.contains { $0.name == "wreck.txt" } == false && view()?.footer.hasPrefix("Counted") == true }

        await check("as storage: it never became what windows begin with") { Settings.style == .list }
        await check("as storage: a test never counts the real home") {
            let place = StoragePlace(BrowserModel(path: NSHomeDirectory()))
            place.show(true)
            defer { place.stop() }
            return !place.isCounting && place.view.problem != nil
        }
        list.setStyle(usual)
        await go(before)
    }
}
#endif
