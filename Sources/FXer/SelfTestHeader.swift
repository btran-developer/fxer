#if DEBUG || FXER_TOOLS
import AppKit
import FXCore

/// The folder's name in the header, on tabs, and the bar that no longer has it.
extension SelfTest {
    static func header(_ browser: BrowserWindowController, _ base: String) async {
        guard let window = browser.window else { return }
        let files = FileManager.default, model = browser.model, header = browser.scene.name, bar = browser.list.projectBar
        let harbor = base + "/harbor", other = base + "/trees/harbor", plain = base + "/Invoices", deep = harbor + "/packages/web/src/components"
        func write(_ path: String, _ text: String) {
            try? files.createDirectory(atPath: PathTools.parent(of: path)!, withIntermediateDirectories: true)
            files.createFile(atPath: path, contents: Data(text.utf8))
        }
        func repository(_ path: String, branch: String) {
            write(path + "/.git/HEAD", "ref: refs/heads/\(branch)\n")
            write(path + "/.git/config", "[core]\n\trepositoryformatversion = 0\n\tbare = false\n")
            for folder in ["objects", "refs/heads"] { try? files.createDirectory(atPath: path + "/.git/" + folder, withIntermediateDirectories: true) }
        }
        repository(harbor, branch: "main")
        write(harbor + "/package.json", "{\"scripts\":{\"dev\":\"vite\"}}")
        write(deep + "/Ship.tsx", "a")
        write(harbor + "/packages/web/package.json", "{\"scripts\":{\"dev\":\"vite\"}}")
        write(harbor + "/.git/worktrees/w/gitdir", other + "/.git\n")
        write(harbor + "/.git/worktrees/w/HEAD", "ref: refs/heads/fog-horn\n")
        write(harbor + "/.git/worktrees/w/commondir", "../..\n")
        write(other + "/.git", "gitdir: \(harbor)/.git/worktrees/w\n")
        write(other + "/package.json", "{}")
        write(plain + "/a.txt", "a")
        func open(_ path: String) async {
            model.open(path)
            _ = await check("(\(path.dropFirst(base.count)))", quiet: true) { model.path == path && model.phase == .ready && (model.project?.isRepository != true || (model.status != nil && model.repository?.worktrees.isEmpty == false)) }
            window.layoutIfNeeded()
        }

        // What it says, and where.
        var starts: [CGFloat] = [], bars: [[CGFloat]] = []
        for (path, words) in [(harbor, "harbor ⌄"), (harbor + "/packages", "harbor / packages ⌄"), (deep, "harbor / … / components ⌄"), (plain, "Invoices")] {
            await open(path)
            await check("the header says “\(words)”") { header.words.said == words }
            starts.append(header.convert(header.words.parts[0].place, to: nil).minX)
            if path != plain { bars.append([bar.branch, bar.changes].map(\.frame.minX) + [bar.frame.minY, bar.frame.height]) }
        }
        await check("outside of a project it is no button, and moves the window") { header.button.isHidden && header.hitTest(NSPoint(x: header.frame.midX, y: header.frame.midY)) == nil && header.mouseDownCanMoveWindow && bar.isHidden }
        await check("its words always begin at the same place") { Set(starts).count == 1 }
        await check("nothing in the bar jumps from folder to folder") { Set(bars).count == 1 && bars.count == 3 }

        // The button.
        await open(deep)
        await check("all of the header is one button") { [0.02, 0.5, 0.98].allSatisfy { header.hitTest(NSPoint(x: header.frame.minX + header.frame.width * $0, y: header.frame.midY)) === header.button } }
        await check("the space is the same at both ends") { header.words.parts[0].place.minX == Theme.headerEnd && abs(header.button.frame.width - header.words.width - 2 * Theme.headerEnd) < 1 }
        let usual = header.makeMenu
        await check("it has the project’s menu") { usual?()?.items.map(\.title) == browser.projectMenu().items.map(\.title) && usual?()?.items.contains { $0.title == "Go to packages/web" } == true }
        var asked = 0
        header.makeMenu = { asked += 1; return nil }
        click(header.button)
        await check("a click asks for it") { asked == 1 }
        window.makeFirstResponder(header.button)
        if let key = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: " ", charactersIgnoringModifiers: " ", isARepeat: false, keyCode: 49) { header.button.keyDown(with: key) }
        await check("and so does Space") { asked == 2 }
        header.makeMenu = usual
        window.makeFirstResponder(browser.list.keyboardView)
        /// How many views Tab passes on its way, most of them hidden ones that it skips. Nil when it comes round without having been there.
        func steps() -> Int? {
            var view: NSView? = browser.list.table, seen: Set<ObjectIdentifier> = []
            while let next = view, next !== header.button, seen.insert(ObjectIdentifier(next)).inserted { view = next.nextKeyView }
            return view === header.button ? seen.count : nil
        }
        await check("Tab leads there (\(steps().map { "\($0) steps" } ?? "never"))") { steps() != nil && header.button.acceptsFirstResponder }
        await check("VoiceOver hears both names and what the menu holds, and the whole path can be read") {
            header.button.accessibilityLabel() == "components, in harbor, In packages/web, 2 worktrees, Made with Node · npm" && header.button.toolTip?.hasPrefix(deep + "\n") == true
        }

        // Tabs.
        await open(harbor)
        func titles() -> [String] { (window.tabbedWindows ?? [window]).map(\.title) }
        AppDelegate.shared.openTab(at: other, beside: window)
        // A person sees the new one at once, so it has to be whole by then.
        if let new = window.tabbedWindows?.last, let fresh = new.windowController as? BrowserWindowController {
            func distance() -> CGFloat { controls(new)["back"].map { $0.convert($0.bounds, to: nil).minX - fresh.scene.places.splitView.arrangedSubviews[0].frame.maxX } ?? -1 }
            let rows = fresh.sidebar.rows.count, first = distance(), size = new.frame.size
            await Task.yield()
            let second = distance()
            await check("a new tab opens with its places, and its buttons where they stay: \(rows) rows, Back \(first) and \(second) from the sheet") { rows == browser.sidebar.rows.count && rows > 3 && size == window.frame.size && first > 6 && first < 14 && abs(second - first) < 1 }
        }
        await check("two tabs with the same name say their branches") { titles() == ["harbor · main", "harbor · fog-horn"] }
        await check("and each says where it is") { window.tab.toolTip == harbor }
        model.open(plain)
        await check("once their names differ, that is enough") { titles() == ["Invoices", "harbor"] }
        model.open(harbor)
        await check("(back)", quiet: true) { titles() == ["harbor · main", "harbor · fog-horn"] }
        window.tabbedWindows?.filter { $0 !== window }.forEach { $0.close() }
        await check("alone, it has the plain name") { titles() == ["harbor"] }

        // Folders that are gone, and git without an answer.
        let renamed = plain + "/2026", new = plain + "/2027"
        try? files.createDirectory(atPath: renamed, withIntermediateDirectories: true)
        await open(renamed)
        try? files.moveItem(atPath: renamed, toPath: new)
        await check("a folder that was renamed meanwhile keeps its old name, beside the message that it is gone") { model.phase == .failed(.notFound) && header.words.said == "2026" }
        await open(new)
        await check("and the new one has its own") { header.words.said == "2027" && window.title == "2027" }
        write(base + "/broken/.git/HEAD", "nonsense\n")
        write(base + "/broken/src/a.txt", "a")
        for path in [base + "/broken", base + "/broken/src"] {
            model.open(path)
            await check("with nothing to say there is no bar") { model.path == path && model.phase == .ready && model.repository?.hasAnswered == true && model.status == nil && bar.isHidden && !header.button.isHidden }
        }
        await open(plain)
    }
}
#endif
