#if DEBUG || FXER_TOOLS
import AppKit
import FXCore

/// Half of a small screen, the width that somebody chose for the preview, and how many files the footer counts.
extension SelfTest {
    static func sides(_ browser: BrowserWindowController, _ work: String) async {
        guard let window = browser.window else { return }
        let before = window.frame, preview = Settings.showsPreview, style = browser.list.style
        Settings.previewShare = nil
        browser.list.setStyle(.list)
        await halfScreen(browser, window, work + "/half")
        await chosenShare(browser, window)
        await footer(browser, work + "/counted")
        Settings.previewShare = nil
        if Settings.showsPreview != preview { browser.toggleSidePreview(nil) }
        browser.list.setStyle(style)
        window.setFrame(before, display: true)
        await check("(sides: as before)", quiet: true) { window.frame.width == before.width && !browser.scene.places.isSidebarHidden }
    }

    private static func widen(_ window: NSWindow, _ width: CGFloat, height: CGFloat = 640) {
        window.setFrame(NSRect(x: window.frame.minX, y: window.frame.minY, width: width, height: height), display: true)
        window.layoutIfNeeded()
    }

    // MARK: Half a screen

    private static func halfScreen(_ browser: BrowserWindowController, _ window: NSWindow, _ base: String) async {
        let files = FileManager.default, model = browser.model, scene = browser.scene, item = scene.sheet.split.splitViewItems[1]
        try? files.createDirectory(atPath: base, withIntermediateDirectories: true)
        files.createFile(atPath: base + "/tide.txt", contents: Data("one\ntwo\n".utf8))
        /// The sidebar and the preview, by what is really there, and nothing beyond the window's edge.
        func shows(_ places: Bool, _ preview: Bool, at width: CGFloat) -> Bool {
            window.layoutIfNeeded()
            let split = scene.sheet.split.splitView, end = split.convert(split.bounds, to: nil).maxX
            return !scene.places.isSidebarHidden == places && !item.isCollapsed == preview && abs(window.frame.width - width) < 0.5
                && abs(scene.places.view.frame.width - width) < 0.5 && end <= width && browser.sidePreview.isHiddenOrHasHiddenAncestor != preview
        }
        widen(window, 1200)
        model.open(base, selecting: ["tide.txt"])
        await check("(half a screen: a folder)", quiet: true) { model.path == base && model.phase == .ready }
        if !Settings.showsPreview { browser.toggleSidePreview(nil) }
        await check("half a screen: with room, both are there") { shows(true, true, at: 1200) }
        // Half of a 13-inch MacBook in its three usual sizes, and with the gaps that macOS can leave between tiled windows.
        for width in [840, 756, 735, 720, 704] as [CGFloat] {
            widen(window, width)
            let need = browser.sides.room.gone.map { "\($0.side) \(Int($0.need))" }.joined(separator: ", ")
            await check("half a screen: \(Int(width)) wide, the preview stays and the sidebar makes room (\(need))") { shows(false, true, at: width) }
            await check("half a screen: \(Int(width)) wide, the choice of a preview stays") { Settings.showsPreview }
            widen(window, 1200)
            await check("half a screen: and from \(Int(width)) both come back") { shows(true, true, at: 1200) }
        }
        widen(window, 580)
        await check("half a screen: in the narrowest window only the list is left") { shows(false, false, at: 580) && Settings.showsPreview }
        widen(window, 735)
        await check("half a screen: with more room first the preview comes back, and shows the file") { shows(false, true, at: 735) && browser.sidePreview.title.stringValue == "tide.txt" }
        // Step by step, as somebody drags the edge: each change happens once on the way.
        var changes: [String] = [], last = (scene.places.isSidebarHidden, item.isCollapsed)
        for width in Array(stride(from: CGFloat(735), through: 1100, by: 3)) + Array(stride(from: CGFloat(1100), through: 580, by: -3)) {
            widen(window, width)
            let now = (scene.places.isSidebarHidden, item.isCollapsed)
            if now != last { changes.append("\(Int(width)): sidebar \(now.0 ? "away" : "there"), preview \(now.1 ? "away" : "there")"); last = now }
        }
        await check("half a screen: dragged wide and narrow nothing flickers (\(changes.joined(separator: "; ")))") { changes.count == 3 }

        // What somebody opens stays.
        widen(window, 1200)
        widen(window, 735)
        window.makeFirstResponder(browser.sidePreview.code.text)
        browser.toggleSidebar(nil)
        await check("half a screen: the sidebar that somebody opens stays, and the preview makes room") { shows(true, false, at: 735) && Settings.showsPreview }
        await check("half a screen: the keyboard doesn’t stay in what is hidden") { (window.firstResponder as? NSView)?.isHiddenOrHasHiddenAncestor == false }
        browser.toggleSidePreview(nil)
        await check("half a screen: and the other way round") { shows(false, true, at: 735) && Settings.showsPreview }
        browser.toggleSidePreview(nil)
        await check("half a screen: closing the preview brings the sidebar back") { shows(true, false, at: 735) && !Settings.showsPreview }
        widen(window, 1200)
        await check("half a screen: what somebody closed stays closed") { shows(true, false, at: 1200) }
        browser.toggleSidebar(nil)
        await check("half a screen: the sidebar, too") { shows(false, false, at: 1200) }
        browser.toggleSidebar(nil)
        await check("(half a screen: the sidebar is back)", quiet: true) { shows(true, false, at: 1200) }
        widen(window, 580)
        browser.toggleSidePreview(nil)
        await check("half a screen: opened in the narrowest window, the preview gets the room it needs, \(Int(window.frame.width)) wide") {
            shows(false, true, at: window.frame.width) && window.frame.width > 580 && window.frame.width <= 720
        }
        browser.toggleSidePreview(nil)
        browser.toggleSidebar(nil)
        browser.toggleSidebar(nil)
        // Where the window can be seen, they slide. Until that ends, the next click would turn it around instead of opening them.
        await check("(half a screen: the sidebar has come to rest)", quiet: true) { !scene.places.isSliding && shows(true, false, at: window.frame.width) }
        widen(window, 580)
        await check("(half a screen: narrow, and only the list)", quiet: true) { shows(false, false, at: 580) }
        browser.toggleSidebar(nil)
        await check("half a screen: opened in the narrowest window, the sidebar gets the room it needs, too, \(Int(window.frame.width)) wide") {
            shows(true, false, at: window.frame.width) && window.frame.width > 580 && window.frame.width <= 640
        }
        browser.toggleSidePreview(nil)
        // A window that begins that narrow.
        let second = BrowserWindowController(path: base, style: .list)
        second.layOut(in: NSRect(x: window.frame.minX, y: window.frame.minY, width: 735, height: 640))
        await check("half a screen: a new window begins with the preview, and without the sidebar") {
            second.scene.places.isSidebarHidden && !second.scene.sheet.split.splitViewItems[1].isCollapsed && second.window?.frame.width == 735 && abs(second.scene.places.view.frame.width - 735) < 0.5
        }
        second.window?.close()
        widen(window, 1200)
    }

    // MARK: The preview's width

    private static func chosenShare(_ browser: BrowserWindowController, _ window: NSWindow) async {
        func width(_ browser: BrowserWindowController) -> CGFloat { browser.window?.layoutIfNeeded(); return browser.scene.sheet.split.splitView.arrangedSubviews[1].frame.width }
        func total(_ browser: BrowserWindowController) -> CGFloat { browser.scene.sheet.split.splitView.bounds.width }
        func isAt(_ share: Double?, _ browser: BrowserWindowController) -> Bool { abs(width(browser) - PreviewShare.besideList(share, in: total(browser))) < 2 }
        guard let split = browser.scene.sheet.split.splitView as? GripSplitView else { return }
        let other = BrowserWindowController(path: browser.model.path, style: .list)
        other.layOut(in: NSRect(x: window.frame.minX, y: window.frame.minY, width: 1500, height: 640))
        await check("the preview's width: before anybody chose, the usual one") { isAt(nil, browser) && isAt(nil, other) && Settings.previewShare == nil }
        split.setPosition(split.bounds.width - 480, ofDividerAt: 0)
        split.onDrag?()
        let share = Settings.previewShare
        await check("the preview's width: a drag chooses it, as a share") { share.map { abs($0 * total(browser) - 480) < 3 } == true && abs(width(browser) - 480) < 3 }
        await check("the preview's width: a window that is open already takes it") { isAt(share, other) && width(other) > 560 }
        let later = BrowserWindowController(path: browser.model.path, style: .list)
        later.layOut(in: NSRect(x: window.frame.minX, y: window.frame.minY, width: 1000, height: 640))
        await check("the preview's width: and so does the next one") { isAt(share, later) && width(later) < 450 }
        widen(window, 1700)
        await check("the preview's width: it grows with the window") { isAt(share, browser) && width(browser) > 640 }
        widen(window, 735)
        widen(window, 1200)
        await check("the preview's width: after half a screen it is as before") { isAt(share, browser) && Settings.previewShare == share }
        let double = NSEvent.mouseEvent(with: .leftMouseDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 2, pressure: 1)!
        split.mouseDown(with: double)
        await check("the preview's width: a double click puts the usual one back, everywhere") { Settings.previewShare == nil && isAt(nil, browser) && isAt(nil, other) }
        for made in [other, later] { made.window?.close() }
    }

    // MARK: The footer

    private static func footer(_ browser: BrowserWindowController, _ base: String) async {
        let files = FileManager.default, model = browser.model, list = browser.list
        guard let tool = Git.executable else { return }
        func write(_ name: String, _ text: String) { files.createFile(atPath: base + "/" + name, contents: Data(text.utf8)) }
        func git(_ arguments: String...) {
            let process = Process()
            process.executableURL = URL(filePath: tool)
            process.arguments = ["-C", base, "-c", "user.name=T", "-c", "user.email=t@example.com", "-c", "commit.gpgsign=false", "-c", "init.defaultBranch=main"] + arguments
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            try? process.run()
            process.waitUntilExit()
        }
        try? files.createDirectory(atPath: base, withIntermediateDirectories: true)
        write("both.txt", "a")
        write("once.txt", "a")
        git("init", "-q")
        git("add", "-A")
        git("commit", "-qm", "x")
        write("both.txt", "staged")
        git("add", "both.txt")
        write("both.txt", "0123456789")
        write("once.txt", "01234")
        model.open(base)
        await check("(footer: a project with changes)", quiet: true) { model.path == base && model.phase == .ready && model.status?.changes.count == 3 }
        model.showChanges(.sinceCommit)
        // The first row is selected on arrival.
        await check("footer: of a file with two rows, one selected is one of two") { model.changes?.isRunning == false && list.pathBar.countText.hasPrefix("1 of 2 selected") }
        list.table.deselectAll(nil)
        await check("footer: a file that is staged and changed again has two rows, and counts once") {
            model.changes?.isRunning == false && model.items.count == 3 && list.pathBar.countText == "2 items" && list.projectBar.changes.title == "2 changes"
        }
        let rows = list.rowKeys.indices.filter { list.rowKeys[$0].hasSuffix("both.txt") }
        list.table.selectRowIndexes(IndexSet(rows), byExtendingSelection: false)
        func bytes(_ count: Int64) -> String { count.formatted(.byteCount(style: .file)) }
        await check("footer: with both rows selected it is one file, and its size counts once") { rows.count == 2 && list.pathBar.countText == "1 of 2 selected · " + bytes(10) }
        await check("and it is copied once") { browser.subjects.map(\.name) == ["both.txt"] }
        list.table.selectAll(nil)
        await check("footer: all selected are as many as there are") { list.pathBar.countText == "2 of 2 selected · " + bytes(15) }
        model.setFilter("both", subfolders: false)
        await check("footer: the filter counts files, too") { model.items.count == 2 && model.unfilteredCount == 2 && list.pathBar.countText.hasPrefix("1 ") }
        // The bars above the list need the most room then, and the preview must not go for them.
        if !Settings.showsPreview { browser.toggleSidePreview(nil) }
        if let window = browser.window {
            list.filterBar.isHidden = false
            widen(window, 704)
            await check("half a screen: 704 wide, the preview also stays beside the bars for changes and the filter") {
                !list.changesBar.isHidden && !list.filterBar.isHidden && !browser.scene.sheet.split.splitViewItems[1].isCollapsed && abs(browser.scene.places.view.frame.width - 704) < 0.5
            }
            list.filterBar.isHidden = true
            // The bars need more than a list usually does, and the preview wants more than is left.
            let restless = await restless(browser, window)
            await check("half a screen: beside a list of changes the preview comes to rest in every width\(restless.isEmpty ? "" : ", but not at \(restless)")") { restless.isEmpty }
            widen(window, 1200)
            await check("half a screen: and with more room it has its usual width again") {
                abs(browser.sidePreview.frame.width - PreviewShare.besideList(Settings.previewShare, in: browser.scene.sheet.split.splitView.bounds.width)) < 1
            }
        }
        model.setFilter("", subfolders: false)
        model.endChanges()
        await check("(footer: back to the folder)", quiet: true) { model.changes == nil }
        if let window = browser.window {
            let restless = await restless(browser, window)
            await check("half a screen: and so it does back in the folder\(restless.isEmpty ? "" : ", but not at \(restless)")") { restless.isEmpty }
            widen(window, 1200)
        }
    }

    /// The widths of the window in which something still moves after a moment, with how often it did.
    private static func restless(_ browser: BrowserWindowController, _ window: NSWindow) async -> String {
        var found: [String] = []
        for width in stride(from: 1000, through: 700, by: -20) as StrideThrough<CGFloat> {
            widen(window, width)
            try? await Task.sleep(for: .milliseconds(300))
            var moves = 0
            let watch = NotificationCenter.default.addObserver(forName: NSSplitView.didResizeSubviewsNotification, object: browser.scene.sheet.split.splitView, queue: nil) { _ in MainActor.assumeIsolated { moves += 1 } }
            try? await Task.sleep(for: .milliseconds(200))
            NotificationCenter.default.removeObserver(watch)
            if moves > 0 { found.append("\(Int(width)): \(moves)") }
        }
        return found.joined(separator: ", ")
    }
}
#endif
