#if DEBUG || FXER_TOOLS
import AppKit
import FXCore

/// The checks press real keys in a real app, on a Mac that somebody uses. These keep them in their own folder: a change of files anywhere else is
/// refused by `OperationCenter`, whoever asked for it, no file from elsewhere opens in another app, and a key that could mean one doesn't even arrive.
extension SelfTest {
    /// Around the folder of the checks, with their Trash.
    private(set) static var ground: Ground?
    /// The window the checks work in.
    private(set) static weak var own: NSWindow?

    /// What to do about something refused. The guards' own checks write it down instead.
    static var onRefusal: (String) -> Void = { what in
        print("FAIL  \(what)")
        print("ENDED after a failure: the checks may only change what is in their own folder")
        exit(1)
    }

    static func keepTo(_ folder: String, _ window: NSWindow?) {
        ground = Ground(folder)
        own = window
        OperationCenter.shared.ground = ground
    }

    private static let changing: Set<Selector> = [
        #selector(BrowserWindowController.newFolder), #selector(BrowserWindowController.newItemByPath), #selector(BrowserWindowController.renameSelection), #selector(BrowserWindowController.duplicateSelection),
        #selector(BrowserWindowController.compressSelection), #selector(BrowserWindowController.extractSelection), #selector(BrowserWindowController.trashSelection), #selector(BrowserWindowController.emptyTrash),
        #selector(BrowserWindowController.undoLast), #selector(BrowserWindowController.redoLast), #selector(NSText.paste(_:)), #selector(BrowserWindowController.pasteMoving),
        #selector(BrowserWindowController.putBack), #selector(BrowserWindowController.discardLines), #selector(BrowserWindowController.trashGenerated),
        // These hand files to other apps, or extract them.
        #selector(BrowserWindowController.openSelection), #selector(BrowserWindowController.openInEditor), #selector(BrowserWindowController.openInTerminal), #selector(BrowserWindowController.openAgent),
    ]

    /// Why a key may not go to a window. Another window that shows something else gets none at all. The checks' own may look anywhere, and change nothing there.
    static func objection(to key: String, _ modifiers: NSEvent.ModifierFlags, in window: NSWindow?) -> String? {
        guard let ground, let browser = window?.windowController as? BrowserWindowController, !ground.holds(browser.model.path) else { return nil }
        if window !== own { return "a key was on its way to another window, which shows \(browser.model.path)" }
        let isReturn = key == "\r" && modifiers.isEmpty && !(window?.firstResponder is NSText)
        guard isReturn || menuItem(for: key, modifiers)?.action.map(changing.contains) == true else { return nil }
        return "a key that changes or opens files was on its way to \(browser.model.path)"
    }

    static func menuItem(for key: String, _ modifiers: NSEvent.ModifierFlags) -> NSMenuItem? {
        func find(_ menu: NSMenu) -> NSMenuItem? {
            for item in menu.items {
                if let inside = item.submenu { if let found = find(inside) { return found } } else if item.keyEquivalent == (key == "F2" ? String(UnicodeScalar(NSF2FunctionKey)!) : key), item.keyEquivalentModifierMask == modifiers { return item }
            }
            return nil
        }
        return NSApp.mainMenu.flatMap(find)
    }

    /// Whether a file may open in another app.
    static func mayOpen(_ path: String) -> Bool {
        guard let ground else { return true }
        // Not even one of the checks: an app of somebody's would come to the front with it.
        onRefusal("\(ground.holds(PathTools.parent(of: path) ?? "/") ? "a file of the checks" : path) was about to open in another app")
        return false
    }

    /// Each guard is made to refuse once, with a ground that is only a part of the checks' folder.
    static func guards(_ browser: BrowserWindowController, _ root: String) async {
        let center = OperationCenter.shared, before = (ground, own, onRefusal), files = FileManager.default, place = browser.model.path
        let inside = root + "/guarded/inside", outside = root + "/guarded/outside"
        for folder in [inside, outside] {
            try? files.createDirectory(atPath: folder, withIntermediateDirectories: true)
            files.createFile(atPath: folder + "/rope.txt", contents: Data("rope".utf8))
        }
        try? files.createSymbolicLink(atPath: inside + "/way-out", withDestinationPath: outside)
        func tree() -> [String] { (files.subpaths(atPath: root + "/guarded") ?? []).sorted() }
        func go(_ path: String) async {
            browser.model.open(path, selecting: ["rope.txt"])
            _ = await check("(guards: \(PathTools.name(of: path)))", quiet: true) { browser.model.path == path && browser.model.phase == .ready && browser.list.selectedItems.map(\.name) == ["rope.txt"] }
        }
        let style = browser.list.style
        browser.setStyle(.list)
        var refused: [String] = []
        // An undo step from outside, made while that was still allowed.
        center.run(.newFolder(in: outside), in: nil)
        _ = await check("(guards: a step to undo)", quiet: true) { center.active.isEmpty && files.fileExists(atPath: outside + "/untitled folder") }
        let all = tree()
        keepTo(inside, browser.window)
        onRefusal = { refused.append($0) }

        // Below keys and clicks.
        await go(outside)
        browser.trashSelection(nil)
        await check("guards: Move to Trash changes nothing outside the folder of the checks") { refused.count == 1 && center.active.isEmpty && tree() == all }
        center.undo(in: nil)
        await check("guards: nor does Undo, which then can still be undone") { refused.count == 2 && center.active.isEmpty && tree() == all && center.ledger.undo.last?.name == "New Folder" }
        refused = []
        center.run(.copy([inside + "/rope.txt"], to: inside + "/way-out"), in: nil)
        center.run(.move([outside + "/rope.txt"], to: inside), in: nil)
        center.run(.create("../outside/new.txt", in: inside), in: nil)
        center.run(.rename(outside + "/rope.txt", to: "line.txt"), in: nil)
        await check("guards: nor does a link that leads out, a move in, a path with two dots or a new name") { refused.count == 4 && center.active.isEmpty && tree() == all }

        // The keys.
        let changes: [(String, NSEvent.ModifierFlags)] = [("\u{8}", .command), ("z", .command), ("z", [.command, .shift]), ("v", .command), ("v", [.command, .option]), ("n", [.command, .shift]), ("n", [.command, .option]), ("d", .command), ("F2", []), ("\r", []), ("o", .command)]
        let looks: [(String, NSEvent.ModifierFlags)] = [("1", .command), ("c", .command), ("[", .command), ("f", .command), ("k", .command), ("i", .command)]
        let arrived = changes.filter { objection(to: $0.0, $0.1, in: browser.window) == nil }, stopped = looks.filter { objection(to: $0.0, $0.1, in: browser.window) != nil }
        await check("guards: in the checks’ own window, \(changes.count) keys that change files stop outside their folder, but \(arrived.map(\.0)) don’t") { arrived.isEmpty }
        await check("guards: and those for looking go through") { stopped.isEmpty }
        refused = []
        await press("\u{8}", .command)
        await check("guards: a key that is pressed there doesn’t arrive") { refused.count == 1 && refused[0].contains("a key that changes") && tree() == all }
        own = nil
        await check("guards: another window there gets no key at all") { (changes + looks).allSatisfy { objection(to: $0.0, $0.1, in: browser.window)?.contains("another window") == true } }
        own = browser.window

        // Other apps.
        refused = []
        browser.openSelection(nil)
        await check("guards: no file opens in another app") { refused.count == 1 && refused[0].contains("another app") }

        // And inside nothing is in the way.
        await go(inside)
        refused = []
        await check("guards: inside, every key goes through") { (changes + looks).allSatisfy { objection(to: $0.0, $0.1, in: browser.window) == nil } }
        await press("d", .command)
        await check("guards: and files change") { center.active.isEmpty && refused.isEmpty && files.fileExists(atPath: inside + "/rope copy.txt") }

        (ground, own, onRefusal) = before
        center.ground = ground
        browser.setStyle(style)
        browser.model.open(place)
        _ = await check("(guards: back)", quiet: true) { browser.model.path == place && browser.model.phase == .ready }
    }
}
#endif
