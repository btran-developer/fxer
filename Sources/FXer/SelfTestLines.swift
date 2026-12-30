#if DEBUG || FXER_TOOLS
import AppKit
import FXCore

/// Discarding only some lines of a change: the arrows, the bubble's button, the command, and Undo below the lines.
extension SelfTest {
    static func discardingLines(_ browser: BrowserWindowController, _ base: String) async {
        let looking = Looking.shared, view = PreviewView()
        await discardLines(browser, base, view)
        // Also when it gave up halfway, or everything that follows would fail, too.
        view.stop()
        browser.model.endChanges()
        looking.scriptedAnswer = { true }
        browser.stopKeepingTrack(nil)
        await check("(lines: tracked no more)", quiet: true) { looking.folders.isEmpty && browser.model.changes == nil }
        looking.scriptedAnswer = nil
    }

    private static func discardLines(_ browser: BrowserWindowController, _ base: String, _ view: PreviewView) async {
        let files = FileManager.default, model = browser.model, list = browser.list, center = OperationCenter.shared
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
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 500, height: 640), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = view
        view.onDiscard = { [weak browser, weak view] in if let view { browser?.discard($0, from: view) } }
        func arrows() -> [DiscardArrow] { view.layoutSubtreeIfNeeded(); return view.code.arrows.isHiddenOrHasHiddenAncestor ? [] : view.code.arrows.arrows }
        /// The window's own does this by itself.
        func look(_ name: String, _ count: Int) async {
            await pick(browser, name)
            view.show(list.selectedItems.first, in: nil, reviewed: base)
            var asked = ContinuousClock.now
            await check("(lines: \(name) with \(count))", quiet: true) {
                // The file may have changed since. But whoever asks again stops the answer that is on its way.
                if arrows().count != count, ContinuousClock.now - asked > .milliseconds(700) {
                    view.show(list.selectedItems.first, in: nil, reviewed: base)
                    asked = .now
                }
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
        let wrapped = Settings.wrapsCode, ground = view.code.arrows.ground
        // Or the file that is still being read takes the place of these lines.
        view.stop()
        // One line goes on below its arrow, and has its colour there and none of its words.
        for wraps in [true, false] {
            Settings.wrapsCode = wraps
            view.code.show("short\n" + String(repeating: "W", count: 300) + "\nshort", spans: [], lines: [.init(number: "1"), .init(number: "2", tint: Theme.added), .init(number: "3")], keepsPlace: false, changes: [1...1], onDiscard: { _ in })
            await check(wraps ? "wrapped lines end before the arrows" : "a line that isn't wrapped ends before its arrow, too") {
                // By the numbers, which count from the top as a picture does.
                guard let arrow = arrows().first, ground.isHidden == wraps, let picture = view.code.bitmapImageRepForCachingDisplay(in: view.code.bounds) else { return false }
                view.code.cacheDisplay(in: view.code.bounds, to: picture)
                let place = view.code.numbers.convert(arrow.convert(arrow.bounds, to: nil), from: nil), scale = CGFloat(picture.pixelsWide) / view.code.bounds.width
                guard let plain = picture.colorAt(x: Int((place.minX - 2) * scale), y: Int((place.maxY - 1) * scale))?.usingColorSpace(.sRGB)?.brightnessComponent else { return false }
                func isClear(_ range: ClosedRange<CGFloat>) -> Bool {
                    stride(from: range.lowerBound, through: range.upperBound, by: 0.5).allSatisfy { x in
                        stride(from: place.minY + 3, through: place.maxY - 3, by: 0.5).allSatisfy { y in
                            guard let seen = picture.colorAt(x: Int(x * scale), y: Int(y * scale))?.usingColorSpace(.sRGB) else { return false }
                            // By day and by night: only words are far from the line's own colour.
                            return abs(seen.brightnessComponent - plain) < 0.12
                        }
                    }
                }
                // The words begin at the left, so the picture has them.
                return isClear(place.maxX + 1...view.code.bounds.maxX - 1) && isClear(place.minX + 1...place.minX + 3) && !isClear(place.minX - 80...place.minX - 40)
            }
        }
        Settings.wrapsCode = wrapped
        await look("a.txt", 2)

        click(arrows().first)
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

        // Discarding and Undo put another file in its place, and whoever looks in between finds none.
        try? files.moveItem(atPath: base + "/a.txt", toPath: base + "-aside.txt")
        await check("(lines: a.txt is away)", quiet: true) { model.items.contains { $0.name == "a.txt" && $0.isDeleted } }
        await check("a file that is gone for a moment stays selected") { list.selectedItems.map(\.name) == ["a.txt"] }
        try? files.moveItem(atPath: base + "-aside.txt", toPath: base + "/a.txt")
        await check("(lines: a.txt is back)", quiet: true) { model.items.contains { $0.name == "a.txt" && !$0.isDeleted } }
        await check("also when it is back") { list.selectedItems.map(\.name) == ["a.txt"] }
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
    }
}
#endif
