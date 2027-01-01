#if DEBUG || FXER_TOOLS
import AppKit
import FXCore
import Synchronization

/// What a person sees rather than does: the project bar with its menu, however many worktrees there are, and long names everywhere.
extension SelfTest {
    static func looks(_ browser: BrowserWindowController, _ work: String) async {
        await projectMenu(browser, work + "/worktrees")
        await longNames(browser, work + "/long")
    }

    // MARK: Worktrees

    /// A repository with `count` checkouts, written as git writes them, because running it two hundred times takes too long.
    private static func repository(_ path: String, _ count: Int) {
        let files = FileManager.default
        func write(_ path: String, _ text: String) {
            try? files.createDirectory(atPath: PathTools.parent(of: path)!, withIntermediateDirectories: true)
            files.createFile(atPath: path, contents: Data(text.utf8))
        }
        write(path + "/.git/HEAD", "ref: refs/heads/main\n")
        write(path + "/.git/config", "[core]\n\trepositoryformatversion = 0\n\tbare = false\n")
        for folder in ["objects", "refs/heads"] { try? files.createDirectory(atPath: path + "/.git/" + folder, withIntermediateDirectories: true) }
        write(path + "/package.json", "{}")
        write(path + "/src/a.ts", "a")
        for number in 1..<max(1, count) {
            let note = path + "/.git/worktrees/w\(number)", tree = path + "-trees/w\(number)/" + (number % 3 == 0 ? "same" : "w\(number)")
            write(note + "/gitdir", tree + "/.git\n")
            // Some have no branch, and some of those folders are called the same.
            write(note + "/HEAD", number % 3 == 0 ? String(repeating: "a", count: 40) + "\n" : "ref: refs/heads/agent/task-\(number)\n")
            write(tree + "/.git", "gitdir: \(note)\n")
            write(tree + "/package.json", "{}")
            // The higher the number, the longer ago.
            for file in ["/HEAD"] { try? files.setAttributes([.modificationDate: Date(timeIntervalSinceNow: Double(-1000 * number))], ofItemAtPath: note + file) }
        }
        try? files.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_000_000)], ofItemAtPath: path + "/.git/HEAD")
    }

    /// Plays git, which can take its time.
    private nonisolated final class SlowGit: Sendable {
        private let state = Mutex((asked: 0, running: 0, most: 0, onMain: false, isHeld: false))
        var asked: Int { state.withLock { $0.asked } }
        var most: Int { state.withLock { $0.most } }
        var running: Int { state.withLock { $0.running } }
        var onMain: Bool { state.withLock { $0.onMain } }
        func hold(_ isHeld: Bool) { state.withLock { $0.isHeld = isHeld } }

        @Sendable func load(_ path: String) -> GitStatus? {
            state.withLock { $0.asked += 1; $0.running += 1; $0.most = max($0.most, $0.running); if Thread.isMainThread { $0.onMain = true } }
            defer { state.withLock { $0.running -= 1 } }
            while state.withLock({ $0.isHeld }) { usleep(5000) }
            return nil
        }
    }

    private static func projectMenu(_ browser: BrowserWindowController, _ work: String) async {
        let model = browser.model, header = browser.scene.name, git = SlowGit(), usual = WorktreeCounts.load
        WorktreeCounts.load = git.load
        Settings.habits = FolderHabits()
        defer { WorktreeCounts.load = usual }
        func trees(_ menu: NSMenu) -> [NSMenuItem] { menu.items.filter { $0.representedObject is Worktree } }
        func open(_ count: Int) async {
            let path = work + "/shop\(count)"
            repository(path, count)
            model.open(path + "/src")
            _ = await check("(a project with \(count))", quiet: true) { model.path == path + "/src" && model.phase == .ready && (count < 2 || model.repository?.worktrees.count == count) }
        }

        await open(1)
        var menu = browser.projectMenu()
        await check("the menu on the name: with one folder only, nothing about worktrees") {
            menu.items.map(\.title) == ["Go to Project Root", "", "Made with Node · npm"] && menu.items[0].isEnabled && !menu.items[2].isEnabled && browser.worktreeObstacle != nil
        }
        for count in [2, 5, 6, 38, 200] {
            await open(count)
            menu = browser.projectMenu()
            let shown = trees(menu), isMany = count > 5
            await check("with \(count): \(isMany ? "the five used last" : "each of them"), and never longer") {
                shown.count == min(count, 5) && menu.items.count == (isMany ? 11 : 5 + count) && menu.items.contains { $0.title == (isMany ? "Recent Worktrees" : "Worktrees") }
                    && menu.items.contains { $0.title == "All \(count) Worktrees…" } == isMany && menu.items.last?.title == "Made with Node · npm"
            }
            await check("with \(count): the one we are in is there and ticked, and no two are called the same") { shown.count { $0.state == .on } == 1 && Set(shown.map(\.name)).count == shown.count && shown.first { $0.state == .on }?.name == "main" }
            await check("with \(count): where each is can be read, and how many changes comes") { shown.allSatisfy { $0.toolTip?.contains("/shop\(count)") == true && $0.count == "no answer" && $0.title == $0.name + "\tno answer" } }
            menu.delegate?.menuDidClose?(menu)
            // The real menu keeps the width it opens with.
            let opens = menu.size.width
            trees(menu).forEach { $0.show(count: "9,999 changes", endingAt: NSMenuItem.countEnd(for: trees(menu).map(\.name))) }
            await check("with \(count): it opens as wide as it needs to be when the counts are there") { opens > 200 && menu.size.width == opens }
        }
        await check("git is asked for those on show only, a few at a time, and never on the main thread") { git.asked == 2 + 5 * 4 && git.most <= WorktreeCounts.atOnce && !git.onMain }
        await check("the name says to VoiceOver what the menu holds") { header.button.accessibilityLabel() == "src, in shop200, 200 worktrees, Made with Node · npm" }

        // On a slow disk: the menu is there, and closing it asks for nothing more.
        git.hold(true)
        let before = git.asked
        menu = browser.projectMenu()
        await check("while a disk is slow, the menu is there without numbers") { trees(menu).allSatisfy { $0.count == "…" } && git.running == WorktreeCounts.atOnce }
        menu.delegate?.menuDidClose?(menu)
        git.hold(false)
        await check("closed, it asks for no more") { git.running == 0 && git.asked == before + WorktreeCounts.atOnce }

        // A folder that somebody deleted without telling git is no worktree.
        if let gone = trees(menu).first(where: { $0.state != .on })?.representedObject as? Worktree {
            var said: String?
            OperationCenter.shared.scriptedReport = { said = $0 }
            try? FileManager.default.removeItem(atPath: gone.path)
            let item = NSMenuItem()
            item.representedObject = gone
            browser.pickWorktree(item)
                        await check("one that was deleted meanwhile says so") { said?.hasPrefix("This worktree is no longer there.") == true && model.path == work + "/shop200/src" }
            OperationCenter.shared.scriptedReport = nil
            _ = browser.projectMenu()
            await check("and is gone from the next menu, with the right number") { model.repository?.worktrees.count == 199 && browser.projectMenu().items.contains { $0.title == "All 199 Worktrees…" } }
        }

        // The list of all of them.
        let list = browser.worktreeList, all = model.repository?.worktrees ?? []
        list.fill(all, used: WorktreeChoice.used(all, noted: model.repository?.noted ?? [:], habits: Settings.habits))
        list.contentView.frame = NSRect(x: 0, y: 0, width: 532, height: 230)
        list.contentView.layoutSubtreeIfNeeded()
        func type(_ text: String) { list.field.stringValue = text; list.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification)) }
        func command(_ action: Selector) { _ = list.control(list.field, textView: NSTextView(), doCommandBy: action) }
        await check("the list has every one, the ones used last first") { list.rows.count == 199 && list.table.numberOfRows == 199 && list.rows.first?.isCurrent == true && list.rows.last?.name == "w199" }
        type("task-19")
        await check("typing narrows it down") { list.rows.map(\.branch) == ["agent/task-19", "agent/task-190", "agent/task-191", "agent/task-193", "agent/task-194", "agent/task-196", "agent/task-197", "agent/task-199"] }
        command(#selector(NSResponder.moveDown(_:)))
        await check("the arrows choose") { list.table.selectedRow == 1 }
        var picked: Worktree?
        list.onPick = { picked = $0 }
        command(#selector(NSResponder.insertNewline(_:)))
        await check("Return takes the one that is chosen") { picked?.branch == "agent/task-190" }
        type("nothing is called this")
        await check("no match has nothing to choose") { list.rows.isEmpty && list.table.selectedRow == -1 }
        list.close()
        // What git was asked before may still be on its way.
        await check("(git has answered)", quiet: true) { git.running == 0 }
        try? await Task.sleep(for: .milliseconds(100))
        let last = git.asked
        try? await Task.sleep(for: .milliseconds(100))
        await check("closed, it asks git for nothing more") { git.asked == last }
        if let other = all.first(where: { $0.branch == "agent/task-190" }) {
            let item = NSMenuItem()
            item.representedObject = other
            browser.pickWorktree(item)
            await check("picking one goes there, to the nearest folder it has") { model.path == other.path && model.phase == .ready && model.project?.checkout == .worktree }
            await check("whose name says that it is a worktree") { header.button.toolTip?.contains("This folder is a worktree") == true }
        }
    }

    // MARK: Long names

    private static func longNames(_ browser: BrowserWindowController, _ base: String) async {
        guard let window = browser.window, let toolbar = window.toolbar else { return }
        let files = FileManager.default, model = browser.model, list = browser.list, before = window.frame
        let long = String(repeating: "a-long-name-", count: 18), branch = "feature/" + String(repeating: "replace-everything-", count: 8) + "again"
        let root = base + "/" + String(repeating: "customer-portal-", count: 7) + "2026"
        repository(root, 1)
        try? Data("ref: refs/heads/\(branch)\n".utf8).write(to: URL(filePath: root + "/.git/HEAD"))
        try? Data("{\"scripts\":{\"dev\":\"\(long)\"}}".utf8).write(to: URL(filePath: root + "/package.json"))
        for name in [long + ".txt", "تقرير الاجتماع الربع سنوي حول تطوير المنصة والخطوات القادمة.txt", "2026年第三季度客户体验平台重构项目会议纪要与后续行动计划.md"] { files.createFile(atPath: root + "/" + name, contents: Data("one\ntwo\n".utf8)) }
        model.open(root, selecting: [long + ".txt"])
        await check("(a long project)", quiet: true) { model.path == root && model.phase == .ready && model.status != nil && list.projectBar.branch.stringValue.hasPrefix("feature/") }

        func all(_ view: NSView) -> [NSView] { view.isHidden ? [] : [view] + view.subviews.flatMap(all) }
        /// Text that is wider than its place and has no way to say so.
        func cut(_ view: NSView) -> [String] {
            all(view).compactMap { view -> String? in
                guard let label = view as? NSTextField, !label.isEditable, !label.stringValue.isEmpty, label.alphaValue > 0, label.maximumNumberOfLines != 0 || label.cell?.wraps != true, label.window != nil else { return nil }
                let isShort = label.frame.width + 1 < label.intrinsicContentSize.width
                let hasEllipsis = [.byTruncatingMiddle, .byTruncatingTail, .byTruncatingHead].contains(label.lineBreakMode)
                return isShort && !hasEllipsis ? String(label.stringValue.prefix(40)) : nil
            }
        }
        /// Beside each other and inside.
        func fit(_ views: [NSView], in place: NSView) -> Bool {
            let frames = views.filter { !$0.isHidden && $0.alphaValue > 0 }.map { place.convert($0.bounds, from: $0) }.sorted { $0.minX < $1.minX }
            return !frames.isEmpty && frames[0].minX >= -2 && frames.last!.maxX <= place.bounds.width + 2 && zip(frames, frames.dropFirst()).allSatisfy { $0.maxX <= $1.minX + 4 }
        }
        try? files.createDirectory(atPath: root + "/" + String(repeating: "single-sign-on-", count: 10), withIntermediateDirectories: true)
        let bar = list.projectBar, header = browser.scene.name
        for isPreviewed in [false, true] {
            if isPreviewed { browser.toggleSidePreview(nil) }
            for width in [580, 980, 1800] as [CGFloat] {
                window.setFrame(NSRect(x: before.minX, y: before.minY, width: width, height: width == 580 ? 320 : 700), display: true)
                let name = "long names, \(Int(width)) wide\(isPreviewed ? " with the preview" : "")"
                // Where the preview and the sidebar don't both have room, they give way, and not the window.
                await check("\(name): the window keeps its width") { window.layoutIfNeeded(); return window.frame.width <= max(width, 620) && abs(browser.scene.places.view.frame.width - window.frame.width) < 0.5 }
                await check("\(name): the toolbar keeps its title and every button") {
                    let shown = toolbar.visibleItems?.map(\.itemIdentifier.rawValue) ?? []
                    return ["sidebar", "back", "forward", "up", "title", "view.icons", "view.list", "view.columns", "view.storage"].allSatisfy(shown.contains) && shown.contains("search") == (width > 700)
                }
                for (path, isDeep) in [(root + "/" + String(repeating: "single-sign-on-", count: 10), true), (root, false)] {
                    model.open(path)
                    await check("\(name): the header has its names in its room, and the views stay four buttons\(isDeep ? ", also in a folder with a long name" : "")") {
                        guard model.phase == .ready, model.path == path, let parts = Optional(header.words.parts), let last = parts.last, let first = viewButtons(window).first else { return false }
                        let end = header.convert(NSPoint(x: last.place.maxX, y: 0), to: nil).x
                        return viewButtons(window).count == 4 && viewButtons(window).allSatisfy { $0.frame.width > 30 && $0.window != nil } && end < first.convert(NSPoint.zero, to: nil).x && last.place.width >= 30 && parts.count <= (isDeep ? 2 : 1) && !header.button.isHidden
                    }
                }
                model.open(root, selecting: [long + ".txt"])
                await check("(the long file is selected again)", quiet: true) { list.selectedItems.first?.name == long + ".txt" }
                await check("\(name): nothing in the project bar overlaps, and its buttons have all their words") {
                    fit([bar.branch, bar.sync, bar.changes, bar.run], in: bar) && [bar.changes, bar.run].allSatisfy { !$0.isHidden && $0.frame.width >= $0.intrinsicContentSize.width - 1 } && bar.branch.frame.width >= 100
                }
                await check("\(name): the columns end where the list does") {
                    guard let clip = list.table.enclosingScrollView?.contentSize.width, let end = list.table.tableColumns.indices.last(where: { !list.table.tableColumns[$0].isHidden }) else { return false }
                    return list.table.rect(ofColumn: end).maxX <= clip + 1
                }
                let found = window.contentView.map(cut) ?? []
                if !found.isEmpty { print("      cut off: \(found)") }
                await check("\(name): nothing is cut off without an ellipsis") { found.isEmpty }
                if isPreviewed, width > 620 {
                    let heading = browser.sidePreview.heading
                    await check("\(name): the preview says how many lines, beside the name") { heading.facts.count > 1 && !heading.detail.isHidden && heading.detail.stringValue.contains("lines") && fit([heading.title, heading.detail], in: heading) }
                }
                let still = window.frame.width
                list.pathBar.flash("Compressed “\(long).txt” and 12,345 other items to “\(long).zip”", isGood: true)
                await check("\(name): a long message doesn’t widen the window") { window.layoutIfNeeded(); return window.frame.width == still }
                if isPreviewed, width > 620 {
                    // By the share it should have: an earlier message may still show, and pushed it, too.
                    let now = browser.sidePreview.frame.width, wanted = PreviewShare.besideList(nil, in: browser.scene.sheet.split.splitView.bounds.width)
                    await check("\(name): nor does it push the preview aside, which is \(now) wide and should be \(wanted)") { abs(now - wanted) < 3 && list.pathBar.shownText.hasPrefix("Compressed") }
                }
            }
        }

        // The preview beside the list takes its share of a window that grows. What somebody chose is in `sides`.
        let split = browser.scene.sheet.split.splitView, preview = split.arrangedSubviews[1]
        // A file that is too long came before. Its notice keeps its words when it goes, and they held the preview wide.
        browser.sidePreview.notice.show("Only the first 1 MB of 48.2 MB, and only the first 2,000 letters of long lines")
        browser.sidePreview.notice.show(nil)
        await check("the preview takes its share of a wide window") { abs(preview.frame.width - PreviewShare.besideList(nil, in: split.bounds.width)) < 3 && preview.frame.width > 550 }
        window.setFrame(NSRect(x: before.minX, y: before.minY, width: 1000, height: 700), display: true)
        await check("and gives it back") { window.layoutIfNeeded(); return abs(preview.frame.width - PreviewShare.besideList(nil, in: split.bounds.width)) < 3 && preview.frame.width < 400 }
        browser.toggleSidePreview(nil)
        window.setFrame(before, display: true)
        await check("(as before)", quiet: true) { window.frame.width == before.width }
    }
}
#endif
