#if DEBUG || FXER_TOOLS
import AppKit
import FXCore

/// Far down in a file that somebody reads while an agent writes it: the same line stays at the top, and the numbers are those of the lines beside them.
extension SelfTest {
    /// Selects the one that `find` says, once its row is there, and once more if the list was made anew before it counted. A slow Mac shows rows later than it knows of them.
    static func pick(_ browser: BrowserWindowController, _ what: String, _ find: @escaping (BrowserModel) -> FileItem?) async {
        let list = browser.list
        _ = await check("(\(what) selected)", quiet: true) {
            guard let key = find(browser.model)?.key else { return false }
            if list.selectedItems.map(\.key) != [key] { list.selectForTest(key) }
            return list.selectedItems.map(\.key) == [key]
        }
    }
    static func pick(_ browser: BrowserWindowController, _ name: String) async { await pick(browser, name) { $0.items.first { $0.name == name } } }

    /// The line at the top, by its own words and not by its place.
    static func top(_ text: NSTextView) -> String? {
        text.window?.layoutIfNeeded()
        return text.place.map { (text.string as NSString).substring(with: (text.string as NSString).lineRange(for: NSRange(location: $0.letter, length: 0))).split(separator: " ").prefix(2).joined(separator: " ") }
    }
    /// At once, as by a click in the scroll bar, and before macOS has laid out what is above.
    static func scroll(_ text: NSTextView, to part: CGFloat) {
        guard let scroll = text.enclosingScrollView else { return }
        scroll.contentView.scroll(to: NSPoint(x: 0, y: (part * (text.frame.height - scroll.contentView.bounds.height)).rounded()))
        scroll.reflectScrolledClipView(scroll.contentView)
    }

    static func keepingPlace(_ base: String) async {
        let files = FileManager.default, wrapped = Settings.wrapsCode, view = PreviewView(), text = view.code.text
        try? files.createDirectory(atPath: base, withIntermediateDirectories: true)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 420), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = view
        /// Some lines are long. The last one says which version it is.
        func write(_ name: String, _ count: Int, _ version: Int) {
            let gap = name.hasSuffix(".md") ? "\n\n" : "\n"
            let all = (1...count).map { "line \($0) " + ($0 % 20 == 5 ? String(repeating: "word ", count: $0 % 3 * 30) : "") }.joined(separator: gap) + gap + "version \(version)"
            files.createFile(atPath: base + "/" + name, contents: Data(all.utf8))
        }
        func show(_ name: String) { view.show(FolderReader.item(at: base + "/" + name), in: nil) }
        var version = 0
        for wraps in [true, false] {
            Settings.wrapsCode = wraps
            let how = wraps ? "wrapped" : "not wrapped"
            for part in [0.3, 0.95] {
                version += 1
                let name = "\(version).txt"
                write(name, 2_000, 0)
                show(name)
                await check("(place: \(name))", quiet: true) { text.string.hasSuffix("version 0") }
                scroll(text, to: part)
                let above = top(text)
                var wrong: [String] = []
                for new in 1...3 {
                    write(name, 2_000, new)
                    show(name)
                    await check("(place: version \(new))", quiet: true) { text.string.hasSuffix("version \(new)") }
                    if top(text) != above { wrong.append("\(top(text) ?? "the top") at once") }
                    try? await Task.sleep(for: .milliseconds(200))
                    if top(text) != above { wrong.append("\(top(text) ?? "the top") later") }
                }
                await check("a long file that is written again stays at \(above ?? "none"), \(how) \(wrong)") { above != nil && wrong.isEmpty }
            }
            let name = "long-\(wraps).txt"
            write(name, 20_000, 0)
            show(name)
            await check("(place: 20,000 lines)", quiet: true) { text.string.hasSuffix("version 0") }
            scroll(text, to: 0.6)
            await check("far down in 20,000 lines the numbers are those of the lines, \(how)") {
                guard let said = view.code.numberAtTop, let line = top(text) else { return false }
                return line == "line \(said)"
            }
            // Shorter than where somebody was: the end shows, not the beginning, and nothing below it.
            write(name, 100, 1)
            show(name)
            await check("one that got short shows its end, \(how)") {
                let clip = view.code.scroll.contentView.bounds
                return text.string.hasSuffix("version 1") && clip.minY > 0 && abs(clip.maxY - text.frame.maxY) < 1
            }
        }
        write("before.txt", 2_000, 7)
        show("before.txt")
        await check("(place: before.txt)", quiet: true) { text.string.hasSuffix("version 7") }
        scroll(text, to: 0.5)
        write("next.txt", 2_000, 8)
        // Twice, as when news comes while it is still being read.
        show("next.txt")
        show("next.txt")
        await check("another file begins at its top, also when it is asked for twice") { text.string.hasSuffix("version 8") && text.place == nil }
        // Until all is laid out for a new width, what is at the top is a guess. Whoever asks for the place then gets the one that it goes back to.
        Settings.wrapsCode = true
        for count in [2_000, 20_000] {
            write("wide.txt", count, count)
            show("wide.txt")
            await check("(place: wide.txt)", quiet: true) { text.string.hasSuffix("version \(count)") && text.isLaidOut }
            scroll(text, to: 0.6)
            func words() -> String? {
                window.layoutIfNeeded()
                return (count == 2_000 ? text.place : view.code.place).map { (text.string as NSString).substring(with: (text.string as NSString).lineRange(for: NSRange(location: $0.letter, length: 0))).split(separator: " ").prefix(2).joined(separator: " ") }
            }
            // Longer numbers beside it are another width already.
            let line = words()
            var moved: [String] = []
            for width in [900, 430, 700, 520] as [CGFloat] {
                window.setContentSize(NSSize(width: width, height: 420))
                let now = words()
                if now != line { moved.append("\(Int(width)): \(now ?? "none")") }
            }
            await check("the place in \(count) lines is the same right after a new width, at \(line ?? "none") \(moved)") { line != nil && moved.isEmpty && text.isLaidOut && top(text) == line }
        }
        Settings.wrapsCode = wrapped
        write("read.md", 600, 0)
        show("read.md")
        await check("(place: prose)", quiet: true) { view.prose.string.contains("version 0") && view.prose.isLaidOut && !view.prose.isHiddenOrHasHiddenAncestor }
        scroll(view.prose, to: 0.7)
        let above = top(view.prose)
        write("read.md", 600, 1)
        show("read.md")
        await check("so does a page of words, at \(above ?? "none")") { view.prose.string.contains("version 1") && above != nil && top(view.prose) == above }
        view.stop()
        window.close()
    }
}
#endif
