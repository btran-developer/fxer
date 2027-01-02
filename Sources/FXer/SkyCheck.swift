#if DEBUG || FXER_TOOLS
import AppKit
import FXCore

/// Checks the look: that the weather tells the truth, that text can be read on it, and that nothing moves by itself.
/// Needs no keyboard, so it also runs alone: `--sky-check --folder /an/empty/temporary/folder`.
enum SkyCheck {
    private(set) static var checks = 0, failures = 0

    static func run(_ browser: BrowserWindowController, in root: String) async {
        // Before anything else, in a window as it opens: later changes work out the Tab order anew. AppKit takes some
        // of its own views away again in the first moments, which must not cut the way.
        try? await Task.sleep(for: .seconds(1))
        await check("Tab leads from the list to the places and back, as soon as the window is there") { leads(from: browser.list.table, to: browser.sidebar.table) && leads(from: browser.sidebar.table, to: browser.list.table) }
        for (what, change) in [("columns and back", { browser.showAsColumns(nil); browser.showAsList(nil) }), ("the preview beside the list, and without it again", { browser.toggleSidePreview(nil); browser.toggleSidePreview(nil) }),
                               ("a tab that came and went", { AppDelegate.shared.openTab(at: root, beside: browser.window); browser.window?.tabbedWindows?.first { $0 !== browser.window }?.close() })] as [(String, () -> Void)] {
            change()
            try? await Task.sleep(for: .milliseconds(500))
            await check("and after \(what)") { leads(from: browser.list.table, to: browser.sidebar.table) && leads(from: browser.sidebar.table, to: browser.list.table) }
        }
        // As a key or the menu does it, with the keyboard in the list.
        let places = browser.scene.children.first as? NSSplitViewController
        for isHidden in [true, false] {
            browser.list.table.tryToPerform(#selector(NSSplitViewController.toggleSidebar(_:)), with: nil)
            await check("the places \(isHidden ? "go" : "come back") when the list asks for it") { places?.splitViewItems.first?.isCollapsed == isHidden }
        }
        for _ in 0..<2 { browser.list.table.tryToPerform(#selector(NSSplitViewController.toggleSidebar(_:)), with: nil) }
        try? await Task.sleep(for: .seconds(1))
        await check("asked twice in a hurry, they stay") { places?.splitViewItems.first?.isCollapsed == false && browser.sidebar.view.convert(browser.sidebar.view.bounds, to: nil).minX == 0 && browser.sidebar.view.frame.width >= 184 }
        // It slides, and then the window can't be seen anymore or movement is switched off, so that the next one is done at once.
        for isHidden in [false, true] {
            if isHidden { browser.scene.places.setSidebar(isHidden: true) }
            browser.list.table.tryToPerform(#selector(NSSplitViewController.toggleSidebar(_:)), with: nil)
            let wasStill = Motion.isStill
            Motion.isStill = true
            browser.list.table.tryToPerform(#selector(NSSplitViewController.toggleSidebar(_:)), with: nil)
            Motion.isStill = wasStill
            try? await Task.sleep(for: .seconds(1))
            await check("asked for the opposite while they slide and nobody can see it, the places \(isHidden ? "stay away" : "stay")") { !browser.scene.places.isSliding && places?.splitViewItems.first?.isCollapsed == isHidden }
            browser.scene.places.setSidebar(isHidden: false)
        }
        // Tiled or dragged narrow right after that, when they may still slide.
        if let window = browser.window {
            let frame = window.frame
            for isHidden in [true, false] {
                browser.list.table.tryToPerform(#selector(NSSplitViewController.toggleSidebar(_:)), with: nil)
                window.setFrame(NSRect(origin: frame.origin, size: NSSize(width: 580, height: 320)), display: true)
                await check("made narrow while the places \(isHidden ? "go" : "come back"), everything fits and the name stays in the toolbar", { "\(browser.scene.places.view.frame.width) in \(window.frame.width)" }) {
                    window.layoutIfNeeded()
                    return window.frame.width == 580 && abs(browser.scene.places.view.frame.width - 580) < 0.5 && browser.scene.name.window === window && places?.splitViewItems.first?.isCollapsed == true
                }
                window.setFrame(frame, display: true)
                await check("and wide again, the places are \(isHidden ? "gone" : "there")") { places?.splitViewItems.first?.isCollapsed == isHidden && abs(browser.scene.places.view.frame.width - frame.width) < 0.5 }
            }
        }
        let before = Settings.scenery, appearance = NSApp.appearance
        Settings.scenery = .full
        // All of them, as on a real Mac.
        Settings.favourites = Places.standard.map(\.path)
        browser.sidebar.reload()
        await check("the standard places are there", { "\(browser.sidebar.rows.count) rows" }) { browser.sidebar.rows.count == Places.standard.count + 4 }
        let usual = Settings.theme
        Settings.theme = .rain
        let sizes = [Weather.still, .clear, .rain, .storm].flatMap { weather in Artwork.clouds(in: weather, .rain).map { ($0, CloudPictures.picture(of: $0, weather, night: false, .rain)) } }
        let wrong = sizes.filter { cloud, picture in picture.map { CGFloat($0.width) != cloud.bounds.width * 2 || CGFloat($0.height) != cloud.bounds.height * 2 } ?? true }
        report("every painted cloud is there, in the size it is given", wrong.isEmpty, wrong.map(\.0.name).joined(separator: ", "))
        await weather(browser, root + "/sky")
        for theme in WindowTheme.allCases {
            Settings.theme = theme
            await setting(browser)
            await contrast(browser)
            if theme == .rain { await inTwoPieces(browser) }
        }
        await themes(browser, in: root)
        for theme in WindowTheme.allCases {
            Settings.theme = theme
            await bars(browser, in: root)
        }
        Settings.theme = usual
        report("lists and files fade into the sheet, the palette into its own colour, and the places into the sky",
               scrolls(in: browser.scene.sheet.view).allSatisfy { !$0.fadesByMask && $0.fadeColour == Theme.page } && scrolls(in: browser.palette.contentView).allSatisfy { $0.fadeColour == Theme.palette }
                   && scrolls(in: browser.sidebar.view).allSatisfy(\.fadesByMask))
        NSApp.appearance = appearance
        Settings.scenery = before
        for theme in WindowTheme.allCases {
            Settings.theme = theme
            colours()
        }
        Settings.theme = usual
    }

    /// After the rain is what all of this was first written for.
    private static var themeName: String { Settings.theme == .rain ? "" : "\(Settings.theme.title): " }

    private static func leads(from start: NSView, to end: NSView) -> Bool {
        var view = start.nextValidKeyView, seen = 0
        while let next = view, next !== start, seen < 50 {
            if next === end { return true }
            view = next.nextValidKeyView
            seen += 1
        }
        return false
    }

    static func report(_ what: String, _ isRight: Bool, _ detail: String = "") {
        checks += 1
        if !isRight { failures += 1 }
        print((isRight ? "ok    " : "FAIL  ") + what + (isRight || detail.isEmpty ? "" : ": " + detail))
    }

    static func check(_ what: String, _ detail: () -> String = { "" }, _ condition: () -> Bool) async {
        for _ in 0..<80 where !condition() { try? await Task.sleep(for: .milliseconds(50)) }
        report(what, condition(), detail())
    }

    // MARK: Full screen

    /// Plays AppKit: a window with nothing in it but a toolbar, over the main one or above it. Whether AppKit's own looks like this only full screen can tell.
    static func pretendToolbar(over window: NSWindow, height: CGFloat, isAbove: Bool) -> NSWindow {
        let made = NSWindow(contentRect: NSRect(x: window.frame.minX, y: window.frame.maxY - (isAbove ? 0 : height), width: window.frame.width, height: height), styleMask: [.borderless], backing: .buffered, defer: true)
        made.isReleasedWhenClosed = false
        made.contentView = NSView(frame: NSRect(origin: .zero, size: made.frame.size))
        // As AppKit's own, which grows for the tabs and leaves what is in it as it was.
        made.contentView?.autoresizesSubviews = false
        return made
    }

    /// How far two pictures are apart at most, from 0 to 1, at places all over. The first begins `from` points further down in the other.
    private static func difference(_ one: NSBitmapImageRep?, _ other: NSBitmapImageRep?, from otherTop: CGFloat = 0, height: CGFloat) -> CGFloat {
        guard let one, let other else { return 1 }
        var most: CGFloat = 0
        for x in stride(from: 4, to: min(one.pixelsWide, other.pixelsWide), by: 23) {
            for y in stride(from: 0, to: Int(height * 2), by: 7) {
                guard let a = one.colorAt(x: x, y: y), let b = other.colorAt(x: x, y: y + Int(otherTop * 2)) else { return 1 }
                most = max(most, abs(a.redComponent - b.redComponent), abs(a.greenComponent - b.greenComponent), abs(a.blueComponent - b.blueComponent))
            }
        }
        return most
    }

    private static func inTwoPieces(_ browser: BrowserWindowController) async {
        guard let window = browser.window else { return report("full screen: there is a window", false) }
        let scene = browser.scene, sky = scene.sky, usual = sky.weather, scenery = Settings.scenery, appearance = NSApp.appearance
        await check("in a window, nothing is laid behind the toolbar") { scene.fullScreen.strip == nil && window.titlebarAppearsTransparent }
        for isAbove in [false, true] {
            let host = pretendToolbar(over: window, height: 90, isAbove: isAbove), place = isAbove ? "above the window" : "over the window"
            let buttons = NSView(frame: NSRect(x: 0, y: 0, width: 50, height: 50))
            host.contentView?.addSubview(buttons)
            scene.fullScreen.follow(host)
            guard let strip = scene.fullScreen.strip else { report("full screen, toolbar \(place): the sky is there", false); continue }
            report("full screen, toolbar \(place): the sky fills it, behind the buttons", host.contentView?.subviews.first === strip && strip.frame == host.contentView?.bounds)
            for (name, isDark) in [("day", false), ("night", true)] {
                NSApp.appearance = NSAppearance(named: isDark ? .darkAqua : .aqua)
                for weather in [Weather.clear, .rain, .storm, .still] {
                    scene.show(weather)
                    // As one view of the whole size would paint it.
                    let whole = SkyView(weather: weather)
                    let height = window.frame.height + (isAbove ? 90 : 0)
                    whole.frame = NSRect(x: 0, y: 0, width: window.frame.width, height: height)
                    await check("full screen, toolbar \(place), \(weather) by \(name): one sky without a step", { "\(sky.state)" }) {
                        scene.fullScreen.update()
                        whole.sidebarTextEnd = sky.sidebarTextEnd + (isAbove ? 90 : 0)
                        whole.titleEnd = sky.titleEnd
                        let picture = whole.picture(), step = isAbove ? 90.0 : 0
                        return strip.weather == weather && difference(strip.picture(), picture, height: 90) < 0.03 && difference(sky.picture(), picture, from: step, height: height - step) < 0.03
                    }
                }
            }
            NSApp.appearance = appearance
            for new in [Scenery.off, .soft, .full] {
                Settings.scenery = new
                await check("full screen, toolbar \(place): scenery \(new) holds there, too") { isAbove || difference(strip.picture(), sky.picture(), height: 90) < 0.03 }
            }
            // Tabs came.
            host.setFrame(NSRect(x: host.frame.minX, y: host.frame.minY - (isAbove ? 0 : 36), width: host.frame.width, height: 126), display: false)
            await check("full screen, toolbar \(place): it grows with the tabs") { strip.frame.height == 126 && (isAbove ? sky.part?.offset.y == 126 : difference(strip.picture(), sky.picture(), height: 126) < 0.03) }
            scene.fullScreen.follow(nil)
            await check("full screen, toolbar \(place): it goes, and the sky of the window is whole again") { strip.superview == nil && scene.fullScreen.strip == nil && sky.part == nil && host.appearance == nil }
        }
        (NSApp.appearance, Settings.scenery) = (appearance, scenery)
        scene.show(usual)
    }

    // MARK: Weather

    private static func weather(_ browser: BrowserWindowController, _ base: String) async {
        let files = FileManager.default, repo = base + "/repo", model = browser.model, sky = browser.scene.sky, pill = browser.list.projectBar.changes
        func write(_ name: String, _ text: String) { files.createFile(atPath: repo + "/" + name, contents: Data(text.utf8)) }
        func git(_ arguments: String...) async {
            let process = Process()
            process.executableURL = URL(filePath: Git.executable!)
            process.arguments = ["-C", repo, "-c", "user.name=T", "-c", "user.email=t@example.com", "-c", "init.defaultBranch=main", "-c", "commit.gpgsign=false", "-c", "core.hooksPath=/dev/null"] + arguments
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            await withCheckedContinuation { continuation in
                process.terminationHandler = { _ in continuation.resume() }
                do { try process.run() } catch { continuation.resume() }
            }
        }
        func now() -> String { "\(sky.weather), “\(pill.title)”" }
        for folder in [repo, base + "/plain"] { try? files.createDirectory(atPath: folder, withIntermediateDirectories: true) }
        write("a.txt", "1\n")
        write("b.txt", "1\n")
        await git("init", "-q")
        await git("add", "-A")
        await git("commit", "-qm", "one")

        model.open(repo)
        await check("the sky is clear with nothing to commit", now) { sky.weather == .clear && pill.title == "All clean" }
        write("a.txt", "2\n")
        await check("it rains when a file is changed", now) { sky.weather == .rain && pill.title == "1 change" }
        await git("commit", "-qam", "two")
        await check("and clears up after the commit", now) { sky.weather == .clear && pill.title == "All clean" }
        await git("checkout", "-qb", "side", "HEAD~1")
        for name in ["a.txt", "b.txt"] { write(name, "3\n") }
        await git("commit", "-qam", "three")
        await git("merge", "-q", "main")
        await check("a conflict brings a storm", now) { sky.weather == .storm && pill.title == "1 conflict" }
        report("in which the window is dark, and the sheet as before",
               browser.window?.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua && browser.scene.sheet.view.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == (SkyView.isNight ? .darkAqua : .aqua))
        model.open(base + "/plain")
        await check("it is still outside a project", now) { sky.weather == .still && model.project == nil }
        report("and the window is as before", browser.window?.appearance == nil)
        await check("nothing in the sky moves once it has changed") { !sky.isMoving }
        let picture = sky.picture()?.tiffRepresentation, state = sky.state
        try? await Task.sleep(for: .seconds(1))
        report("and a second later it is the same picture", !sky.isMoving && picture != nil && sky.picture()?.tiffRepresentation == picture, "before: \(state); after: \(sky.state)")
    }

    // MARK: Setting

    private static func setting(_ browser: BrowserWindowController) async {
        let scene = browser.scene, sky = scene.sky
        /// How much the sky differs from left to right, which plain colours don't.
        func painted() -> Double {
            guard let picture = sky.picture() else { return -1 }
            var most = 0.0
            for y in stride(from: 20, to: picture.pixelsHigh, by: 40) {
                let row = stride(from: 10, to: picture.pixelsWide, by: 24).compactMap { light(picture, $0, y) }
                most = max(most, (row.max() ?? 0) - (row.min() ?? 0))
            }
            return most
        }
        Settings.scenery = .full
        scene.show(.rain)
        await check("the rain has come") { !sky.isMoving }
        let full = painted()
        Settings.scenery = .soft
        let soft = painted()
        Settings.scenery = .off
        let off = painted()
        report("\(themeName)Scenery: Soft shows less than Full, and Off nothing", full > 0.1 && soft < full * 0.8 && soft > 0.01 && off >= 0 && off < 0.005, "\(full), \(soft), \(off)")
        scene.show(.storm)
        report("with it off, a storm does not darken the window", browser.window?.appearance == nil)
        report("nor does anything move", !sky.isMoving)
        Settings.scenery = .full
        report("and with it on, it does", SkyView.isNight || browser.window?.appearance != nil)
    }

    // MARK: Contrast

    /// Every text on the sky against the lightest and the darkest point of the picture around it, in every weather, by day and by night.
    private static func contrast(_ browser: BrowserWindowController) async {
        let scene = browser.scene, sky = scene.sky, frame = browser.window!.frame
        // Deep in a project, where all of the header is on show.
        browser.naming?.cancel()
        scene.name.show(HeaderSteps("/a/harbor/src/components", title: "components", root: "/a/harbor"), path: "/a/harbor/src/components", facts: [])
        defer { browser.nameFolder() }
        for name in [NSAppearance.Name.aqua, .darkAqua] {
            NSApp.appearance = NSAppearance(named: name)
            try? await Task.sleep(for: .milliseconds(200))
            for scenery in Scenery.allCases {
                Settings.scenery = scenery
                for weather in Weather.allCases {
                    scene.show(weather)
                    var worst = (ratio: 99.0, what: "nothing"), seen = 0, inHeader = 0, line = 99.0
                    for size in [NSSize(width: 980, height: 600), NSSize(width: 620, height: 400), NSSize(width: 1500, height: 900)] {
                        browser.window?.setFrame(NSRect(origin: frame.origin, size: size), display: true)
                        browser.window?.contentView?.layoutSubtreeIfNeeded()
                        guard let picture = sky.picture() else { continue }
                        let places = labels(in: browser.sidebar.view).map { (view: $0 as NSView, place: NSRect(x: 0, y: 0, width: min($0.bounds.width, $0.intrinsicContentSize.width), height: $0.bounds.height), colour: $0.textColor!, words: $0.stringValue) }
                        let header = scene.name.words.parts.map { (view: scene.name.words as NSView, place: $0.place, colour: $0.colour, words: $0.text) }
                        inHeader = max(inHeader, header.count)
                        // The slashes between the names are no text, but have to be seen.
                        for (left, right) in zip(header, header.dropFirst()) {
                            let area = sky.convert(left.view.convert(NSRect(x: left.place.maxX, y: left.place.minY, width: right.place.minX - left.place.maxX, height: left.place.height), to: nil), from: nil)
                            left.view.effectiveAppearance.performAsCurrentDrawingAppearance {
                                for x in [area.minX, area.midX, area.maxX] { for y in [area.minY, area.maxY] { if let back = light(picture, Int(x * 2), Int(y * 2)) { line = min(line, ratio(light(Theme.onSkyLine), back)) } } }
                            }
                        }
                        for (label, place, colour, words) in places + header where label.window != nil {
                            // Only as much as the words take, and only what shows.
                            var area = label.convert(place, to: nil)
                            if !label.isDescendant(of: scene.name), let clip = browser.sidebar.table.enclosingScrollView { area = area.intersection(clip.convert(clip.bounds, to: nil)) }
                            area = sky.convert(area, from: nil).intersection(sky.bounds)
                            guard area.width > 4, area.height > 4 else { continue }
                            seen += 1
                            var ink = 0.0
                            label.effectiveAppearance.performAsCurrentDrawingAppearance { ink = light(colour) }
                            for y in stride(from: Int(area.minY * 2), to: Int(area.maxY * 2), by: 3) {
                                for x in stride(from: Int(area.minX * 2), to: Int(area.maxX * 2), by: 3) {
                                    guard let back = light(picture, x, y) else { continue }
                                    let ratio = ratio(ink, back)
                                    if ratio < worst.ratio { worst = (ratio, "“\(words)” at \(Int(size.width)) × \(Int(size.height))") }
                                }
                            }
                        }
                    }
                    report("\(themeName)text on the sky: \(weather), \(name == .aqua ? "day" : "night"), \(scenery): \(String(format: "%.1f", worst.ratio)) to 1, slashes \(String(format: "%.1f", line))", worst.ratio >= 4.5 && seen > 20 && inHeader == 3 && line >= 2.2 && line < 99, "\(worst.what), \(seen) texts, \(inHeader) in the header")
                }
            }
        }
        browser.window?.setFrame(frame, display: true)
        scene.show(Weather(browser.model.status))
    }

    private static func scrolls(in view: NSView) -> [QuietScrollView] {
        view.subviews.flatMap { scrolls(in: $0) + (($0 as? QuietScrollView).map { [$0] } ?? []) }
    }

    private static func labels(in view: NSView) -> [NSTextField] {
        view.subviews.flatMap { labels(in: $0) + (($0 as? NSTextField).map { [$0] } ?? []) }
    }

    private static func light(_ picture: NSBitmapImageRep, _ x: Int, _ y: Int) -> Double? {
        guard x >= 0, y >= 0, x < picture.pixelsWide, y < picture.pixelsHigh, let data = picture.bitmapData else { return nil }
        let start = data + y * picture.bytesPerRow + x * picture.samplesPerPixel
        return light((0..<3).map { Double(start[$0]) / 255 })
    }

    private static func light(_ parts: [Double]) -> Double {
        zip(parts.map { $0 <= 0.04045 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }, [0.2126, 0.7152, 0.0722]).map(*).reduce(0, +)
    }

    private static func light(_ colour: NSColor) -> Double {
        let made = colour.usingColorSpace(.sRGB)!
        return light([made.redComponent, made.greenComponent, made.blueComponent].map(Double.init))
    }

    private static func ratio(_ a: Double, _ b: Double) -> Double { (max(a, b) + 0.05) / (min(a, b) + 0.05) }

    /// WCAG asks for 4.5 to 1 for small text. Each colour on everything that it is used on.
    private static func colours() {
        let words = [("text", Theme.text), ("secondary", Theme.secondary)]
        let signs = [("orange", Theme.orange), ("green", Theme.green), ("teal", Theme.teal), ("blue", Theme.blue), ("red", Theme.red), ("purple", Theme.purple), ("pink", Theme.pink)]
        let pairs: [(String, NSColor, [(String, NSColor)])] = [
            ("the sheet", Theme.page, words + signs + [("tertiary", Theme.tertiary), ("accentLine", Theme.accentLine)]), ("a panel", Theme.panel, words + [("red", Theme.red), ("orange", Theme.orange), ("tertiary", Theme.tertiary)]),
            ("a row chosen without the keyboard", Theme.chosen, words + signs), ("a chosen row", Theme.accent, [("onAccent", Theme.onAccent), ("onAccentSecondary", Theme.onAccentSecondary)]),
            ("a button", Theme.wash, words), ("code", Theme.code, words + signs), ("added lines", Theme.added, words + signs), ("removed lines", Theme.removed, words + signs),
            ("a folded column", Theme.wash, words), ("the same under the pointer", Theme.chosen, words), ("the same with files over it", Theme.accent, [("onAccent", Theme.onAccent)]),
            ("the bar above a file that is cut", Theme.notice, words + [("orange", Theme.orange)]),
        ]
        var weak: [String] = []
        for name in [NSAppearance.Name.aqua, .darkAqua] {
            NSAppearance(named: name)!.performAsCurrentDrawingAppearance {
                // Badges and lit buttons let some of what is behind them through.
                func over(_ front: NSColor, _ share: Double, _ back: NSColor) -> NSColor { back.usingColorSpace(.sRGB)!.blended(withFraction: share, of: front.usingColorSpace(.sRGB)!)! }
                let badges = signs.map { sign in ("a badge", over(sign.1, Theme.badge, Theme.page), [sign, ("“+1”", Theme.secondary)]) }
                let through = [("a badge on a chosen row", over(.black, Theme.badgeOnAccent.alphaComponent, Theme.accent), [("onAccent", Theme.onAccent)]),
                               ("a button that is on", over(Theme.accentLine, 0.2, Theme.page), [words[0]])]
                for (place, back, inks) in pairs + badges + through {
                    for (what, ink) in inks where ratio(light(ink), light(back)) < 4.5 {
                        weak.append("\(what) on \(place), \(name == .aqua ? "light" : "dark"): \(String(format: "%.2f", ratio(light(ink), light(back))))")
                    }
                }
            }
        }
        report("\(themeName)every colour of text can be read where it is used", weak.isEmpty, weak.joined(separator: "; "))
        kindColours()
    }

    /// The colours of the storage view are no text, and each has its name beside it. The palest is meant to be: Everything else.
    private static func kindColours() {
        var weak: [String] = []
        for name in [NSAppearance.Name.aqua, .darkAqua] {
            NSAppearance(named: name)!.performAsCurrentDrawingAppearance {
                for kind in StorageKind.allCases {
                    let colour = light(Theme.colour(of: kind)), isQuiet = kind == .everythingElse || kind == .notLookedInto
                    let behind = kind == .notLookedInto ? [("between its stripes", Theme.betweenStripes)] : [("the sheet", Theme.page), ("what is free", Theme.wash), ("a chosen row", Theme.chosen), ("its outline", Theme.onAccent)]
                    for (what, back) in behind where ratio(colour, light(back)) < (isQuiet ? 1.6 : 1.9) {
                        weak.append("\(kind.title) on \(what), \(name == .aqua ? "light" : "dark"): \(String(format: "%.2f", ratio(colour, light(back))))")
                    }
                }
            }
        }
        report("\(themeName)the colours of the kinds are seen on the sheet, in a chosen row and beside what is free", weak.isEmpty, weak.joined(separator: "; "))
    }
}
#endif
