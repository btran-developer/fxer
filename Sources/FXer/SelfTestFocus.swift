#if DEBUG || FXER_TOOLS
import AppKit
import FXCore

/// The focused layout of a list of changes: into it, out of it in every way, and what must be as before.
extension SelfTest {
    static func focus(_ browser: BrowserWindowController, _ work: String) async {
        guard let window = browser.window, let tool = Git.executable else { return }
        let frame = window.frame, preview = Settings.showsPreview, share = Settings.previewShare, style = browser.list.style
        let base = work + "/harbor"
        makeReview(base, tool)
        Settings.previewShare = 0.4
        browser.list.setStyle(.list)
        window.setFrame(NSRect(origin: frame.origin, size: NSSize(width: 1300, height: 640)), display: true)
        if !Settings.showsPreview { browser.toggleSidePreview(nil) }
        browser.model.open(base)
        await check("(focus: a project with changes)", quiet: true) { browser.model.path == base && browser.model.phase == .ready && browser.model.status?.changes.isEmpty == false }
        await check("focus: an ordinary folder has no such button, and the command says why") { browser.sidePreview.focus.isHidden && browser.obstacle(to: #selector(BrowserWindowController.toggleFocus)) != nil }

        let stage = FocusStage(browser, window)
        await stage.thereAndBack()
        await stage.discarding(base + "/src/c.ts")
        await stage.escapes()
        await stage.otherWaysOut(base)
        await stage.withoutPreview()
        await stage.sidebarAndPreview()
        await stage.narrow()
        await stage.review(work + "/kept")

        await check("focus: nothing of it stays in the settings") { Settings.showsPreview && Settings.previewShare == 0.4 }
        Settings.previewShare = share
        if Settings.showsPreview != preview { browser.toggleSidePreview(nil) }
        browser.list.setStyle(style)
        window.setFrame(frame, display: true)
        await check("(focus: as before)", quiet: true) { !browser.sides.isFocused && window.frame.width == frame.width && !browser.scene.places.isSidebarHidden }
    }

    private static func makeReview(_ base: String, _ tool: String) {
        let files = FileManager.default
        func write(_ path: String, _ text: String) {
            try? files.createDirectory(atPath: PathTools.parent(of: base + "/" + path)!, withIntermediateDirectories: true)
            files.createFile(atPath: base + "/" + path, contents: Data(text.utf8))
        }
        func git(_ arguments: String...) {
            let process = Process()
            process.executableURL = URL(filePath: tool)
            process.arguments = ["-C", base, "-c", "user.name=T", "-c", "user.email=t@example.com", "-c", "commit.gpgsign=false", "-c", "init.defaultBranch=main"] + arguments
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            try? process.run()
            process.waitUntilExit()
        }
        let long = String(repeating: "a-name-that-goes-on-", count: 12)
        for name in ["src/a.ts", "src/b.ts", "src/" + long + ".ts"] { write(name, "let a = 1\n") }
        write("src/c.ts", FocusStage.old)
        git("init", "-q")
        git("add", "-A")
        git("commit", "-qm", "x")
        // Long lines, which break elsewhere in another width.
        write("src/a.ts", (1...400).map { "export const harbor\($0) = \"" + String(repeating: "word ", count: $0 % 5 * 14) + "\"" }.joined(separator: "\n") + "\n")
        write("src/b.ts", "let a = 2\n")
        write("src/c.ts", FocusStage.new)
        write("src/" + long + ".ts", "let a = 3\n")
        git("add", "src/b.ts")
        for index in 1...60 { write("made/\(index).txt", "x\n") }
    }
}

private struct FocusStage {
    let browser: BrowserWindowController, window: NSWindow
    var list: FileListViewController { browser.list }
    var model: BrowserModel { browser.model }
    var button: FocusButton { browser.sidePreview.focus }
    var item: NSSplitViewItem { browser.sidePreviewItem }
    var isFocused: Bool { browser.sides.isFocused }
    var listWidth: CGFloat { window.layoutIfNeeded(); return browser.scene.sheet.split.splitView.arrangedSubviews[0].frame.width }
    var codeWidth: CGFloat { window.layoutIfNeeded(); return browser.scene.sheet.split.splitView.arrangedSubviews[1].frame.width }
    var clip: NSClipView { browser.sidePreview.code.text.enclosingScrollView!.contentView }
    var fits: Bool {
        window.layoutIfNeeded()
        let split = browser.scene.sheet.split.splitView
        return abs(browser.scene.places.view.frame.width - window.frame.width) < 0.5 && split.convert(split.bounds, to: nil).maxX <= window.frame.width + 0.5
    }

    init(_ browser: BrowserWindowController, _ window: NSWindow) { (self.browser, self.window) = (browser, window) }

    func check(_ what: String, quiet: Bool = false, _ holds: @escaping () -> Bool) async { _ = await SelfTest.check(what, quiet: quiet, holds) }

    func widen(_ width: CGFloat) {
        window.setFrame(NSRect(x: window.frame.minX, y: window.frame.minY, width: width, height: 640), display: true)
        window.layoutIfNeeded()
    }

    func select(_ name: String) { if let item = model.items.first(where: { $0.name == name }) { list.selectForTest(item.key) } }

    /// In the list of changes, with one file on show, and not focused.
    func begin(_ name: String = "a.ts") async {
        if model.changes == nil { model.showChanges(.sinceCommit) }
        await check("(focus: the changes)", quiet: true) { model.changes?.isRunning == false && model.items.contains { $0.name == name } }
        select(name)
        window.makeFirstResponder(list.keyboardView)
        await check("(focus: one of them)", quiet: true) { !isFocused && list.selectedItems.map(\.name) == [name] && (item.isCollapsed || browser.sidePreview.title.stringValue == SmallFile.displayable(name)) }
    }

    var nameFills: Bool {
        window.layoutIfNeeded()
        return abs(list.table.tableColumns[0].width + 20 + list.table.intercellSpacing.width - (list.table.enclosingScrollView?.contentSize.width ?? 0)) < 1
    }

    /// Every part that must come back.
    struct Form: Equatable {
        var hasSidebar: Bool, hasPreview: Bool, preview: Int, list: Int, name: Int, header: Bool, columns: [String], project: Bool, bar: Int, foot: Int
    }
    var form: Form {
        window.layoutIfNeeded()
        let table = list.table
        return Form(
            hasSidebar: !browser.scene.places.isSidebarHidden, hasPreview: !item.isCollapsed, preview: item.isCollapsed ? 0 : Int(codeWidth.rounded()), list: Int(listWidth.rounded()),
            name: Int(table.tableColumns[0].width.rounded()), header: table.headerView != nil && table.headerView?.isHidden == false, columns: table.tableColumns.filter { !$0.isHidden }.map(\.identifier.rawValue),
            project: list.projectBar.window != nil && !list.projectBar.isHidden, bar: Int(list.changesBar.frame.height), foot: Int(list.pathBar.frame.height))
    }

    // MARK: In and out

    func thereAndBack() async {
        await begin()
        await check("focus: a list of changes has the button, which says what it does and its shortcut") {
            !button.isHiddenOrHasHiddenAncestor && button.toolTip?.contains("⌘E") == true && button.accessibilityLabel() == "Focused Layout" && button.state == .off
        }
        // Narrower than it will be in the focused layout.
        list.table.tableColumns[0].width = 170
        let before = form
        // Somewhere in the middle of the code, and of the list.
        scrollCode(3000)
        let first = place
        SelfTest.click(button)
        await check("focus: a click gives the code nearly everything, \(Int(codeWidth)) of \(Int(window.frame.width)), and the list \(Int(listWidth))") {
            isFocused && browser.scene.places.isSidebarHidden && !item.isCollapsed && abs(listWidth - PreviewShare.usualFocusedList) < 1 && codeWidth > window.frame.width * 0.8 && fits
        }
        await check("focus: the button is lit, and says how to leave") { button.state == .on && button.toolTip?.contains("Leave") == true }
        let table = list.table
        await check("focus: the list has names, folders and letters only, still in groups") {
            table.headerView == nil && table.tableColumns.filter { !$0.isHidden }.map(\.identifier.rawValue) == ["name"] && list.projectBar.window == nil && !list.changesBar.isHidden && table.numberOfRows > model.items.count
        }
        await check("focus: a name has all of the width") { nameFills }
        await check("focus: the same file, and the same line at the top") { list.selectedItems.map(\.name) == ["a.ts"] && browser.sidePreview.title.stringValue == "a.ts" && line(first) != nil && line(place) == line(first) }
        await SelfTest.press(SelfTest.down)
        await check("focus: the arrow keys go on to the next file") { list.selectedItems.first.map { $0.name != "a.ts" && browser.sidePreview.title.stringValue == $0.name } == true }
        await SelfTest.press(SelfTest.up)
        await check("(focus: and back)", quiet: true) { browser.sidePreview.title.stringValue == "a.ts" }
        scrollCode(2000)
        let second = place
        SelfTest.click(button)
        await check("focus: a second click brings everything back as it was: \(form)\(form == before ? "" : ", not \(before)")") { !isFocused && form == before && button.state == .off }
        await check("focus: with the same line at the top") { line(second) != nil && line(place) == line(second) }

        // There and back without doing anything else: exactly the same place.
        scrollCode(3000)
        let third = place
        await SelfTest.press("e", .command)
        await check("focus: Cmd-E does the same") { isFocused }
        await check("focus: and its menu item is ticked") {
            guard let found = SelfTest.menuItem(for: "e", .command) else { return false }
            return browser.validateMenuItem(found) && found.state == .on
        }
        await SelfTest.press("e", .command)
        await check("focus: and back, to exactly the same place in the code (\(String(describing: place)))") { !isFocused && form == before && third != nil && place == third }
    }

    func scrollCode(_ y: CGFloat) {
        let text = browser.sidePreview.code.text
        // Lines are laid out only where somebody looks, and until then their places are a guess that moves.
        if let container = text.textContainer { text.layoutManager?.ensureLayout(for: container) }
        clip.scroll(to: NSPoint(x: 0, y: y))
        clip.enclosingScrollView?.reflectScrolledClipView(clip)
    }
    var place: TextPlace? { window.layoutIfNeeded(); return browser.sidePreview.code.text.place }
    /// A line is broken elsewhere in another width, so what counts is the whole one.
    func line(_ place: TextPlace?) -> NSRange? { place.map { (browser.sidePreview.code.text.string as NSString).lineRange(for: NSRange(location: $0.letter, length: 0)) } }

    // MARK: With the arrows that discard one change

    /// Twelve changes, some of them in long lines.
    static let old = (1...240).map { "line \($0)\n" }.joined()
    static let new = (1...240).map { $0 % 20 == 5 ? "changed \($0) " + String(repeating: "word ", count: $0 % 3 * 30) + "\n" : "line \($0)\n" }.joined()

    func discarding(_ path: String) async {
        let view = browser.sidePreview, center = OperationCenter.shared
        func read() -> String? { FileManager.default.contents(atPath: path).map { String(decoding: $0, as: UTF8.self) } }
        func arrows() -> [DiscardArrow] { window.layoutIfNeeded(); return view.code.arrows.isHiddenOrHasHiddenAncestor ? [] : view.code.arrows.arrows }
        func inWindow(_ view: NSView) -> NSRect { view.convert(view.bounds, to: nil) }
        func top() -> String? { line(place).map { (view.code.text.string as NSString).substring(with: $0) } }
        await begin("c.ts")
        let before = form
        await check("(focus: arrows beside the list)", quiet: true) { arrows().count > 1 }
        browser.toggleFocus(nil)
        await check("focus: the arrows that discard a change are at the right edge, below the button and whole") {
            let code = inWindow(view.code), heading = inWindow(button)
            return isFocused && arrows().count > 1 && arrows().allSatisfy { arrow in
                let own = inWindow(arrow)
                return code.contains(own) && code.maxX - own.maxX < 12 && !own.intersects(heading) && own.maxY <= heading.minY
            }
        }
        // As far up as one can get: its change goes out of sight at the top.
        if let first = arrows().first {
            scrollCode(first.frame.midY)
            await check("focus: also one whose change scrolls away, and a click reaches it") {
                guard let arrow = arrows().first, let frame = window.contentView?.superview else { return false }
                let own = inWindow(arrow)
                return inWindow(view.code).minY <= own.minY && !own.intersects(inWindow(button)) && (own.maxY > inWindow(view.code).maxY || frame.hitTest(frame.convert(NSPoint(x: own.midX, y: own.midY), from: nil)) === arrow)
            }
        }
        scrollCode(700)
        await check("(focus: further down)", quiet: true) { arrows().count > 1 && top() != nil }
        guard let last = arrows().last, case .diff(let diff, _, _)? = view.content else { return }
        let above = top(), changed = diff.lines[last.lines].first { $0.kind == .added }?.text ?? "", number = changed.split(separator: " ").dropFirst().first ?? ""
        let less = Self.new.replacingOccurrences(of: changed + "\n", with: "line \(number)\n")
        SelfTest.click(last)
        await check("focus: a click on an arrow discards that change only, and the layout stays") { center.active.isEmpty && less != Self.new && read() == less && isFocused && list.selectedItems.map(\.name) == ["c.ts"] && fits }
        await check("focus: with the same line at the top (\(top() ?? "none")), and the way back below") { top() == above && !view.discarded.isHidden && !view.discarded.undo.isHidden && inWindow(view).contains(inWindow(view.discarded.undo)) }
        SelfTest.click(view.discarded.undo)
        await check("focus: Undo there brings it back") { center.active.isEmpty && read() == Self.new && isFocused && view.discarded.isHidden && arrows().contains { $0.lines == last.lines } && top() == above }
        SelfTest.click(arrows().last)
        await check("(focus: discarded again)", quiet: true) { center.active.isEmpty && read() == less && !view.discarded.isHidden && top() == above }

        // The bubble itself needs a window on the screen. What is in it takes Escape for itself.
        let bubble = CommentEditor.windowForPicture(about: "Line 1", discard: "Discard Line")
        func all(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(all) }
        bubble.makeFirstResponder(bubble.contentView.map(all)?.first { ($0 as? NSTextField)?.isEditable == true })
        let field = (bubble.firstResponder as? NSTextView)?.delegate as? NSTextField, editor = bubble.firstResponder as? NSTextView
        await check("focus: Escape in the bubble of a comment is only for the bubble") {
            guard let field, let editor else { return false }
            return field.delegate?.control?(field, textView: editor, doCommandBy: #selector(NSResponder.cancelOperation(_:))) == true && isFocused && model.changes != nil
        }
        bubble.close()

        await SelfTest.press("\u{1b}")
        await check("focus: Escape after discarding leaves the layout, at the same line (\(top() ?? "none"), not \(above ?? "none"))") { !isFocused && form == before && top() == above }
        await SelfTest.press("z", .command)
        await check("focus: and Cmd-Z still brings the change back") { center.active.isEmpty && read() == Self.new && !isFocused }
        await check("(focus: all arrows again)", quiet: true) { arrows().count > 1 && view.discarded.isHidden }
        await SelfTest.press("\u{1b}")
        await check("(focus: the folder after discarding)", quiet: true) { model.changes == nil }
    }

    // MARK: Escape, one step at a time

    func escapes() async {
        await begin()
        let before = form
        await SelfTest.press("e", .command)
        await check("(focus: on)", quiet: true) { isFocused }
        await SelfTest.press("\u{1b}")
        await check("focus: Escape only leaves the layout") { !isFocused && model.changes != nil && form == before }
        await SelfTest.press("\u{1b}")
        await check("focus: a second one leaves the list of changes") { model.changes == nil }

        await begin()
        await SelfTest.press("e", .command)
        await SelfTest.press("f", .command)
        await check("(focus: a filter)", quiet: true) { isFocused && !list.filterBar.isHidden && window.firstResponder is NSTextView }
        await check("focus: the filter fits above the narrow list") { fits && abs(listWidth - PreviewShare.usualFocusedList) < 1 && list.filterBar.field.frame.width >= 80 }
        await SelfTest.press("\u{1b}")
        await check("focus: Escape closes a filter first") { isFocused && list.filterBar.isHidden && model.changes != nil }
        window.makeFirstResponder(browser.sidePreview.code.text)
        await check("(focus: the keyboard is in the code)", quiet: true) { window.firstResponder === browser.sidePreview.code.text }
        await SelfTest.press("\u{1b}")
        await check("focus: with the keyboard in the code, Escape leaves the layout, too") { !isFocused && model.changes != nil && list.hasKeyboard }
        await SelfTest.press("e", .command)
        browser.togglePreview(nil)
        await check("(focus: the preview over the window)", quiet: true) { browser.previewPanel.isVisible }
        await check("focus: what lies over the window closes first") { list.table.onCancel?() == true && !browser.previewPanel.isVisible && isFocused }
        browser.endFocus()
    }

    // MARK: Leaving the list of changes

    func otherWaysOut(_ base: String) async {
        await begin()
        model.endChanges()
        await check("(focus: the folder)", quiet: true) { model.changes == nil }
        let folder = form
        let ways: [(String, () -> Void)] = [
            ("Done", { SelfTest.click(list.changesBar.done) }),
            ("another folder", { model.open(base + "/src") }),
            ("the command for changes", { browser.toggleChanges(nil) }),
        ]
        for (name, leave) in ways {
            await begin()
            browser.toggleFocus(nil)
            await check("(focus: before \(name))", quiet: true) { isFocused && list.isNarrow }
            leave()
            await check("focus: \(name) ends it, and the folder has its usual form") { !isFocused && !list.isNarrow && model.changes == nil && button.isHidden && form.hasSidebar && form.preview == folder.preview && form.header && form.foot == 30 }
            if model.path != base { model.open(base) }
            await check("(focus: at home)", quiet: true) { model.path == base && model.phase == .ready }
        }
        // Changes are always a list. The other view is for the folder, afterwards.
        for (name, style) in [("icons", FolderStyle.icons), ("columns", .columns)] {
            await begin()
            browser.toggleFocus(nil)
            browser.setStyle(style)
            await check("focus: \(name) are for the folder, and the layout stays with the list of changes") { isFocused && model.changes != nil && list.keyboardView === list.table && fits }
            await SelfTest.press("\u{1b}")
            await SelfTest.press("\u{1b}")
            await check("focus: and after two Escapes the folder has its \(name)") { !isFocused && !list.isNarrow && model.changes == nil && (style == .icons ? list.showsIcons : list.showsColumns) && form.hasSidebar }
            browser.setStyle(.list)
            await check("(focus: a list again)", quiet: true) { list.style == .list && model.phase == .ready }
        }
        await begin()
        browser.toggleFocus(nil)
        browser.showAsStorage(nil)
        await check("focus: so does Storage") { !isFocused && !list.isNarrow && !browser.scene.places.isSidebarHidden }
        browser.showAsList(nil)
        await check("(focus: and the list after it)", quiet: true) { list.keyboardView === list.table && model.path == base && model.phase == .ready }
    }

    // MARK: What was hidden before

    func withoutPreview() async {
        browser.toggleSidePreview(nil)
        browser.toggleSidebar(nil)
        await begin()
        let before = form
        await check("(focus: neither is there)", quiet: true) { !before.hasPreview && !before.hasSidebar && !Settings.showsPreview }
        await SelfTest.press("e", .command)
        await check("focus: without a preview, the command shows it") { isFocused && !item.isCollapsed && browser.sidePreview.title.stringValue == "a.ts" && abs(listWidth - PreviewShare.usualFocusedList) < 1 }
        await check("focus: and the setting stays off") { !Settings.showsPreview }
        await SelfTest.press("\u{1b}")
        await check("focus: afterwards neither is there, as before: \(form)") { !isFocused && form == before }
        browser.toggleSidebar(nil)
        browser.toggleSidePreview(nil)
        await check("(focus: both again)", quiet: true) { form.hasSidebar && form.hasPreview && Settings.showsPreview }
    }

    func sidebarAndPreview() async {
        await begin()
        browser.toggleFocus(nil)
        browser.toggleSidebar(nil)
        await check("focus: who asks for the sidebar gets it, and leaves the layout") { !isFocused && form.hasSidebar && form.hasPreview && model.changes != nil }
        browser.toggleFocus(nil)
        browser.toggleSidePreview(nil)
        await check("focus: who hides the preview leaves the layout, too, without a preview") { !isFocused && !form.hasPreview && form.hasSidebar && !Settings.showsPreview }
        browser.toggleSidePreview(nil)
        browser.toggleFocus(nil)
        guard let split = browser.scene.sheet.split.splitView as? GripSplitView else { return }
        split.setPosition(320, ofDividerAt: 0)
        split.onDrag?()
        await check("focus: the narrow list can be dragged wider, which chooses no width of the preview") { abs(listWidth - 320) < 1 && Settings.previewShare == 0.4 }
        widen(1000)
        await check("focus: that stays while the window changes") { isFocused && abs(listWidth - 320) < 1 && fits }
        widen(1300)
        split.onFit?()
        await check("focus: a double click makes it narrow again") { abs(listWidth - PreviewShare.usualFocusedList) < 1 && Settings.previewShare == 0.4 }
        browser.endFocus()
    }

    // MARK: Narrow windows

    func narrow() async {
        for width in [735, 580] as [CGFloat] {
            widen(width)
            await begin()
            // The preview follows the window a moment later.
            await check("(focus: \(Int(width)) wide)", quiet: true) { !form.hasPreview || abs(codeWidth - PreviewShare.besideList(Settings.previewShare, in: browser.scene.sheet.split.splitView.bounds.width)) < 2 }
            let before = form
            browser.toggleFocus(nil)
            await check("focus: \(Int(width)) wide, the code has \(Int(codeWidth)) and the list \(Int(listWidth))") {
                isFocused && window.frame.width == width && fits && codeWidth > listWidth && listWidth >= PreviewShare.focusedLists.lowerBound - 1
            }
            await check("focus: \(Int(width)) wide, the letters are at the end of their rows (\(Int(list.table.tableColumns[0].width)) of \(Int(list.table.enclosingScrollView?.contentSize.width ?? 0)))") { nameFills }
            browser.toggleFocus(nil)
            await check("focus: \(Int(width)) wide, back as it was: \(form)\(form == before ? "" : ", not \(before)")") { !isFocused && form == before && window.frame.width == width }
        }
        // As in the app itself, where macOS remembers the columns.
        let table = list.table, saved = "NSTableView Columns v3 fxer-focus-check"
        table.autosaveName = "fxer-focus-check"
        table.autosaveTableColumns = true
        widen(1300)
        table.tableColumns[0].width -= 30
        await check("(focus: remembered columns)", quiet: true) { UserDefaults.standard.object(forKey: saved) != nil && form.hasSidebar && form.hasPreview && abs(codeWidth - PreviewShare.besideList(Settings.previewShare, in: browser.scene.sheet.split.splitView.bounds.width)) < 2 }
        let remembered = UserDefaults.standard.object(forKey: saved) as? NSObject, wide = form
        browser.toggleFocus(nil)
        widen(1200)
        await check("focus: the narrow list isn’t what macOS remembers of the columns") { isFocused && UserDefaults.standard.object(forKey: saved) as? NSObject == remembered }
        widen(1300)
        browser.toggleFocus(nil)
        await check("focus: and they come back, to be remembered again: \(form)\(form == wide ? "" : ", not \(wide)")") { form == wide && table.autosaveTableColumns }
        table.autosaveTableColumns = false
        table.autosaveName = nil
        UserDefaults.standard.removeObject(forKey: saved)
        // Entered in a wide window and left in a narrow one, and the other way round.
        browser.toggleFocus(nil)
        widen(1300)
        browser.toggleFocus(nil)
        await check("focus: with more room than before, both are back") { form.hasSidebar && form.hasPreview && fits }
        browser.toggleFocus(nil)
        widen(735)
        browser.toggleFocus(nil)
        await check("focus: with less, one of them makes room, as always") { !form.hasSidebar && form.hasPreview && fits && window.frame.width == 735 }
        widen(1300)
        await check("(focus: wide)", quiet: true) { form.hasSidebar && form.hasPreview }
        guard let long = model.items.first(where: { $0.name.count > 200 }) else { return await check("(focus: a long name)", quiet: true) { false } }
        await begin(long.name)
        browser.toggleFocus(nil)
        await check("focus: a name of \(long.name.count) letters widens nothing, and the button stays") { fits && abs(listWidth - PreviewShare.usualFocusedList) < 1 && button.visibleRect.contains(button.bounds) && button.bounds.width > 20 }
        browser.endFocus()
        model.endChanges()
    }

    // MARK: Finishing a review

    func review(_ base: String) async {
        let files = FileManager.default, bar = list.changesBar
        try? files.createDirectory(atPath: base, withIntermediateDirectories: true)
        for name in ["one.ts", "two.ts", "three.ts"] { files.createFile(atPath: base + "/" + name, contents: Data("let a = 1\n".utf8)) }
        model.open(base)
        await check("(focus: a folder)", quiet: true) { model.path == base && model.phase == .ready }
        model.showChanges(.sinceLooked)
        browser.keepTrack(nil)
        await check("(focus: tracked)", quiet: true) { model.kept?.look != nil && list.shownState == .allSeen }
        browser.toggleFocus(nil)
        await check("focus: with nothing to review it fits as well") { isFocused && fits && abs(listWidth - PreviewShare.usualFocusedList) < 1 }
        for name in ["one.ts", "two.ts", "three.ts"] { files.createFile(atPath: base + "/" + name, contents: Data("let a = 2\n".utf8)) }
        await check("(focus: three changes)", quiet: true) { model.items.count == 3 }
        select("one.ts")
        func whole(_ buttons: [NSView]) -> Bool {
            window.layoutIfNeeded()
            return buttons.allSatisfy { !$0.isHiddenOrHasHiddenAncestor && $0.frame.width >= $0.intrinsicContentSize.width - 0.5 && bar.bounds.contains($0.frame) }
                && !buttons.indices.contains { one in buttons.indices.contains { $0 > one && buttons[$0].frame.intersects(buttons[one].frame) } }
        }
        await check("focus: Keep, Keep All and Done are there and whole") { whole([bar.choice, bar.keep, bar.seen, bar.done]) }
        SelfTest.click(bar.keep)
        await check("focus: Keep takes one file off the list and goes on to the next") { model.items.count == 2 && list.selectedItems.count == 1 && isFocused }
        await check("focus: with the way back it takes more lines, and nothing is squeezed") { whole([bar.choice, bar.keep, bar.seen, bar.unsee, bar.done]) }
        bar.show(.sinceLooked, of: [(.sinceCommit, 1234), (.sinceLooked, 1234), (.answers, 12)], note: "", count: 1234, marked: 1234, comments: 12)
        await check("focus: nor with everything there can be, at the least width, too") {
            guard let split = browser.scene.sheet.split.splitView as? GripSplitView else { return false }
            split.setPosition(PreviewShare.focusedLists.lowerBound, ofDividerAt: 0)
            return whole([bar.keep, bar.seen, bar.comments, bar.done]) && bar.unsee.frame.maxX <= bar.bounds.maxX && fits
        }
        await check("focus: there the switch names the one that is chosen, and the others have a symbol") {
            bar.choice.intrinsicContentSize.width <= bar.choice.frame.width && bar.choice.label(forSegment: 1) == "To Review" && bar.choice.image(forSegment: 0) != nil && bar.choice.image(forSegment: 1) == nil
        }
        await check("focus: and the letters are at the end of their rows") { nameFills }
        await SelfTest.everyButton("the focused layout", window, atLeast: 10)
        list.updateBars()
        SelfTest.click(bar.seen)
        await check("focus: Keep All finishes it") { model.items.isEmpty && list.shownState == .allSeen && isFocused }
        SelfTest.click(bar.done)
        await check("focus: and Done goes back to the folder") { !isFocused && model.changes == nil && form.hasSidebar }
        Looking.shared.scriptedAnswer = { true }
        browser.stopKeepingTrack(nil)
        await check("(focus: no longer tracked)", quiet: true) { model.kept == nil }
        Looking.shared.scriptedAnswer = nil
    }
}
#endif
