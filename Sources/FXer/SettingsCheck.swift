#if DEBUG || FXER_TOOLS
import AppKit
import FXCore
import SwiftUI
import Vision

/// What Settings says and saves, in windows that are never shown.
extension SelfTest {
    /// A part of Settings, whose words are read from its picture, because SwiftUI tells them to nobody else here.
    final class Page {
        let host: NSView, window: NSWindow

        init(_ part: some View) {
            host = NSHostingView(rootView: part.frame(width: 452))
            window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 500, height: 200), styleMask: [.titled], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = host
        }

        func controls<T: NSView>(_ kind: T.Type) -> [T] {
            func all(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(all) }
            host.layoutSubtreeIfNeeded()
            return all(host).compactMap { $0 as? T }
        }

        func drawn() -> Data {
            host.layoutSubtreeIfNeeded()
            guard let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return Data() }
            host.cacheDisplay(in: host.bounds, to: bitmap)
            return bitmap.tiffRepresentation ?? Data()
        }

        func said() -> String {
            host.layoutSubtreeIfNeeded()
            let size = NSSize(width: host.bounds.width * 3, height: host.bounds.height * 3)
            guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return "" }
            bitmap.size = host.bounds.size
            host.cacheDisplay(in: host.bounds, to: bitmap)
            guard let drawn = bitmap.cgImage else { return "" }
            // The same picture is read rightly or wrongly by how much room is around it, so it is read three times: what is there is in one of them, and what isn't is in none.
            return [0, 30, 60].map { read(drawn, size, margin: $0) }.joined(separator: " | ")
        }

        private func read(_ drawn: CGImage, _ size: NSSize, margin: Int) -> String {
            // On paper of its own: with nothing behind it, black words were lost.
            guard let paper = CGContext(data: nil, width: drawn.width + 2 * margin, height: drawn.height + 2 * margin, bitsPerComponent: 8, bytesPerRow: 0,
                                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return "" }
            paper.setFillColor(.white)
            paper.fill(CGRect(x: 0, y: 0, width: paper.width, height: paper.height))
            paper.draw(drawn, in: CGRect(origin: CGPoint(x: margin, y: margin), size: size))
            guard let picture = paper.makeImage() else { return "" }
            let request = VNRecognizeTextRequest()
            try? VNImageRequestHandler(cgImage: picture).perform([request])
            return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: " ").replacing("’", with: "'")
        }
    }

    private static func pause() async { try? await Task.sleep(for: .milliseconds(200)) }

    static func settings(_ browser: BrowserWindowController) async {
        await themes()
        await scenery()
        await choices(browser)
        await recentFolders()
        await updates()
        await shortScreen()
        await shortcutsOnAShortScreen()
    }

    /// Nothing in this list takes the keyboard, so the keys have to scroll it.
    private static func shortcutsOnAShortScreen() async {
        let real = FittedWindow.room
        defer { FittedWindow.room = real }
        var whole: CGFloat = 0
        for height in [CGFloat(2000), 700] {
            let room = NSRect(x: 0, y: 60, width: 1400, height: height)
            FittedWindow.room = { _ in room }
            let window = ShortcutsWindow.make(ShortcutsView.current())
            await pause()
            let clip = window.scroll.contentView, page = window.scroll.documentView?.frame.height ?? 0, end = page - clip.bounds.height
            if height == 2000 {
                whole = page
                await check("shortcuts: with room for them, all \(page) points show, and nothing scrolls") { page > 700 && end == 0 && window.frame.height < height }
                window.close()
                continue
            }
            await check("shortcuts: on a short screen the window is \(window.frame.height) points high, of \(height), and its title bar can be reached") {
                window.frame.height <= height && window.frame.maxY <= room.maxY && window.frame.minY >= room.minY && page == whole && end > 0
            }
            func type(_ key: NSEvent.SpecialKey, _ flags: NSEvent.ModifierFlags = []) {
                let text = String(key.unicodeScalar)
                if let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: text, charactersIgnoringModifiers: text, isARepeat: false, keyCode: 0) { window.sendEvent(event) }
            }
            var places: [CGFloat] = []
            for key in [NSEvent.SpecialKey.downArrow, .upArrow, .pageDown, .end, .home] {
                type(key, .function)
                places.append(clip.bounds.minY)
            }
            await check("shortcuts: the keys scroll to the last line and back: \(places), of \(end)") { places.count == 5 && places[0] > 0 && places[1] == 0 && places[2] > places[0] && places[3] == end && places[4] == 0 }
            window.close()
        }
    }

    /// The window as it is, with room for all of it and then with less.
    private static func shortScreen() async {
        let real = FittedWindow.room
        defer { (FittedWindow.room, Updates.pretended) = (real, nil) }
        Updates.pretended = false
        var whole: CGFloat = 0
        for height in [CGFloat(2000), 700] {
            let room = NSRect(x: 0, y: 60, width: 1400, height: height)
            FittedWindow.room = { _ in room }
            let window = SettingsWindow.make()
            await pause()
            guard let content = window.contentView else { continue }
            func all(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(all) }
            let scroll = all(content).compactMap { $0 as? NSScrollView }.first
            let page = scroll?.documentView?.frame.height ?? content.frame.height, shown = scroll?.contentView.bounds.height ?? content.frame.height
            if height == 2000 {
                whole = page
                await check("settings: with room for them, all \(page) points show, and nothing scrolls") { page > 700 && shown == page && window.frame.height < height }
                window.close()
                continue
            }
            await check("settings: on a short screen the window is \(window.frame.height) points high, of \(height), and its title bar can be reached") {
                window.frame.height <= height && window.frame.maxY <= room.maxY && window.frame.minY >= room.minY
            }
            await check("settings: and what is in it is as high as before: \(page)") { page == whole }
            func scrollTo(_ y: CGFloat) {
                scroll?.contentView.scroll(to: NSPoint(x: 0, y: y))
                scroll.map { $0.reflectScrolledClipView($0.contentView) }
            }
            // By height only: the window opens on whichever display is in use, and that can lie left or right of the pretended screen.
            func isShown(_ view: NSView?) -> Bool {
                guard let view else { return false }
                let place = window.convertToScreen(view.convert(view.bounds, to: nil))
                return view.visibleRect.height >= view.bounds.height && place.minY >= room.minY && place.maxY <= room.maxY
            }
            let box = all(content).compactMap { $0 as? NSButton }.last, first = all(content).first { $0 is ThemeButton }
            await check("settings: the last one is further down") { box != nil && !isShown(box) }
            scrollTo(page - shown)
            await check("settings: and can be scrolled to") { isShown(box) && !isShown(first) }
            click(box)
            await check("settings: a click there switches it on") { Updates.pretended == true }
            // Whatever takes the keyboard, from the far end of the page each time. Tab itself does nothing in a window that isn't in use, also in a plain one.
            let users = all(content).filter { $0.acceptsFirstResponder && $0.bounds.height < shown }
            var unseen: [String] = []
            for user in users {
                let y = scroll.map { user.convert(user.bounds, to: $0.documentView).midY } ?? 0
                window.makeFirstResponder(nil)
                scrollTo(y < page / 2 ? page - shown : 0)
                window.makeFirstResponder(user)
                if !isShown(user) { unseen.append("\(Swift.type(of: user)) at \(Int(y))") }
            }
            await check("settings: where the keyboard goes, the page follows, to each of \(users.count); not to \(unseen)") { users.count > 6 && unseen.isEmpty }
            // SwiftUI's own buttons and boxes take it only when the Mac lets Tab stop at everything. Then this is asked for them, too.
            scrollTo(0)
            if let box { window.reveal(box) }
            await check("settings: and to the last one") { isShown(box) }
            window.close()
        }
    }

    /// In a copy that was built here. What a shared one does is tried by scripts/rehearse.sh.
    private static func updates() async {
        let page = Page(UpdateToggle())
        await pause()
        let words = page.said()
        await check("updates: Settings says why a copy built here has none: \(words)") { words.contains("Keep FXer up to date") && words.contains("doesn't update itself") }
        let command = MenuCommands.all().first { $0.item.action == #selector(AppDelegate.checkForUpdates) }
        await check("updates: and so does the command: \(command?.obstacle ?? "nothing")") { command?.obstacle?.contains("built on a Mac") == true }
    }

    /// By a click on each picture, and from the menu while Settings is open.
    private static func themes() async {
        let before = (Settings.theme, Settings.scenery)
        (Settings.theme, Settings.scenery) = (.rain, .full)
        let page = Page(VStack { ThemePicker(); SceneryPicker() })
        await pause()
        let buttons = page.controls(ThemeButton.self)
        await check("theme: there is a picture for each, in one group of radio buttons: \(buttons.map { "\($0.theme) \($0.accessibilityRole()?.rawValue ?? "none") \($0.accessibilityLabel() ?? "none")" })") {
            buttons.map(\.theme) == WindowTheme.allCases && buttons.allSatisfy { $0.superview === buttons[0].superview && $0.accessibilityRole() == .radioButton && $0.accessibilityLabel() == $0.theme.title }
        }
        for theme in [WindowTheme.dusk, .door, .rain, .door] {
            click(buttons.first { $0.theme == theme })
            await pause()
            let words = page.said()
            await check("theme: a click chooses \(theme), and the line below Scenery is about it: \(words)") {
                Settings.theme == theme && Look.shared.theme == theme && buttons.filter { $0.state == .on }.map(\.theme) == [theme] && words.contains(Scenery.full.words(in: theme).dropLast())
            }
        }
        let item = NSMenuItem()
        item.representedObject = WindowTheme.dusk.rawValue
        AppDelegate.shared.chooseTheme(item)
        await pause()
        await check("theme: chosen in the menu, it is chosen in Settings, too") { Settings.theme == .dusk && buttons.filter { $0.state == .on }.map(\.theme) == [.dusk] }
        await check("theme: each picture is painted") { buttons.allSatisfy { $0.painted != nil } }
        Settings.scenery = .off
        await pause()
        let words = page.said()
        await check("theme: and Off says that the colours stay: \(words)") { words.contains(Scenery.off.words(in: .dusk).dropLast()) }
        (Settings.theme, Settings.scenery) = before
    }

    private static func scenery() async {
        let before = Settings.scenery, realMac = Settings.macDisplay
        Settings.scenery = .full
        let page = Page(SceneryPicker())
        await pause()
        guard let control = page.controls(NSSegmentedControl.self).first else { _ = await check("scenery: there is a choice") { false }; return }
        for (index, scenery) in [(2, Scenery.off), (0, .full), (1, .soft), (2, .off), (1, .soft), (0, .full)] {
            // The three are equally wide.
            click(at: control.convert(NSPoint(x: control.bounds.width * (CGFloat(index) + 0.5) / 3, y: control.bounds.midY), to: nil), in: page.window)
            await pause()
            let words = page.said()
            await check("scenery: \(scenery) is chosen, and it says: \(words)") { Settings.scenery == scenery && words.contains(scenery.words(in: Settings.theme).dropLast()) && !words.contains("Not showing") && !words.contains("for now") }
        }
        // The Mac's settings change while the window is open.
        for mac in [MacDisplay(reducesTransparency: true), .init(reducesTransparency: true, increasesContrast: true), .init(increasesContrast: true), .init()] {
            Settings.macDisplay = { mac }
            NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
            await pause()
            let words = page.said()
            await check("scenery: the Mac's own settings are named as soon as they change: \(words)") {
                Settings.shownScenery == (mac.hidesSky ? .off : .full) && words.contains(Scenery.full.words(in: Settings.theme)) && words.contains("Not showing") == mac.hidesSky
                    && words.contains("Reduce transparency") == mac.reducesTransparency && words.contains("Increase contrast") == mac.increasesContrast
            }
        }
        Settings.macDisplay = realMac
        NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
        Settings.scenery = before
    }

    /// An agent or app that can't be found now stays the choice, and Settings says what is used until it is back.
    private static func choices(_ browser: BrowserWindowController) async {
        let agents = Agents.shared, launcher = Launcher.shared, usual = agents.found, apps = launcher.apps
        let some = Agent.known.filter { $0.note == nil }.prefix(2).map { Agent.Installed(agent: $0, path: "/usr/local/bin/" + $0.command) }
        guard some.count == 2, let zed = KnownApp.all.first(where: { $0.name == "Zed" }), let ghostty = KnownApp.all.first(where: { $0.name == "Ghostty" }),
              let terminal = apps.first(where: { $0.known.role == .terminal && $0.known != ghostty }), let editor = apps.first(where: { $0.known.role == .editor && $0.known != zed }) else {
            _ = await check("choices: agents and apps to choose from") { false }
            return
        }
        let chosen = some[0].agent.name, other = some[1].agent.name
        for (name, first) in [("found at first", some), ("not found yet when Settings opens", [])] {
            Settings.agent = chosen
            agents.found = first
            let page = Page(HabitPickers(showsAgent: true))
            await pause()
            agents.found = [some[1]]
            await pause()
            await check("choices: \(chosen), \(name), stays the choice when only \(other) is there") { Settings.agent == chosen }
            Settings.agent = chosen
            let words = page.said()
            await check("choices: and it says so: \(words)") { words.contains("\(chosen) wasn't found, so \(other) is used until it is back") }
            agents.found = some
            await pause()
            await check("choices: \(chosen) is back, and nothing more is said") { Settings.agent == chosen && agents.preferred?.agent.name == chosen && !page.said().contains("wasn't found") }
        }
        // Starting what stands in for it is no choice either.
        agents.found = [some[1]]
        var plans = 0
        launcher.scripted = { _ in plans += 1 }
        browser.openAgent(nil)
        await check("choices: starting \(other) instead leaves \(chosen) the choice") { plans == 1 && Settings.agent == chosen }
        launcher.scripted = nil

        (Settings.editor, Settings.terminal) = (zed.id, ghostty.id)
        launcher.apps = [editor, terminal]
        let page = Page(HabitPickers(showsAgent: true))
        await pause()
        let words = page.said()
        for (gone, used) in [(zed.name, editor.known.name), (ghostty.name, terminal.known.name)] {
            await check("choices: \(gone) is gone, and it says so: \(words)") { words.contains("\(gone) wasn't found, so \(used) is used until it is back") }
        }
        await check("choices: and both stay the choice") { Settings.editor == zed.id && Settings.terminal == ghostty.id }
        // Somebody picks what is there.
        let menus = page.controls(NSPopUpButton.self)
        for (what, name) in [("editor", editor.known.name), ("terminal", terminal.known.name), ("agent", other)] {
            if let menu = menus.first(where: { $0.itemTitles.contains(name) }), let item = menu.itemTitles.firstIndex(of: name) { menu.menu?.performActionForItem(at: item) }
            await pause()
            await check("choices: picking another \(what) is a choice") { (what == "editor" ? Settings.editor == editor.known.id : what == "terminal" ? Settings.terminal == terminal.known.id : Settings.agent == other) }
        }
        await check("choices: and then nothing is said") { !page.said().contains("wasn't found") }
        launcher.apps = apps
        agents.found = usual
        (Settings.editor, Settings.terminal, Settings.agent) = (nil, nil, nil)
    }

    private static func recentFolders() async {
        let before = Settings.habits
        Settings.habits = .init()
        // SwiftUI draws the button itself, so it is judged by looking the same as in a Settings window opened now.
        let page = Page(RecentFolders())
        await pause()
        let empty = page.drawn()
        for (what, visits) in [("a folder visited while Settings is open can be forgotten", true), ("and not twice", false)] {
            if visits { Settings.habits.visit("/tmp") } else { Settings.habits = .init() }
            await pause()
            let fresh = Page(RecentFolders())
            await pause()
            await check("recent folders: \(what)") { !page.drawn().isEmpty && page.drawn() == fresh.drawn() && (page.drawn() == empty) != visits }
        }
        Settings.habits = before
    }
}
#endif
