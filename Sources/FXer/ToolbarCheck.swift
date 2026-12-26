#if DEBUG || FXER_TOOLS
import AppKit
import FXCore
import SwiftUI
import Vision

/// Every button in every toolbar: it is grey only when what it does can't be done, and a click on what AppKit made of it does it.
extension SelfTest {
    /// The controls that AppKit made for the items, by identifier.
    /// In full screen the toolbar is in a window of its own.
    private static func controls(_ window: NSWindow) -> [String: NSControl] {
        func all(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(all) }
        var found: [String: NSControl] = [:]
        for view in NSApp.windows.compactMap({ $0.contentView?.superview }).flatMap(all) where "\(Swift.type(of: view))".contains("ToolbarItemViewer") {
            guard view.responds(to: NSSelectorFromString("item")), let item = view.value(forKey: "item") as? NSToolbarItem, item.toolbar === window.toolbar else { continue }
            found[item.itemIdentifier.rawValue] = all(view).compactMap { $0 as? NSControl }.first { $0 is NSButton || $0 is NSSegmentedControl }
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
        for isHidden in [true, false] {
            window.toolbar?.validateVisibleItems()
            let button = controls(window)["sidebar"] as? NSButton
            await check("toolbar: in full screen the button is there, and not grey") { button?.isEnabled == true && button?.window !== window && (button?.window?.frame.contains(button?.accessibilityFrame().origin ?? .zero) ?? false) }
            button?.performClick(nil)
            await check("toolbar: a click \(isHidden ? "hides the sidebar" : "brings it back") there") { browser.scene.places.isSidebarHidden == isHidden }
            try? await Task.sleep(for: .milliseconds(500))
        }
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

        let names = toolbar.items.filter { $0.action != nil || $0 is NSToolbarItemGroup }.map(\.itemIdentifier.rawValue)
        await check("toolbar: buttons found: \(names.joined(separator: ", "))") { names.count == 5 && names.allSatisfy { controls(window)[$0] != nil } }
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
        await check("toolbar: grey only when it can’t run, in \(combinations) situations\(wrong.isEmpty ? "" : ": \(wrong.count) wrong, such as \(wrong[0])")") { combinations == 15 && wrong.isEmpty }
        await check("toolbar: no button is always grey") { Set(names).subtracting(everOn).subtracting(["forward"]).isEmpty }

        // On what AppKit made, as a hand does.
        func click(_ name: String, _ segment: Int? = nil) {
            toolbar.items.forEach { $0.validate() }
            guard let control = controls(window)[name] else { return }
            if let segments = control as? NSSegmentedControl, let segment {
                segments.selectedSegment = segment
                segments.sendAction(segments.action, to: segments.target)
            } else { (control as? NSButton)?.performClick(nil) }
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
        for (index, style) in FolderStyle.allCases.enumerated().reversed() {
            click("views", index)
            await check("toolbar: the view picker shows \(style)") { list.style == style }
        }
        list.setStyle(.list)
        window.makeFirstResponder(list.keyboardView)

        // The manual, which has no button for its sidebar, because that can't be hidden.
        ManualWindowController.prepareForCheck(await ManualLibrary.loading.value)
        guard let manual = ManualWindowController.shared, let page = manual.window, let bar = page.toolbar else { _ = await check("toolbar: the manual opens") { false }; return }
        page.layoutIfNeeded()
        func press(_ name: String) { bar.items.forEach { $0.validate() }; (controls(page)[name] as? NSButton)?.performClick(nil) }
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

    /// The sentence below the choice, in a window that is never shown. Picked with the control itself, because that is where it went stale.
    static func scenery() async {
        func all(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(all) }
        let before = Settings.scenery, realMac = Settings.macDisplay, host = NSHostingView(rootView: SceneryPicker().frame(width: 452))
        Settings.scenery = .full
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 500, height: 200), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        /// Read from the picture, because SwiftUI tells its words to nobody else here.
        func said() -> String {
            host.layoutSubtreeIfNeeded()
            let size = NSSize(width: host.bounds.width * 3, height: host.bounds.height * 3)
            guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return "" }
            bitmap.size = host.bounds.size
            host.cacheDisplay(in: host.bounds, to: bitmap)
            // On paper of its own: with nothing behind it, black words were lost.
            guard let drawn = bitmap.cgImage, let paper = CGContext(data: nil, width: drawn.width, height: drawn.height, bitsPerComponent: 8, bytesPerRow: 0,
                                                                    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return "" }
            let place = CGRect(origin: .zero, size: size)
            paper.setFillColor(.white)
            paper.fill(place)
            paper.draw(drawn, in: place)
            guard let picture = paper.makeImage() else { return "" }
            let request = VNRecognizeTextRequest()
            try? VNImageRequestHandler(cgImage: picture).perform([request])
            return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: " ")
        }
        try? await Task.sleep(for: .milliseconds(300))
        guard let control = all(host).compactMap({ $0 as? NSSegmentedControl }).first else { _ = await check("scenery: there is a choice: \(all(host).map { "\(Swift.type(of: $0))" })") { false }; return }
        for (index, scenery) in [(2, Scenery.off), (0, .full), (1, .soft), (2, .off), (1, .soft), (0, .full)] {
            control.selectedSegment = index
            control.sendAction(control.action, to: control.target)
            try? await Task.sleep(for: .milliseconds(150))
            let words = said()
            await check("scenery: \(scenery) is chosen, and it says: \(words)") { Settings.scenery == scenery && words.contains(scenery.words.dropLast()) && !words.contains("Not showing") && !words.contains("for now") }
        }
        // The Mac's settings change while the window is open.
        for mac in [MacDisplay(reducesTransparency: true), .init(reducesTransparency: true, increasesContrast: true), .init(increasesContrast: true), .init()] {
            Settings.macDisplay = { mac }
            NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
            try? await Task.sleep(for: .milliseconds(150))
            var words = said()
            for _ in 0..<20 where words.contains("Not showing") != mac.hidesSky { try? await Task.sleep(for: .milliseconds(50)); words = said() }
            await check("scenery: the Mac's own settings are named as soon as they change: \(words)") {
                Settings.shownScenery == (mac.hidesSky ? .off : .full) && words.contains(Scenery.full.words) && words.contains("Not showing") == mac.hidesSky
                    && words.contains("Reduce transparency") == mac.reducesTransparency && words.contains("Increase contrast") == mac.increasesContrast
            }
        }
        Settings.macDisplay = realMac
        NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
        Settings.scenery = before
        window.contentView = nil
    }
}
#endif
