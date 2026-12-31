#if DEBUG || FXER_TOOLS
import AppKit
import FXCore
import SwiftUI

/// Clicks as a hand makes them: the button of the mouse goes down and up at a place in the window, and AppKit finds out what that means.
/// `performClick` asks nobody where a control can be hit.
extension SelfTest {
    private static func mouse(_ type: NSEvent.EventType, _ point: NSPoint, _ window: NSWindow, _ count: Int) -> NSEvent {
        NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, eventNumber: clicksSoFar, clickCount: count, pressure: 1)!
    }

    private static var pretends = false
    private static var prepared: Set<String> = []

    /// Whoever is asked this says yes during a click, and what it always says otherwise.
    private static func pretend(_ name: Selector, _ kind: AnyClass) {
        guard prepared.insert("\(kind) \(name)").inserted, let usual = class_getMethodImplementation(kind, name), let method = class_getInstanceMethod(kind, name) else { return }
        if name == #selector(NSView.acceptsFirstMouse) {
            let ask = unsafeBitCast(usual, to: (@convention(c) (AnyObject, Selector, AnyObject?) -> Bool).self)
            let answer: @convention(block) (AnyObject, AnyObject?) -> Bool = { it, event in MainActor.assumeIsolated { pretends } || ask(it, name, event) }
            class_replaceMethod(kind, name, imp_implementationWithBlock(answer), method_getTypeEncoding(method))
        } else {
            let ask = unsafeBitCast(usual, to: (@convention(c) (AnyObject, Selector) -> Bool).self)
            let answer: @convention(block) (AnyObject) -> Bool = { it in MainActor.assumeIsolated { pretends } || ask(it, name) }
            class_replaceMethod(kind, name, imp_implementationWithBlock(answer), method_getTypeEncoding(method))
        }
    }

    /// Has a window draw what is in it as in one that is in use, which for some controls is another colour.
    static func drawnInUse(_ window: NSWindow, _ isInUse: Bool) {
        for name in ["hasKeyAppearance", "_hasActiveAppearance", "_hasKeyAppearance", "_hasMainAppearance", "isKeyWindow", "isMainWindow"] { pretend(NSSelectorFromString(name), Swift.type(of: window)) }
        pretends = isInUse
        func all(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(all) }
        for view in all(window.contentView?.superview ?? NSView()) { view.needsDisplay = true }
    }

    private static var keepsFrame = false

    /// AppKit fits a window that is larger than the display to it when it is ordered in, and the place to click was measured before.
    private static func keepFrame(_ kind: NSWindow.Type) {
        let name = #selector(NSWindow.constrainFrameRect(_:to:))
        guard prepared.insert("\(kind) \(name)").inserted, let usual = class_getMethodImplementation(kind, name), let method = class_getInstanceMethod(kind, name) else { return }
        let ask = unsafeBitCast(usual, to: (@convention(c) (AnyObject, Selector, NSRect, AnyObject?) -> NSRect).self)
        let answer: @convention(block) (AnyObject, NSRect, AnyObject?) -> NSRect = { it, frame, screen in MainActor.assumeIsolated { keepsFrame } ? frame : ask(it, name, frame, screen) }
        class_replaceMethod(kind, name, imp_implementationWithBlock(answer), method_getTypeEncoding(method))
    }

    /// AppKit hands a click on only in a window that is ordered in and in use. So a hidden one is ordered in, unseen and with nothing that reaches it from outside,
    /// and says that it is in use. AppKit itself knows better, and would keep the click from those that don't take the first one.
    private static func prepare(_ window: NSWindow, _ point: NSPoint) {
        (window.alphaValue, window.ignoresMouseEvents) = (0, true)
        if !window.isVisible {
            keepFrame(Swift.type(of: window))
            keepsFrame = true
            window.orderBack(nil)
            keepsFrame = false
        }
        pretend(#selector(getter: NSWindow.isKeyWindow), Swift.type(of: window))
        if let frame = window.contentView?.superview, let hit = frame.hitTest(frame.convert(point, from: nil)) { pretend(#selector(NSView.acceptsFirstMouse), Swift.type(of: hit)) }
    }

    /// The number of the last click, as macOS counts them.
    private(set) static var clicksSoFar = 0
    private static var wasPressed = false
    private static var waiting: (() -> Void)?

    /// - Parameters:
    ///   - point: in the window.
    ///   - end: where the button comes up, when it is dragged there first.
    ///   - look: while a control waits for that.
    static func click(at point: NSPoint, in window: NSWindow, to end: NSPoint? = nil, count: Int = 1, whileDown look: (() -> Void)? = nil) {
        // Afterwards it is as before: what the other checks do depends on whether it is ordered in.
        // While the checks use the screen, some of their windows are never shown all the same.
        let wasVisible = window.isVisible, isUnseen = isHidden || !wasVisible
        let looks = (window.alphaValue, window.ignoresMouseEvents)
        if isUnseen { prepare(window, point) }
        pretends = isUnseen
        let inUse = NSApp.keyWindow
        defer {
            pretends = false
            if !wasVisible { window.orderOut(nil) }
            if !isHidden { (window.alphaValue, window.ignoresMouseEvents) = looks }
            // Ordering out one that says it is in use, macOS hands the keyboard to whichever window comes next.
            if !isHidden, isUnseen, let inUse, inUse !== window, inUse.isVisible, NSApp.keyWindow !== inUse { inUse.makeKey() }
        }
        clicksSoFar += 1
        // Controls wait for the button to come up in a loop of their own, so that has to be on its way before.
        if let end { NSApp.postEvent(mouse(.leftMouseDragged, end, window, count), atStart: false) }
        let up = mouse(.leftMouseUp, end ?? point, window, count)
        if let look {
            waiting = { look(); NSApp.postEvent(up, atStart: false) }
            let timer = Timer(timeInterval: 0.05, repeats: false) { _ in MainActor.assumeIsolated { waiting?(); waiting = nil } }
            RunLoop.main.add(timer, forMode: .eventTracking)
        } else { NSApp.postEvent(up, atStart: false) }
        window.sendEvent(mouse(.leftMouseDown, point, window, count))
        // Nobody waited. Made anew, because macOS opens a window with a zoom and measures by it what comes out of the queue: 40 points beside the place, and with the display off for good.
        while let left = NSApp.nextEvent(matching: [.leftMouseDragged, .leftMouseUp], until: .distantPast, inMode: .eventTracking, dequeue: true) { window.sendEvent(mouse(left.type, end ?? point, window, count)) }
    }

    /// In the middle.
    static func click(_ view: NSView?) {
        guard let view, let window = view.window else { return }
        // What somebody clicks is where they see it. Before a layout that is due, it would be where it was, and the click beside it.
        window.layoutIfNeeded()
        click(at: view.convert(NSPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil), in: window)
    }

    /// Places all over a view, its edges included, from the top to the bottom.
    static func grid(_ view: NSView, _ columns: Int, _ rows: Int, within area: NSRect? = nil) -> [[NSPoint]] {
        let area = (area ?? view.bounds).insetBy(dx: 0.5, dy: 0.5)
        return (0..<rows).map { row in
            (0..<columns).map { column in
                let y = CGFloat(row) / CGFloat(rows - 1), x = area.minX + area.width * CGFloat(column) / CGFloat(columns - 1)
                return view.convert(NSPoint(x: x, y: view.isFlipped ? area.minY + area.height * y : area.maxY - area.height * y), to: nil)
            }
        }
    }

    final class Counter: NSObject {
        var count = 0
        @objc func add(_ sender: Any?) { count += 1 }
    }

    // MARK: The themes

    static func themeClicks() async {
        let before = (Settings.theme, Settings.scenery)
        defer { (Settings.theme, Settings.scenery) = before }
        (Settings.theme, Settings.scenery) = (.rain, .full)
        let page = Page(VStack { ThemePicker(); SceneryPicker() }), window = page.window
        try? await Task.sleep(for: .milliseconds(300))
        let buttons = page.controls(ThemeButton.self)
        guard buttons.count == 3 else { _ = await check("clicks: three themes to choose from") { false }; return }
        for button in buttons {
            let other: WindowTheme = button.theme == .rain ? .dusk : .rain
            var dead = 0, map: [String] = []
            for row in grid(button, 13, 13) {
                map.append(row.map { point in
                    Settings.theme = other
                    click(at: point, in: window)
                    if Settings.theme != button.theme { dead += 1 }
                    return Settings.theme == button.theme ? "·" : "X"
                }.joined())
            }
            if dead > 0 { print("      \(button.theme), \(button.bounds.size), from the top (X takes no click):\n        " + map.joined(separator: "\n        ")) }
            await check("clicks: each of 169 places on the picture, ring and name chooses \(button.theme); \(dead) don’t") { dead == 0 }
        }
        func middle(_ index: Int) -> NSPoint { buttons[index].convert(NSPoint(x: buttons[index].bounds.midX, y: 30), to: nil) }
        Settings.theme = .rain
        click(at: middle(1), in: window, to: middle(2))
        await check("clicks: pressed on one theme and let go on another, nothing is chosen") { Settings.theme == .rain }
        click(at: middle(1), in: window, to: NSPoint(x: 1, y: 1))
        await check("clicks: nor when let go beside them") { Settings.theme == .rain }
        // Without a moment between them, also while the picture of the window still changes over.
        var chosen: [WindowTheme] = []
        for index in [1, 2, 0, 2, 1, 0] {
            click(at: middle(index), in: window)
            chosen.append(Settings.theme)
        }
        await check("clicks: of quick clicks on different themes, each counts: \(chosen)") { chosen == [.dusk, .door, .rain, .door, .dusk, .rain] }
        click(at: middle(1), in: window)
        click(at: middle(1), in: window, count: 2)
        await check("clicks: a double click chooses it, and it stays") { Settings.theme == .dusk && buttons.filter { $0.state == .on }.map(\.theme) == [.dusk] }
        wasPressed = false
        click(at: middle(0), in: window, whileDown: { wasPressed = buttons[0].isHighlighted })
        await check("clicks: a picture shows that it is pressed, and only as long") { wasPressed && !buttons[0].isHighlighted && Settings.theme == .rain }
        _ = buttons[2].accessibilityPerformPress()
        await check("clicks: VoiceOver chooses one, too") { Settings.theme == .door }
        // The arrow keys can't be tried here: in a hidden window AppKit's own radio buttons don't answer to them either. See `themeKeys`.
        window.makeFirstResponder(buttons[0])
        if let space = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: " ", charactersIgnoringModifiers: " ", isARepeat: false, keyCode: 49) { window.firstResponder?.keyDown(with: space) }
        await check("clicks: and so does Space") { Settings.theme == .rain }
        click(at: middle(1), in: window)
        await check("clicks: and the window says so") { page.said().contains(Scenery.full.words(in: .dusk).dropLast()) }
    }

    /// The arrow keys, in Settings on the screen, must do what they do on three radio buttons of AppKit's own. With the Mac's keyboard navigation
    /// off, those didn't answer to them (0.11.1). Only a window in front can tell.
    static func themeKeys(_ settings: NSWindow?) async {
        func all(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(all) }
        let ours = settings?.contentView.map(all)?.compactMap { $0 as? ThemeButton } ?? []
        guard let settings, ours.count == 3 else { _ = await check("arrow keys: three themes in Settings") { false }; return }
        let before = Settings.theme
        let counter = Counter(), plain = (0..<3).map { NSButton(radioButtonWithTitle: "\($0)", target: counter, action: #selector(Counter.add)) }
        let other = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 60), styleMask: [.titled], backing: .buffered, defer: false)
        other.isReleasedWhenClosed = false
        for (index, button) in plain.enumerated() {
            button.frame = NSRect(x: 10 + 95 * index, y: 15, width: 85, height: 30)
            other.contentView?.addSubview(button)
        }
        other.center()

        /// Which one is chosen after each key.
        func walk(_ window: NSWindow, _ buttons: [NSButton], _ chosen: () -> Int?) async -> [Int?] {
            window.makeKeyAndOrderFront(nil)
            window.makeFirstResponder(buttons[0])
            var walked: [Int?] = []
            for (key, wanted) in [(right, 1), (right, 2), (left, 1)] {
                // Real arrow keys come with these two.
                await press(key, [.numericPad, .function], queued: true)
                for _ in 0..<20 where chosen() != wanted { try? await Task.sleep(for: .milliseconds(50)) }
                walked.append(chosen())
            }
            return walked
        }
        /// The one with the ring, when there is only one.
        func ring(_ buttons: [NSButton]) -> Int? { buttons.count { $0.state == .on } == 1 ? buttons.firstIndex { $0.state == .on } : nil }

        plain[0].state = .on
        let usual = await walk(other, plain) { ring(plain) }
        other.close()
        Settings.theme = .rain
        for _ in 0..<20 where ring(ours) != 0 { try? await Task.sleep(for: .milliseconds(50)) }
        let walked = await walk(settings, ours) { ring(ours).flatMap { ours[$0].theme == Settings.theme ? $0 : nil } }
        func said(_ list: [Int?]) -> String { list.map { $0.map(String.init) ?? "none" }.joined(separator: ", ") }
        await check("arrow keys: right, right, left choose the themes \(said(walked)), as on AppKit’s own radio buttons: \(said(usual)), with keyboard navigation \(NSApp.isFullKeyboardAccessEnabled ? "on" : "off")") {
            walked == usual
        }
        Settings.theme = before
        settings.makeKeyAndOrderFront(nil)
        settings.makeFirstResponder(nil)
        await check("(arrow keys: the theme is as before)", quiet: true) { Settings.theme == before && settings.isKeyWindow }
    }

    // MARK: Everything else

    /// Each button on show, all over, with its action replaced by one that counts.
    static func everyButton(_ what: String, _ window: NSWindow, atLeast: Int) async {
        func all(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(all) }
        window.layoutIfNeeded()
        guard let frame = window.contentView?.superview else { return }
        let system = [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton].compactMap(window.standardWindowButton)
        let buttons = all(frame).compactMap { $0 as? NSButton }.filter { button in !(button is NSPopUpButton) && !system.contains(button) && !button.isHiddenOrHasHiddenAncestor && button.visibleRect.intersection(button.bounds).width > 4 }
        var tried: [String] = [], wrong: [String] = []
        for button in buttons {
            let counter = Counter(), was = (button.target, button.action, button.isEnabled, button.state)
            (button.target, button.action, button.isEnabled) = (counter, #selector(Counter.add), true)
            var dead = 0, covered = 0, map: [String] = [], beside: [String] = []
            for row in grid(button, 9, 5, within: button.visibleRect.intersection(button.bounds)) {
                map.append(row.map { point in
                    let hit = frame.hitTest(frame.convert(point, from: nil)), had = counter.count
                    // Another view is on top of it there.
                    if let hit, !hit.isDescendant(of: button), !button.isDescendant(of: hit) { covered += 1; return "-" }
                    // The window's own edge or round corner: a click there begins to resize it, and now and then really does. Every later place would then be wrong.
                    let isEdge = hit === frame || (window as? ResizingWindow)?.edges.edges(at: point).isEmpty == false
                    if !isEdge { click(at: point, in: window) }
                    if counter.count == had + 1 { return "·" }
                    if hit !== button { if !beside.contains("\(Swift.type(of: hit!))") { beside.append("\(Swift.type(of: hit!))") }; covered += 1; return "-" }
                    dead += 1
                    return "X"
                }.joined())
            }
            (button.target, button.action, button.isEnabled, button.state) = was
            let name = "\(Swift.type(of: button)) “\(button.title.isEmpty ? button.accessibilityLabel() ?? "" : button.title)”"
            tried.append(name + (covered > 0 ? " (\(covered) of 45 belong to something else)" : ""))
            // At its very edge AppKit may count it as beside it, but not in the middle.
            // The outermost half point at the top and bottom of macOS's own check boxes is dead, too. What draws itself has no such excuse.
            let edge = Swift.type(of: button) == NSButton.self ? [map[0], map[4]].joined().count { $0 == "X" } : 0
            if dead > edge || map[2].dropFirst().first == "-" && !beside.isEmpty { wrong.append(name); print("      \(what): \(name) \(button.frame.size)\n        " + map.joined(separator: "\n        ")) }
        }
        await check("clicks: \(what): \(buttons.count) buttons take a click wherever they are: \(tried.joined(separator: ", "))\(wrong.isEmpty ? "" : ", but not " + wrong.joined(separator: ", "))") { wrong.isEmpty && buttons.count >= atLeast }
    }

    /// The first rows of a table, from edge to edge.
    static func everyRow(_ what: String, _ table: NSTableView, rows: [Int]) async {
        guard let window = table.window else { _ = await check("clicks: \(what): a table") { false }; return }
        let counter = RowCounter(), was = (table.target, table.action, table.doubleAction)
        counter.table = table
        (table.target, table.action, table.doubleAction) = (counter, #selector(RowCounter.add), nil)
        var wrong: [String] = [], covered = 0
        let grids = rows.map { (row: $0, places: grid(table, 9, 5, within: table.rect(ofRow: $0).intersection(table.visibleRect).intersection(table.bounds))) }
        for line in 0..<5 { for column in 0..<9 { for (row, places) in grids {
            let point = places[line][column]
            // The window's edges and its dividers come first, as everywhere.
            if let edges = (window as? ResizingWindow)?.edges, !edges.edges(at: point).isEmpty || edges.isDivider(at: point) { covered += 1; continue }
            counter.row = nil
            click(at: point, in: window)
            if counter.row != row {
                let frame = window.contentView!.superview!, hit = frame.hitTest(frame.convert(point, from: nil))
                wrong.append("row \(row), now \(table.row(at: table.convert(point, from: nil))), at \(column), \(line) on \(hit.map { "\(Swift.type(of: $0)) in \(Swift.type(of: $0.superview!)) \($0.convert($0.bounds, to: nil)), \(point)" } ?? "nothing")")
            }
        } } }
        (table.target, table.action, table.doubleAction) = was
        await check("clicks: \(what): \(rows.count) rows take a click wherever they are, besides \(covered) places at the window’s edge and its dividers\(wrong.isEmpty ? "" : ", but not \(wrong.count) places: " + wrong.prefix(12).joined(separator: "; "))") { wrong.isEmpty && !rows.isEmpty }
    }

    private final class RowCounter: NSObject {
        weak var table: NSTableView?
        var row: Int?
        @objc func add(_ sender: Any?) { row = table?.clickedRow }
    }

    static func clicks(_ browser: BrowserWindowController, _ base: String) async {
        guard let window = browser.window else { return }
        await themeClicks()
        let files = FileManager.default, model = browser.model, list = browser.list, style = list.style, frame = window.frame, bar = list.filterBar
        for path in ["harbor/package.json", "harbor/src/a.ts", "harbor/src/b.ts", "harbor/src/c.ts"] {
            try? files.createDirectory(atPath: PathTools.parent(of: base + "/" + path)!, withIntermediateDirectories: true)
            files.createFile(atPath: base + "/" + path, contents: Data("{\"scripts\":{\"dev\":\"vite\"}}\n".utf8))
        }
        window.setFrame(NSRect(origin: frame.origin, size: NSSize(width: 1100, height: 700)), display: true)
        list.setStyle(.list)
        model.open(base + "/harbor/src")
        await check("(clicks: a project)", quiet: true) { model.path == base + "/harbor/src" && model.phase == .ready && list.table.numberOfRows == 3 && !browser.scene.name.button.isHidden }
        bar.isHidden = false
        await everyButton("the window", window, atLeast: 14)
        let was = bar.subfolders.state
        click(at: bar.subfolders.convert(NSPoint(x: 8, y: bar.subfolders.bounds.midY), to: nil), in: window)
        await check("clicks: one on Subfolders ticks it") { bar.subfolders.state != was }
        click(at: bar.subfolders.convert(NSPoint(x: 8, y: bar.subfolders.bounds.midY), to: nil), in: window)
        await check("clicks: and another takes that back") { bar.subfolders.state == was }
        bar.isHidden = true
        let places = browser.sidebar.table
        await everyRow("the sidebar", places, rows: (0..<places.numberOfRows).filter { places.rect(ofRow: $0).maxY < places.visibleRect.maxY && browser.sidebar.tableView(places, shouldSelectRow: $0) })
        await everyRow("the list", list.table, rows: [0, 1, 2])

        let previews = Settings.showsPreview
        if !previews { browser.toggleSidePreview(nil) }
        list.table.selectRowIndexes([0], byExtendingSelection: false)
        await check("(clicks: a preview)", quiet: true) { browser.sidePreview.window === window && !browser.sidePreview.wrap.isHiddenOrHasHiddenAncestor }
        await everyButton("the window with a preview", window, atLeast: 13)
        if !previews { browser.toggleSidePreview(nil) }

        list.setStyle(.icons)
        await check("(clicks: icons)", quiet: true) { list.keyboardView is IconGrid && (list.keyboardView as? IconGrid)?.item(at: [0, 2]) != nil }
        if let icons = list.keyboardView as? IconGrid {
            var wrong: [String] = []
            window.layoutIfNeeded()
            let tiles = (0..<3).compactMap { icons.item(at: [0, $0])?.view }, places = tiles.map { grid($0, 7, 7) }
            for line in 0..<7 { for column in 0..<7 { for (index, points) in places.enumerated() {
                click(at: points[line][column], in: window)
                if icons.selectionIndexPaths != [[0, index]] { wrong.append("\(index) at \(column), \(line)") }
            } } }
            await check("clicks: icons: a click anywhere on one of \(tiles.count) selects it\(wrong.isEmpty ? "" : ", but not " + wrong.prefix(12).joined(separator: "; ") + " and more: \(wrong.count)")") { tiles.count == 3 && wrong.isEmpty }
            await check("clicks: icons: and the list behind them follows") { list.table.selectedRowIndexes == [2] }
        }
        list.setStyle(style)
        window.setFrame(frame, display: true)

        // What only shows now and then, in a window of its own.
        let changes = ChangesBar(), answer = AnswerCard(), progress = ProgressStrip()
        changes.show(.sinceLooked, of: [(.sinceCommit, 12), (.sinceLooked, 12), (.answers, 12)], note: BrowserModel.ChangeScope.sinceLooked.note, count: 12, marked: 12, comments: 12)
        let answered = ChangesBar()
        answered.show(.answers, of: [(.sinceCommit, 12), (.sinceLooked, 12), (.answers, 12)], note: BrowserModel.ChangeScope.answers.note, count: 12, marked: 12, comments: 12, answered: 12)
        for (what, view, height, least) in [("the bar above changes", changes, 68, 4), ("the bar above answers", answered, 68, 3), ("an answer", answer, 90, 2), ("progress", progress, 40, 1)] as [(String, NSView, CGFloat, Int)] {
            let other = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 760, height: height), styleMask: [.titled], backing: .buffered, defer: false)
            other.isReleasedWhenClosed = false
            view.isHidden = false
            view.frame = other.contentView!.bounds
            view.autoresizingMask = [.width, .height]
            view.translatesAutoresizingMaskIntoConstraints = true
            other.contentView!.addSubview(view)
            // Without anything to say they have no height.
            for flat in view.constraints where flat.firstAttribute == .height && flat.constant == 0 { flat.isActive = false }
            await everyButton(what, other, atLeast: least)
        }
        await everyButton("a comment’s bubble", CommentEditor.windowForPicture(about: "Lines 18–19", discard: "Discard Lines"), atLeast: 4)
        let page = Page(HabitPickers())
        try? await Task.sleep(for: .milliseconds(200))
        let renames = Settings.returnRenames
        for (index, wanted) in [(1, true), (0, false), (1, true)] {
            click(page.controls(NSButton.self).filter { !($0 is NSPopUpButton) }.dropFirst(index).first)
            await check("clicks: Settings: one on “\(wanted ? "Renames" : "Opens")” chooses it") { Settings.returnRenames == wanted }
        }
        Settings.returnRenames = renames
        // The manual's.
        ManualWindowController.prepareForCheck(await ManualLibrary.loading.value)
        if let manual = ManualWindowController.shared?.window, let chapters = ManualWindowController.shared.flatMap({ firstTable($0.window?.contentView) }) {
            manual.layoutIfNeeded()
            await everyRow("the manual’s chapters", chapters, rows: [1, 2, 3])
        }
    }

    private static func firstTable(_ view: NSView?) -> NSTableView? { view.flatMap { ($0 as? NSTableView) ?? $0.subviews.lazy.compactMap(firstTable).first } }
}
#endif
