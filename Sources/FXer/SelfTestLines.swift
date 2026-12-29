#if DEBUG || FXER_TOOLS
import AppKit
import FXCore

/// Discarding only some lines of a change: the arrows, the bubble's button, the command, and Undo below the lines.
extension SelfTest {
    static func discardingLines(_ browser: BrowserWindowController, _ base: String) async {
        let files = FileManager.default, model = browser.model, list = browser.list, center = OperationCenter.shared, looking = Looking.shared
        let old = (1...30).map { "line \($0)\n" }.joined()
        let new = old.replacingOccurrences(of: "line 3\n", with: "THREE\nand more\n").replacingOccurrences(of: "line 20\n", with: "TWENTY\n")
        func write(_ name: String, _ text: String) { files.createFile(atPath: base + "/" + name, contents: Data(text.utf8)) }
        func read(_ name: String) -> String? { files.contents(atPath: base + "/" + name).map { String(decoding: $0, as: UTF8.self) } }
        func still() -> Bool { center.active.isEmpty }
        try? files.createDirectory(atPath: base, withIntermediateDirectories: true)
        write("a.txt", old)
        write("b.txt", "one\n")
        model.open(base)
        await check("(lines: the folder)", quiet: true) { model.path == base && model.phase == .ready }
        browser.toggleLooked(nil)
        browser.keepTrack(nil)
        await check("(lines: kept)", quiet: true) { model.kept?.look != nil && model.items.isEmpty }
        write("a.txt", new)
        write("b.txt", "two\n")
        await check("(lines: two files changed)", quiet: true) { model.items.map(\.name) == ["a.txt", "b.txt"] }
        await check("every preview of the window can discard lines") { [browser.sidePreview, browser.previewPanel.preview, list.columnPreview].allSatisfy { $0.onDiscard != nil } }

        // One of its own, because the window's may be folded away, and then has no arrows to click.
        let view = PreviewView()
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 500, height: 640), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = view
        view.onDiscard = { [weak browser, weak view] in if let view { browser?.discard($0, from: view) } }
        func arrows() -> [DiscardArrow] { view.layoutSubtreeIfNeeded(); return view.code.arrows.isHidden ? [] : view.code.arrows.arrows }
        /// The window's own does this by itself.
        func look(_ name: String, _ count: Int) async {
            if let item = model.items.first(where: { $0.name == name }) { list.selectForTest(item.key) }
            view.show(list.selectedItems.first, in: nil, reviewed: base)
            await check("(lines: \(name) with \(count))", quiet: true) {
                view.show(list.selectedItems.first, in: nil, reviewed: base)
                return list.selectedItems.map(\.name) == [name] && arrows().count == count
            }
        }
        await look("a.txt", 2)
        guard case .diff(let diff, _, _) = view.content, let first = arrows().first, arrows().count == 2 else { _ = await check("lines: a difference with two arrows") { false }; return }
        await check("each change has an arrow in its first line, at the right edge and nowhere else") {
            zip(arrows(), diff.changes).allSatisfy { arrow, change in
                let row = view.code.numbers.convert(view.code.reveal(change.lowerBound), to: view.code), place = arrow.convert(arrow.bounds, to: view.code)
                return arrow.lines == change && abs(place.midY - row.midY) < 3 && view.code.bounds.maxX - place.maxX < 12 && place.width < 24
            }
        }
        await check("beside the arrow, a click still reaches the text") {
            let arrow = first.convert(first.bounds, to: view), point = NSPoint(x: arrow.minX - 30, y: arrow.midY)
            return view.hitTest(view.convert(point, to: view.superview))?.isDescendant(of: view.code.text) == true
        }
        first.point(true)
        await check("with the pointer on it, it says what it does, inside the window") { first.title == "Discard" && first.frame.width > 40 && view.code.arrows.bounds.contains(first.frame) }
        first.point(false)
        await everyButton("a difference", window, atLeast: 2)

        click(first)
        await check("a click on an arrow puts back that change only") { still() && read("a.txt") == new.replacingOccurrences(of: "THREE\nand more\n", with: "line 3\n") }
        await check("and says so below, with the way back") { !view.discarded.isHidden && view.discarded.words.stringValue == "Change discarded" && !view.discarded.undo.isHidden && view.discarded.frame.height == Theme.noticeBar }
        await look("a.txt", 1)
        await check("(lines: the bar stays with its file)", quiet: true) { !view.discarded.isHidden }
        view.layoutSubtreeIfNeeded()
        click(view.discarded.undo)
        await check("Undo there brings it back, and the bar goes") { still() && read("a.txt") == new && view.discarded.isHidden }
        await look("a.txt", 2)

        guard case .diff(let again, _, _) = view.content, let more = again.lines.firstIndex(where: { $0.text == "and more" }), let same = again.lines.firstIndex(where: { $0.kind == .context }) else { return }
        await check("the bubble offers it for lines that changed, and not for others") {
            view.discardForTest(more...more, presses: false) == "Discard Line" && view.discardForTest(same...more, presses: false) == "Discard Lines" && view.discardForTest(same...same, presses: false) == nil
        }
        await check("the command needs a selection") { view.discardObstacle == "Select some lines in the preview first" }
        view.code.text.setSelectedRange((view.code.text.string as NSString).range(of: "and more"))
        await check("(lines: selected)", quiet: true) { view.discardObstacle == nil }
        view.discardSelected()
        await check("then only the selected line goes") { still() && read("a.txt") == new.replacingOccurrences(of: "and more\n", with: "") && view.discarded.words.stringValue == "1 line discarded" }
        await press("z", .command)
        await check("Cmd-Z takes that back, too") { still() && read("a.txt") == new && view.discarded.isHidden }
        await look("a.txt", 2)

        // An agent works on while somebody looks at what it did.
        write("a.txt", new + "news\n")
        click(arrows().first)
        await check("a file that just changed is left alone, and it says so") { still() && read("a.txt") == new + "news\n" && view.discarded.words.stringValue.contains("Nothing was discarded") && view.discarded.undo.isHidden }
        await look("a.txt", 3)

        await look("b.txt", 1)
        click(arrows().first)
        await check("with its last change gone, a file leaves the list, and the next one is selected") { still() && read("b.txt") == "one\n" && model.items.map(\.name) == ["a.txt"] && list.selectedItems.map(\.name) == ["a.txt"] }
        view.show(list.selectedItems.first, in: nil, reviewed: base)
        await check("Undo is still there then") { arrows().count == 3 && !view.discarded.isHidden }
        view.stop()
        browser.toggleLooked(nil)
        looking.scriptedAnswer = { true }
        browser.stopKeepingTrack(nil)
        await check("(lines: tracked no more)", quiet: true) { looking.folders.isEmpty && model.changes == nil }
        looking.scriptedAnswer = nil
    }
}
#endif
