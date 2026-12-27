#if DEBUG || FXER_TOOLS
import AppKit
import FXCore

/// Columns in a narrow window, where the first ones are folded to strips: whatever brings the keyboard to one, it opens, once.
extension SelfTest {
    static func foldedColumns(_ browser: BrowserWindowController, _ base: String) async {
        guard let window = browser.window else { return }
        let files = FileManager.default, model = browser.model, list = browser.list, view = list.columns
        for path in ["a/one/deep/x.txt", "a/two.txt", "a/a name long enough to need a wider column than the others do.txt", "b/index.js", "c.txt"] {
            try? files.createDirectory(atPath: PathTools.parent(of: base + "/" + path)!, withIntermediateDirectories: true)
            files.createFile(atPath: base + "/" + path, contents: Data("x\n".utf8))
        }
        let usual = list.style, frame = window.frame
        defer { list.setStyle(usual); window.setFrame(frame, display: false) }
        // Columns begin where they began before, above all of this. That is right, and with a screen it has happened by now.
        list.setStyle(.columns)
        model.open(PathTools.parent(of: base)!)
        await check("(folded columns: they begin further up)", quiet: true) { model.phase == .ready && view.panes.contains { $0.path == model.path } }
        // From a folder that is nowhere near, they begin anew.
        let root = PathTools.parent(of: PathTools.parent(of: base)!)!, elsewhere = PathTools.parent(of: root)! + "/elsewhere"
        try? files.createDirectory(atPath: elsewhere, withIntermediateDirectories: true)
        model.open(elsewhere)
        await check("(folded columns: they begin anew)", quiet: true) { model.phase == .ready && view.panes.map(\.path) == [elsewhere] }
        func widen(to width: CGFloat) {
            window.setFrame(NSRect(x: window.frame.minX, y: window.frame.minY, width: window.frame.width + width - view.bounds.width, height: window.frame.height), display: false)
            window.layoutIfNeeded()
        }
        func hasKeyboard() -> Bool { window.firstResponder === list.table && !list.table.isHiddenOrHasHiddenAncestor }
        func isFolded() -> Bool { view.panes.count > 1 && view.panes[0].isStrip && !view.panes[1].isStrip }
        /// A file is selected in the second column, and the first is a strip.
        func start(_ what: String, width: CGFloat = 834) async {
            widen(to: width)
            model.open(base, selecting: ["a"])
            await check("(folded columns, \(what): the first folder)", quiet: true) { model.path == base && model.phase == .ready && view.panes.count == 2 && view.panes[1].rows.count == 3 }
            model.open(base + "/a", selecting: ["two.txt"])
            window.makeFirstResponder(list.table)
            await check("(folded columns, \(what))", quiet: true) { model.path == base + "/a" && model.phase == .ready && list.selectedItems.map(\.name) == ["two.txt"] && isFolded() == (width < 1000) && hasKeyboard() }
        }
        func arrived(_ names: [String] = ["a"]) -> Bool { model.path == base && model.phase == .ready && list.selectedItems.map(\.name) == names && hasKeyboard() && !view.panes[0].isStrip }

        await start("the keyboard goes to its table")
        window.makeFirstResponder(view.panes[0].table)
        if let row = view.panes[0].rows.firstIndex(where: { $0.item?.name == "b" }) { view.panes[0].table.selectRowIndexes([row], byExtendingSelection: false) }
        await check("folded column: the keyboard in its table opens it, and a selection holds") { arrived(["b"]) }
        await start("a click")
        // As on a small display, such as that of GitHub's Macs. A window on the screen can't be larger than it.
        if isHidden {
            window.setFrame(NSRect(x: window.frame.minX, y: window.frame.minY, width: window.frame.width, height: (NSScreen.screens.map(\.frame.height).max() ?? 1000) + 400), display: false)
            window.layoutIfNeeded()
        }
        let size = window.frame.size
        let strip = view.panes[0].strip, opens = strip.onOpen
        var opened = 0
        strip.onOpen = { opened += 1 }
        // The window's edge is the first few points, and the divider the last.
        for point in grid(strip, 5, 9, within: strip.bounds.insetBy(dx: 8, dy: 8)).flatMap(\.self) { click(at: point, in: window) }
        strip.onOpen = opens
        await check("folded column: all of it takes a click, \(opened) of 45") { opened == 45 }
        if isHidden { await check("folded column: and the window is as large as before, also when the display isn’t") { window.frame.size == size } }
        click(strip)
        await check("folded column: a click opens it") { arrived() }
        await start("the left arrow")
        await press(left)
        await check("folded column: the left arrow opens it") { arrived() }
        await start("Tab")
        window.selectNextKeyView(nil)
        print("      folded column: Tab leads to \(window.firstResponder.map { "\(Swift.type(of: $0))" } ?? "nothing"), in \(PathTools.name(of: model.path))")
        await check("folded column: Tab leads to something that is on show") { (window.firstResponder as? NSView)?.isHiddenOrHasHiddenAncestor != true }
        await start("Shift-Tab")
        window.selectPreviousKeyView(nil)
        print("      folded column: Shift-Tab leads to \(window.firstResponder.map { "\(Swift.type(of: $0))" } ?? "nothing"), in \(PathTools.name(of: model.path))")
        await check("folded column: Shift-Tab, too") { (window.firstResponder as? NSView)?.isHiddenOrHasHiddenAncestor != true }
        await start("Back")
        browser.goBack(nil)
        await check("folded column: Back opens it") { arrived() }
        await start("a drop")
        let drag = StandInDrag(paths: [base + "/a/two.txt"], mask: .every)
        _ = view.panes[0].strip.validate?(drag)
        await check("folded column: a drag above it opens nothing at once") { model.path == base + "/a" && isFolded() }
        view.panes[0].strip.onDragEnd?()

        // It folds while the keyboard is in it, or right after.
        await start("a narrower window", width: 1300)
        window.makeFirstResponder(view.panes[0].table)
        widen(to: 834)
        await check("folded column: made narrower while the first has the keyboard") { model.path == base && hasKeyboard() }
        await start("narrower first", width: 1300)
        widen(to: 834)
        await check("folded column: made narrower while the second has it") { model.path == base + "/a" && isFolded() && hasKeyboard() }
        for width in [600, 420, 834, 1300] as [CGFloat] { widen(to: width) }
        await check("folded column: and wide again") { model.path == base + "/a" && !isFolded() && hasKeyboard() }
    }
}
#endif
