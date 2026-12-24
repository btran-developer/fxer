#if DEBUG || FXER_TOOLS
import AppKit
import FXCore
import Quartz

/// Drives the real window with real key events. Writes only inside the folder it is given.
enum SelfTest {
    private static var failures = 0
    private static var checks = 0

    static func run(in root: String) async -> Bool {
        guard (try? FileManager.default.contentsOfDirectory(atPath: root))?.isEmpty == true else {
            print("the test folder must exist and be empty")
            return false
        }
        let root = PathTools.realPath(root) ?? root
        let files = FileManager.default
        func write(_ name: String) { files.createFile(atPath: root + "/" + name, contents: Data("x".utf8)) }
        for name in ["alpha", "beta", "beta/inner", "doomed", "nothing"] {
            try? files.createDirectory(atPath: root + "/" + name, withIntermediateDirectories: true)
        }
        for i in 1...200 { write("file\(i).txt") }
        write(".secret")
        BrowserWindowController.pasteboard = NSPasteboard.withUniqueName()

        let browser = AppDelegate.shared.openWindow(at: root)
        NSApp.activate()
        let model = browser.model, table = browser.list.table
        func names() -> [String] { browser.list.selectedItems.map(\.name) }
        func select(_ name: String) {
            if let row = model.items.firstIndex(where: { $0.name == name }) { table.selectRowIndexes([row], byExtendingSelection: false) }
        }

        await check("opens the folder") { model.phase == .ready && model.items.count == 204 }
        guard await check("the window has the keyboard", { browser.window?.isKeyWindow == true }) else {
            print("FXer could not come to the front, so key events cannot be tested")
            return false
        }
        await check("folders first, natural order") {
            model.items.prefix(6).map(\.name) == ["alpha", "beta", "doomed", "nothing", "file1.txt", "file2.txt"]
        }

        press("b")
        await check("typing selects") { names() == ["beta"] }
        press("\r")
        await check("Return opens a folder") { model.path == root + "/beta" && model.items.map(\.name) == ["inner"] }
        press(up, .command)
        await check("Cmd-Up goes up and selects where we were") { model.path == root && names() == ["beta"] }
        press(down, .command)
        await check("Cmd-Down opens") { model.path == root + "/beta" && model.phase == .ready }
        press("[", .command)
        await check("Cmd-[ goes back") { model.path == root && model.phase == .ready }
        press("]", .command)
        await check("Cmd-] goes forward") { model.path == root + "/beta" && model.phase == .ready }
        press("[", .command)
        await check("back restores the selection") { model.path == root && names() == ["beta"] }
        press("o", .command)
        await check("Cmd-O opens") { model.path == root + "/beta" && model.phase == .ready }
        press("[", .command)
        await check("back again") { model.path == root && model.phase == .ready }

        press(".", [.command, .shift])
        await check("Cmd-Shift-. shows hidden files") { model.items.contains { $0.name == ".secret" } }
        press(".", [.command, .shift])
        await check("and hides them again") { !model.items.contains { $0.name == ".secret" } }

        select("beta")
        press("c", [.command, .shift])
        await check("Cmd-Shift-C copies the path") { BrowserWindowController.pasteboard.string(forType: .string) == root + "/beta" }

        // Live updates, scrolled to the middle with something selected.
        select("file100.txt")
        table.scrollRowToVisible(table.selectedRow)
        try? await Task.sleep(for: .milliseconds(200))
        func offsetOfSelection() -> CGFloat {
            table.rect(ofRow: max(0, table.selectedRow)).minY - (table.enclosingScrollView?.contentView.bounds.minY ?? 0)
        }
        let before = offsetOfSelection()
        write("aaa-new.txt")
        await check("a new file appears by itself") { model.items.contains { $0.name == "aaa-new.txt" } }
        await check("the selection survives") { names() == ["file100.txt"] }
        await check("the rows do not jump") { abs(offsetOfSelection() - before) < 1 }
        try? files.removeItem(atPath: root + "/aaa-new.txt")
        await check("a deleted file disappears") { !model.items.contains { $0.name == "aaa-new.txt" } }

        browser.list.sort(by: .size)
        await check("sorting by another column") { model.order == ItemOrder(.size, ascending: false) }
        browser.list.sort(by: .name)
        await check("and back to name") { model.order == ItemOrder() && model.items.first?.name == "alpha" }

        select("file1.txt")
        press(" ")
        await check("Space opens Quick Look") { QLPreviewPanel.sharedPreviewPanelExists() && QLPreviewPanel.shared().isVisible }
        await check("with the selected file") { QLPreviewPanel.shared().currentPreviewItem?.previewItemURL?.lastPathComponent == "file1.txt" }
        QLPreviewPanel.shared().orderOut(nil)
        browser.window?.makeKeyAndOrderFront(nil)
        await check("the list has the keyboard again") { browser.window?.isKeyWindow == true }

        press("g", [.command, .shift])
        await check("Cmd-Shift-G asks for a path") { NSApp.keyWindow?.sheetParent === browser.window && NSApp.keyWindow?.firstResponder is NSTextView }
        type("alpha/../nothing")
        press("\r")
        await check("and goes there") { browser.window?.attachedSheet == nil && model.path == root + "/nothing" && model.phase == .ready }

        model.open(root + "/doomed")
        await check("opens the folder to delete") { model.phase == .ready && model.path.hasSuffix("doomed") }
        try? files.removeItem(atPath: root + "/doomed")
        await check("a deleted folder says so") { model.phase == .failed(.notFound) }
        model.open(root)

        let windows = NSApp.windows.count { $0.windowController is BrowserWindowController }
        press("t", .command)
        await check("Cmd-T adds a tab here") {
            browser.window?.tabbedWindows?.count == 2
                && (NSApp.keyWindow?.windowController as? BrowserWindowController)?.model.path == root
        }
        press("w", .command)
        await check("Cmd-W closes it") { (browser.window?.tabbedWindows?.count ?? 1) == 1 && browser.window?.isVisible == true }
        press("n", .command)
        await check("Cmd-N opens a separate window") {
            NSApp.windows.count { $0.windowController is BrowserWindowController && $0.isVisible } == windows + 1
                && (browser.window?.tabbedWindows?.count ?? 1) == 1
        }

        print("\(checks - failures) of \(checks) checks passed")
        return failures == 0
    }

    // MARK: Helpers

    private static let up = String(UnicodeScalar(NSUpArrowFunctionKey)!)
    private static let down = String(UnicodeScalar(NSDownArrowFunctionKey)!)
    private static let codes: [String: UInt16] = [
        up: 126, down: 125, "\r": 36, " ": 49, "b": 11, "c": 8, "g": 5, "n": 45, "o": 31, "t": 17, "w": 13, "[": 33, "]": 30, ".": 47,
    ]

    private static func press(_ key: String, _ modifiers: NSEvent.ModifierFlags = []) {
        // Made from hardware key codes (US layout), so AppKit translates them as it does real typing.
        for isDown in [true, false] {
            guard let code = codes[key], let made = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: isDown) else { continue }
            made.flags = CGEventFlags(rawValue: UInt64(modifiers.rawValue))
            if let event = NSEvent(cgEvent: made) { NSApp.sendEvent(event) }
        }
    }

    private static func type(_ text: String) {
        (NSApp.keyWindow?.firstResponder as? NSTextView)?.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
    }

    /// Waits up to three seconds for something to become true.
    @discardableResult
    private static func check(_ what: String, _ condition: () -> Bool) async -> Bool {
        checks += 1
        for _ in 0..<60 {
            if condition() { print("ok    \(what)"); return true }
            try? await Task.sleep(for: .milliseconds(50))
        }
        failures += 1
        print("FAIL  \(what)")
        return false
    }
}
#endif
