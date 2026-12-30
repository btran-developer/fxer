#if DEBUG || FXER_TOOLS
import AppKit
import FXCore

/// The bar of a chosen row is whole, also in a row that scrolled away and is used again. AppKit gives such a row a layer of its own, which can cover what the row draws.
/// Judged by the colour in the middle of the bar, because its ends stayed in sight.
extension SkyCheck {
    static func bars(_ browser: BrowserWindowController, in root: String) async {
        browser.showAsList(nil)
        browser.model.open(root)
        await check("bars: the folder is there") { browser.model.phase == .ready && browser.list.table.numberOfRows > 40 }
        let table = browser.list.table, name = "\(Settings.theme.title): "
        guard await scrollsAway(table, name + "the list") else { return }
        for row in 0..<4 { await isWhole(table, row, true, name + "row \(row + 1) of the list") }
        await isWhole(table, 1, false, name + "a row of the list without the keyboard")
        table.selectRowIndexes([0, 1, 2], byExtendingSelection: false)
        await check(name + "three chosen rows of the list have whole bars", { (0..<3).map { "\(dots(table, $0))" }.joined(separator: ", ") }) { (0..<3).allSatisfy { hasBar(table, $0, true) } }
        table.deselectAll(nil)

        // The colour is AppKit's own, so its end says what the middle should be.
        let target = table.rowView(atRow: 1, makeIfNecessary: false)
        target?.isTargetForDropOperation = true
        await check(name + "a folder of the list with files over it is marked from end to end", { "\(dots(table, 1))" }) {
            let dots = dots(table, 1), page = parts(Theme.page, for: table)
            return dots.count == 4 && dots.allSatisfy { isNear($0, dots[0]) && !isNear($0, page) }
        }
        target?.isTargetForDropOperation = false

        await narrowBars(browser, root + "/sky/repo", name + "the narrow list")
        browser.model.open(root)

        // Ordered in, because only then rows get layers, and unseen.
        let storage = StorageCheck.Page(.disk, width: 780, height: 240), places = storage.view.places
        (storage.window.alphaValue, storage.window.ignoresMouseEvents) = (0, true)
        storage.view.show(.sample(.many))
        storage.window.orderBack(nil)
        try? await Task.sleep(for: .milliseconds(300))
        storage.window.makeFirstResponder(places)
        if await scrollsAway(places, name + "Storage") { for row in 0..<4 { await isWhole(places, row, true, name + "place \(row + 1) in Storage") } }
        storage.window.orderOut(nil)
        StorageCell.picture = { IconProvider.shared.icon(for: $0, whenReady: $1) }
    }

    /// The same rows beside the code in the focused layout, in the project that `weather` left with a conflict.
    private static func narrowBars(_ browser: BrowserWindowController, _ project: String, _ what: String) async {
        let table = browser.list.table
        for index in 1...60 { FileManager.default.createFile(atPath: project + "/new\(index).txt", contents: Data("x\n".utf8)) }
        browser.model.open(project)
        await check("\(what): the project is there") { browser.model.path == project && browser.model.phase == .ready && (browser.model.status?.changes.count ?? 0) > 60 }
        browser.model.showChanges(.sinceCommit)
        await check("\(what): its changes are there") { browser.model.changes != nil && table.numberOfRows > 60 }
        browser.toggleFocus(nil)
        await check("\(what) is beside the code") { browser.sides.isFocused && browser.list.isNarrow }
        // The first row is the title of a group.
        if await scrollsAway(table, what) { for row in [1, 2, 4, 5] { await isWhole(table, row, true, "row \(row + 1) of " + what) } }
        await isWhole(table, 1, false, "a row without the keyboard of " + what)
        browser.toggleFocus(nil)
        await check("\(what) is wide again") { !browser.sides.isFocused && !browser.list.isNarrow }
    }

    /// Down and back up. Without a row that went away and is used again, the rest would show nothing.
    private static func scrollsAway(_ table: NSTableView, _ what: String) async -> Bool {
        guard let scroll = table.enclosingScrollView else { report("\(what): it scrolls", false); return false }
        let clip = scroll.contentView, top = clip.bounds.minY, room = min(600, table.frame.height - clip.bounds.height)
        // Kept here, so that no new view can get the address of an old one.
        var known: [NSTableRowView] = [], gone: [NSTableRowView] = []
        table.deselectAll(nil)
        for y in Array(stride(from: 0, through: room, by: 20)) + Array(stride(from: room, through: 0, by: -20)) + [0] {
            clip.scroll(to: NSPoint(x: 0, y: top + y))
            scroll.reflectScrolledClipView(clip)
            try? await Task.sleep(for: .milliseconds(10))
            table.enumerateAvailableRowViews { view, _ in if !known.contains(view) { known.append(view) } }
            gone += known.filter { ($0.superview == nil || $0.isHidden) && !gone.contains($0) }
        }
        let again = (0..<4).filter { row in table.rowView(atRow: row, makeIfNecessary: false).map(gone.contains) ?? false }
        report("\(what): rows that went away are used again", !again.isEmpty, "none of the first 4, in \(room) points and \(table.numberOfRows) rows; \(gone.count) of \(known.count) went")
        return !again.isEmpty
    }

    private static func isWhole(_ table: NSTableView, _ row: Int, _ hasKeyboard: Bool, _ what: String) async {
        table.selectRowIndexes([row], byExtendingSelection: false)
        await check("\(what) has a whole bar after scrolling", { "\(dots(table, row)), not \(parts(hasKeyboard ? Theme.accent : Theme.chosen, for: table))" }) { hasBar(table, row, hasKeyboard) }
    }

    private static func hasBar(_ table: NSTableView, _ row: Int, _ hasKeyboard: Bool) -> Bool {
        // Only AppKit's own idea of the window in front makes a chosen row strong.
        table.rowView(atRow: row, makeIfNecessary: false)?.isEmphasized = hasKeyboard
        let wanted = parts(hasKeyboard ? Theme.accent : Theme.chosen, for: table), dots = dots(table, row)
        return dots.count == 4 && dots.allSatisfy { isNear($0, wanted) }
    }

    private static func parts(_ colour: NSColor, for view: NSView) -> [Int] {
        var made: [Int] = []
        view.effectiveAppearance.performAsCurrentDrawingAppearance { made = parts(colour) }
        return made
    }

    /// What is in the layers of a row, over the page: at its left end and at three places in the middle, above the words and beside the light that glances off its other end.
    private static func dots(_ table: NSTableView, _ row: Int) -> [[Int]] {
        guard let view = table.rowView(atRow: row, makeIfNecessary: false), let clip = table.enclosingScrollView?.contentView else { return [] }
        table.window?.displayIfNeeded()
        CATransaction.flush()
        let width = Int(view.bounds.width), height = Int(view.bounds.height)
        guard let layer = view.layer, let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue), let data = context.data?.assumingMemoryBound(to: UInt8.self) else { return [] }
        view.effectiveAppearance.performAsCurrentDrawingAppearance { context.setFillColor(Theme.page.cgColor) }
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        layer.render(in: context)
        let seen = min(view.bounds.width, view.convert(clip.bounds, from: clip).maxX)
        return [8, seen * 0.3, seen * 0.5, seen * 0.6].map { x in
            let dot = data + (2 * width + Int(x)) * 4
            return [Int(dot[0]), Int(dot[1]), Int(dot[2])]
        }
    }
}
#endif
