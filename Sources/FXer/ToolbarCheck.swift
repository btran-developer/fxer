#if DEBUG || FXER_TOOLS
import AppKit
import FXCore

/// Every button in every toolbar: it is grey only when what it does can't be done, and a click on what AppKit made of it does it.
extension SelfTest {
    /// The controls that AppKit made for the items, by identifier.
    /// In full screen the toolbar is in a window of its own.
    static func controls(_ window: NSWindow) -> [String: NSControl] {
        func all(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(all) }
        var found: [String: NSControl] = [:]
        for view in NSApp.windows.compactMap({ $0.contentView?.superview }).flatMap(all) where "\(Swift.type(of: view))".contains("ToolbarItemViewer") {
            guard view.responds(to: NSSelectorFromString("item")), let item = view.value(forKey: "item") as? NSToolbarItem, item.toolbar === window.toolbar else { continue }
            found[item.itemIdentifier.rawValue] = all(view).compactMap { $0 as? NSControl }.first { $0 is NSButton }
        }
        return found
    }

    /// Whether somebody would do it: the target, or else whoever comes first from the view with the keyboard.
    private static func canRun(_ item: NSToolbarItem, in window: NSWindow) -> Bool {
        guard let action = item.action else { return false }
        if let target = item.target as? NSObject {
            return target.responds(to: action) && ((target as? BrowserWindowController)?.obstacle(to: action) == nil)
        }
        var next = window.firstResponder
        while let one = next {
            if one.responds(to: action) { return (one as? any NSUserInterfaceValidations)?.validateUserInterfaceItem(item) ?? true }
            next = one.nextResponder
        }
        return window.windowController?.responds(to: action) == true
    }

    static func sidebarButtonInFullScreen(_ browser: BrowserWindowController) async {
        guard let window = browser.window else { return }
        await besideTheSidebar(browser, browser.model.path)
        await skyInFullScreen(browser, "without tabs")
        AppDelegate.shared.openTab(at: browser.model.path, beside: window)
        // The new one first: that is what a person sees, and it had a plain top while the first tab was right.
        if let new = window.tabbedWindows?.first(where: { $0 !== window })?.windowController as? BrowserWindowController {
            await check("toolbar: the new tab is on show", quiet: true) { new.window?.tabGroup?.selectedWindow === new.window }
            await skyInFullScreen(new, "in a tab opened there")
            await besideTheSidebar(new, browser.model.path)
        } else { _ = await check("toolbar: a tab opened in full screen", { false }) }
        window.makeKeyAndOrderFront(nil)
        try? await Task.sleep(for: .seconds(1))
        for style in [FolderStyle.icons, .list] {
            click(viewButtons(window).first { ($0 as? ViewButton)?.style == style })
            await check("toolbar: in full screen, a click there shows \(style)") { browser.list.style == style && viewButtons(window).map { $0.state == .on } == FolderStyle.allCases.map { $0 == style } }
        }
        await skyInFullScreen(browser, "with tabs")
        for other in window.tabbedWindows ?? [] where other !== window { other.close() }
        try? await Task.sleep(for: .seconds(1))
        await themesInFullScreen(browser)
        for isHidden in [true, false] {
            window.toolbar?.validateVisibleItems()
            let button = controls(window)["sidebar"] as? NSButton
            await check("toolbar: in full screen the button is there, and not grey") { button?.isEnabled == true && button?.window !== window && (button?.window?.frame.contains(button?.accessibilityFrame().origin ?? .zero) ?? false) }
            button?.performClick(nil)
            await check("toolbar: a click \(isHidden ? "hides the sidebar" : "brings it back") there") { browser.scene.places.isSidebarHidden == isHidden }
            try? await Task.sleep(for: .milliseconds(500))
        }
    }

    /// Each theme chosen there, with and without a tab that is opened after that, and one that was behind while it changed.
    private static func themesInFullScreen(_ browser: BrowserWindowController) async {
        guard let window = browser.window else { return }
        let before = Settings.theme
        var tops: [[CGFloat]] = []
        for theme in WindowTheme.allCases.filter({ $0 != before }) + [before] {
            Settings.theme = theme
            tops.append(await skyInFullScreen(browser, "changed to \(theme)"))
            AppDelegate.shared.openTab(at: browser.model.path, beside: window)
            guard let new = window.tabbedWindows?.first(where: { $0 !== window })?.windowController as? BrowserWindowController else { _ = await check("toolbar: a tab opened in \(theme)", { false }); continue }
            await check("toolbar: the new tab is on show in \(theme)", quiet: true) { new.window?.tabGroup?.selectedWindow === new.window }
            // Until git has answered, it has the sky of still weather.
            await check("toolbar: the new tab has the same weather in \(theme)", quiet: true) { new.scene.sky.weather == browser.scene.sky.weather }
            let top = await skyInFullScreen(new, "in a tab opened in \(theme)")
            await check("toolbar: in full screen, both have the sky of \(theme)") { zip(top, tops.last!).allSatisfy { abs($0 - $1) < 0.03 } }
            let next = WindowTheme.allCases[(WindowTheme.allCases.firstIndex(of: theme)! + 1) % WindowTheme.allCases.count]
            Settings.theme = next
            await skyInFullScreen(new, "in a tab, changed from \(theme) to \(next)")
            window.makeKeyAndOrderFront(nil)
            try? await Task.sleep(for: .seconds(1))
            await skyInFullScreen(browser, "in the tab that was behind, changed from \(theme) to \(next)")
            new.close()
            try? await Task.sleep(for: .seconds(1))
        }
        Settings.theme = before
        // At night the tops of two themes are only ten steps of 255 apart, in all three colours together.
        await check("toolbar: in full screen, each theme has a sky of its own: \(tops)") { tops.count == 3 && zip(tops, tops.dropFirst() + tops.prefix(1)).allSatisfy { a, b in !a.isEmpty && zip(a, b).reduce(0) { $0 + abs($1.0 - $1.1) } > 0.02 } }
    }

    /// What the window server shows, at the left edge where no cloud and no text is: the sky goes on from the window to the toolbar.
    /// - Returns: the colour at the very top.
    @discardableResult private static func skyInFullScreen(_ browser: BrowserWindowController, _ what: String) async -> [CGFloat] {
        guard let window = browser.window else { return [] }
        let full = browser.scene.fullScreen
        await check("toolbar: in full screen \(what), the sky is behind it") { full.strip?.window != nil && full.strip?.window === browser.scene.name.window && window.titlebarAppearsTransparent && full.strip!.frame.width >= window.frame.width - 1 }
        // Another weather or theme fades in.
        try? await Task.sleep(for: .seconds(Theme.weatherFade + 0.5))
        guard let strip = full.strip, let host = strip.window, let picture = DevTools.wholePicture(of: window) else { _ = await check("toolbar: a picture of full screen", { false }); return [] }
        let scale = CGFloat(picture.pixelsHigh) / window.frame.height, seam = window.frame.maxY - host.convertToScreen(strip.convert(strip.bounds, to: nil)).minY
        func colour(_ y: CGFloat) -> [CGFloat] { picture.colorAt(x: Int(5 * scale), y: Int(y * scale)).map { [$0.redComponent, $0.greenComponent, $0.blueComponent] } ?? [0, 0, 0] }
        let above = colour(seam - 3), below = colour(seam + 3), top = colour(6)
        print("      full screen \(what): the toolbar's window is \(host.frame), the main one \(window.frame), colours \(top) \(above) \(below)")
        // A faint one is known, only without tabs: see `docs/later.md`.
        if abs(above[0] - below[0]) > 0.015 { print("      from above the edge to below it, in points: \(stride(from: CGFloat(-24), through: 8, by: 2).map { y in "\(Int(y)): \(colour(seam + y).map { Int(($0 * 255).rounded()) })" })") }
        await check("toolbar: in full screen \(what), there is no step where it ends, and no black") { zip(above, below).allSatisfy { abs($0 - $1) < 0.05 } && top.reduce(0, +) > 0.05 && zip(top, below).allSatisfy { abs($0 - $1) < 0.35 } }
        return top
    }

    /// Back and Forward begin with the sheet, wherever the sidebar's divider goes, and nothing is drawn between them and the sidebar's button.
    static func besideTheSidebar(_ browser: BrowserWindowController, _ folder: String) async {
        guard let window = browser.window else { return }
        let places = browser.scene.places
        func all(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(all) }
        /// In full screen they are in a window of its own.
        func items() -> [(id: String, view: NSView)] {
            NSApp.windows.compactMap { $0.contentView?.superview }.flatMap(all).filter { "\(Swift.type(of: $0))".contains("ToolbarItemViewer") }.compactMap { view in
                guard view.responds(to: NSSelectorFromString("item")), let item = view.value(forKey: "item") as? NSToolbarItem, item.toolbar === window.toolbar else { return nil }
                return (item.itemIdentifier.rawValue, view)
            }
        }
        func edge(_ name: String, _ side: KeyPath<NSRect, CGFloat>) -> CGFloat? { controls(window)[name].map { $0.convert($0.bounds, to: nil)[keyPath: side] } }
        func distance() -> CGFloat? {
            window.layoutIfNeeded()
            let sheet = places.isSidebarHidden ? edge("sidebar", \.maxX) : places.splitView.arrangedSubviews[0].frame.maxX
            return edge("back", \.minX).flatMap { back in sheet.map { back - $0 } }
        }
        func isPlain() -> Bool {
            let between = items().filter { $0.id != "sidebar" && ($0.view.convert($0.view.bounds, to: nil).minX) < (edge("back", \.minX) ?? 0) - 7 }
            return !items().isEmpty && between.allSatisfy { $0.id == "places" && !all($0.view).contains { "\(Swift.type(of: $0))".contains("Separator") } }
        }
        func look(_ how: String) async {
            await check("toolbar: Back begins where the sheet does, \(how)") { distance().map { $0 > 6 && $0 < 14 } == true }
            await check("toolbar: and no line stands beside the sidebar's button, \(how)") { isPlain() }
        }
        let before = places.splitView.arrangedSubviews[0].frame.width
        await look("with one tab")
        for width in [184, 250, 320] as [CGFloat] {
            places.splitView.setPosition(width, ofDividerAt: 0)
            await look("with the sidebar \(Int(width)) wide")
        }
        places.splitView.setPosition(before, ofDividerAt: 0)
        for isHidden in [true, false] {
            browser.toggleSidebar(nil)
            await check("toolbar: the sidebar is \(isHidden ? "hidden" : "back")", quiet: true) { places.isSidebarHidden == isHidden }
            await look(isHidden ? "with the sidebar hidden" : "with the sidebar back")
        }
        guard !window.styleMask.contains(.fullScreen) else { return }
        AppDelegate.shared.openTab(at: folder, beside: window)
        await check("toolbar: another tab", quiet: true) { window.tabbedWindows?.count == 2 }
        window.tabGroup?.selectedWindow = window
        await look("with two tabs")
        window.tabbedWindows?.filter { $0 !== window }.forEach { $0.close() }
    }

    /// No words below the pictures, nothing that offers them, and a tooltip that says the same.
    private static func iconsOnly(_ browser: BrowserWindowController) async {
        guard let window = browser.window, let toolbar = window.toolbar else { return }
        ManualWindowController.prepareForCheck(await ManualLibrary.loading.value)
        func all(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(all) }
        for (what, window) in [("window", window), ("manual", ManualWindowController.shared?.window)] {
            await check("toolbar: pictures only in the \(what), and nothing to change that") { window?.toolbar.map { $0.displayMode == .iconOnly && !$0.allowsDisplayModeCustomization && !$0.allowsUserCustomization && !$0.autosavesConfiguration } == true }
            guard let window, let frame = window.contentView?.superview,
                  let click = NSEvent.mouseEvent(with: .rightMouseDown, location: NSPoint(x: frame.bounds.midX, y: frame.bounds.maxY - 20), modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) else { continue }
            let views = all(frame).filter { "\(Swift.type(of: $0))".contains("Toolbar") || "\(Swift.type(of: $0))".contains("Titlebar") }
            let offered = views.compactMap { $0.menu(for: click) }.map { $0.items.filter { !$0.isHidden }.map(\.title) }
            await check("toolbar: a right-click there offers nothing in the \(what): \(offered) from \(views.count) views") { !views.isEmpty && offered.isEmpty }
        }
        let pickers = toolbar.items.filter { $0.view is ViewButton }, buttons = toolbar.items.filter { $0.action != nil && !($0.view is ViewButton) }
        await check("toolbar: every button has a tooltip with its keys, and a name") { buttons.count == 5 && pickers.count == 4 && (buttons + pickers).allSatisfy { $0.toolTip?.contains("⌘") == true && !$0.label.isEmpty } }
        await check("toolbar: also on what AppKit made of them") { buttons.allSatisfy { controls(window)[$0.itemIdentifier.rawValue]?.superview?.toolTip == $0.toolTip } && viewButtons(window).map(\.toolTip) == ["Icons (⌘1)", "List (⌘2)", "Columns (⌘3)", "Storage (⌘4)"] }
        await check("toolbar: and Run") { browser.list.projectBar.run.toolTip?.contains("⌥⌘R") == true && browser.list.projectBar.run.accessibilityLabel() == "Run" }
    }

    static func toolbars(_ browser: BrowserWindowController, _ work: String) async {
        guard let window = browser.window, let toolbar = window.toolbar else { _ = await check("toolbar: there is one") { false }; return }
        let list = browser.list, model = browser.model, places = browser.scene.children.compactMap { $0 as? PlacesSplit }.first!
        let folder = work + "/toolbar/inner"
        try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: folder + "/note.txt", contents: Data("x".utf8))
        model.open(PathTools.parent(of: folder)!)
        await check("toolbar: the folder above", quiet: true) { model.phase == .ready && model.path != folder }
        model.open(folder)
        await check("toolbar: a folder with one above it") { model.path == folder && model.phase == .ready }
        window.layoutIfNeeded()

        let names = toolbar.items.filter { $0.action != nil }.map(\.itemIdentifier.rawValue)
        await check("toolbar: buttons found: \(names.joined(separator: ", "))") { names.count == 9 && names.allSatisfy { controls(window)[$0] != nil } }
        await iconsOnly(browser)
        var wrong: [String] = [], combinations = 0, everOn = Set<String>()
        for style in FolderStyle.allCases {
            list.setStyle(style)
            for isHidden in [false, true] {
                if places.isSidebarHidden != isHidden { places.toggleSidebar(nil) }
                try? await Task.sleep(for: .milliseconds(places.view.window?.isVisible == true ? 500 : 60))
                for focus in ["list", "sidebar", "filter"] where !(focus == "sidebar" && isHidden) {
                    switch focus {
                    case "filter": browser.showFilter(nil)
                    case "sidebar": window.makeFirstResponder(browser.sidebar.table)
                    default: window.makeFirstResponder(list.keyboardView)
                    }
                    combinations += 1
                    for item in toolbar.items where item.action != nil {
                        item.validate()
                        let isOn = item.isEnabled, can = canRun(item, in: window), name = item.itemIdentifier.rawValue
                        if isOn { everOn.insert(name) }
                        if isOn != can { wrong.append("\(name) is \(isOn ? "on" : "grey") and \(can ? "could" : "can’t") run: \(style), sidebar \(isHidden ? "hidden" : "shown"), keyboard in the \(focus)") }
                    }
                }
                window.makeFirstResponder(list.keyboardView)
            }
        }
        if places.isSidebarHidden { places.toggleSidebar(nil) }
        list.setStyle(.list)
        await check("toolbar: grey only when it can’t run, in \(combinations) situations\(wrong.isEmpty ? "" : ": \(wrong.count) wrong, such as \(wrong[0])")") { combinations == 20 && wrong.isEmpty }
        await check("toolbar: no button is always grey") { Set(names).subtracting(everOn).subtracting(["forward"]).isEmpty }

        await besideTheSidebar(browser, folder)

        // On what AppKit made, as a hand does.
        func click(_ name: String) {
            toolbar.items.forEach { $0.validate() }
            Self.click(controls(window)[name])
        }
        let side = toolbar.items[0].itemIdentifier.rawValue
        func place() -> CGFloat? { controls(window)[side].map { $0.convert($0.bounds, to: nil).midX } }
        let shown = place()
        for (focus, view) in [("list", list.keyboardView), ("sidebar", browser.sidebar.table)] {
            window.makeFirstResponder(view)
            click(side)
            await check("toolbar: a click hides the sidebar, with the keyboard in the \(focus)") { places.isSidebarHidden }
            await check("toolbar: it now says Show Sidebar") { toolbar.items[0].label == "Show Sidebar" && toolbar.items[0].toolTip == "Show Sidebar (⌥⌘S)" && toolbar.items[0].image?.accessibilityDescription == "Show Sidebar" }
            await check("toolbar: and nothing hidden has the keyboard") { (window.firstResponder as? NSView)?.isDescendant(of: browser.sidebar.view) != true }
            click(side)
            await check("toolbar: another brings it back") { !places.isSidebarHidden && browser.sidebar.view.frame.width > 100 && toolbar.items[0].label == "Hide Sidebar" }
        }
        places.toggleSidebar(nil)
        try? await Task.sleep(for: .milliseconds(500))
        window.layoutIfNeeded()
        let hidden = place()
        await check("toolbar: the button stays beside the window's own, with the sidebar shown (\(shown ?? 0)) and hidden (\(hidden ?? 0))") { shown.map { $0 > 85 && $0 < 170 } == true && hidden.map { $0 > 85 && $0 < 170 } == true }
        places.toggleSidebar(nil)
        try? await Task.sleep(for: .milliseconds(500))
        click("up")
        await check("toolbar: up") { model.path == PathTools.parent(of: folder) && model.phase == .ready }
        click("back")
        await check("toolbar: back") { model.path == folder && model.phase == .ready }
        click("forward")
        await check("toolbar: forward") { model.path == PathTools.parent(of: folder) && model.phase == .ready }
        for opens in [true, false] {
            click("search")
            await check("toolbar: a click on the search \(opens ? "opens Go to Anything" : "closes it again")") { browser.palette.isVisible == opens }
        }
        window.makeFirstResponder(list.keyboardView)
        // Not the folder above, which nobody knows here and which the storage view would count.
        model.open(folder)
        await check("toolbar: the folder again", quiet: true) { model.path == folder && model.phase == .ready }
        for style in FolderStyle.allCases.reversed() {
            click("view.\(style)")
            await check("toolbar: the view picker shows \(style)") { list.style == style }
        }
        list.setStyle(.list)
        window.makeFirstResponder(list.keyboardView)

        await viewButtonsWork(browser)
        await viewButtonsLook(browser)
        window.makeFirstResponder(list.keyboardView)

        // When nothing in the window has the keyboard, nobody but the window itself is asked.
        window.makeFirstResponder(nil)
        let lost = MenuCommands.all(for: browser).filter { command in
            // macOS's own window and app do these, and are always asked for one that is in front.
            command.obstacle == "Not available now" && !([window, NSApp] as [NSObject]).contains { $0.responds(to: command.item.action!) } && command.item.action != #selector(NSText.selectAll(_:))
        }.map(\.title)
        await check("⌘K offers every command of the window, also when nothing has the keyboard\(lost.isEmpty ? "" : ", but not: " + lost.joined(separator: ", "))") { lost.isEmpty }
        window.makeFirstResponder(list.keyboardView)

        // The manual, which has no button for its sidebar, because that can't be hidden.
        ManualWindowController.prepareForCheck(await ManualLibrary.loading.value)
        guard let manual = ManualWindowController.shared, let page = manual.window, let bar = page.toolbar else { _ = await check("toolbar: the manual opens") { false }; return }
        page.layoutIfNeeded()
        func press(_ name: String) { bar.items.forEach { $0.validate() }; Self.click(controls(page)[name]) }
        func isOn(_ name: String) -> Bool { bar.items.first { $0.itemIdentifier.rawValue == name }.map { $0.validate(); return $0.isEnabled } ?? false }
        manual.open(chapter: 0)
        manual.open(chapter: 1)
        let second = manual.here
        await check("toolbar: the manual has back and forward, and only back can go") { bar.items.filter { $0.action != nil }.map(\.itemIdentifier.rawValue) == ["back", "forward"] && isOn("back") && !isOn("forward") }
        press("back")
        await check("toolbar: back in the manual") { manual.here != second && isOn("forward") }
        press("forward")
        await check("toolbar: forward in the manual") { manual.here == second && !isOn("forward") }
        if CommandLine.arguments.contains("--without-keyboard") { for (name, control) in controls(window).sorted(by: { $0.key < $1.key }) { print("     \(name): \(Swift.type(of: control)) at \(control.convert(control.bounds, to: nil))") } }
    }
}
#endif
