#if DEBUG || FXER_TOOLS
import AppKit
import FXCore

/// Another theme shows at once and everywhere. Judged by what is in the layers after the change: drawing the views again for a picture would hide what was forgotten.
extension SkyCheck {
    static func themes(_ browser: BrowserWindowController, in root: String) async {
        pictures()
        oneDoor()
        let appearance = NSApp.appearance, scenery = Settings.scenery
        // By day the sheets of all themes are nearly the same white.
        NSApp.appearance = NSAppearance(named: .darkAqua)
        (Settings.theme, Settings.scenery) = (.dusk, .full)
        browser.showAsList(nil)
        browser.model.open(root)
        await check("theme: the folder is there") { browser.model.phase == .ready && browser.list.table.numberOfRows > 40 }
        browser.list.table.selectRowIndexes([2], byExtendingSelection: false)
        AppDelegate.shared.openTab(at: root, beside: browser.window)
        let other = browser.window?.tabbedWindows?.first { $0 !== browser.window }
        browser.window?.makeKeyAndOrderFront(nil)
        SettingsWindow.show()
        _ = await ManualLibrary.loading.value
        ManualWindowController.show()
        ShortcutsWindow.toggle()
        browser.getInfo(nil)
        // Rows that are kept for later have been drawn in the first theme.
        for row in [browser.list.table.numberOfRows - 1, 0] {
            browser.list.table.scrollRowToVisible(row)
            try? await Task.sleep(for: .milliseconds(300))
        }
        try? await Task.sleep(for: .seconds(1))
        let places: [(String, () -> NSWindow?)] = [("the window", { browser.window }), ("Settings", { SettingsWindow.window }), ("the manual", { ManualWindowController.shared?.window }),
                                                    ("the shortcuts", { ShortcutsWindow.window }), ("Get Info", { InfoPanel.current })]
        for (what, window) in places { report("theme: \(what) has the colours of dusk to begin with", amount(of: .dusk, not: .door, in: window()) > 500) }

        for (old, new) in [(WindowTheme.dusk, WindowTheme.door), (.door, .dusk)] {
            Settings.theme = new
            for (what, window) in places { await isChanged(what, window(), old, new) }
            browser.list.table.scrollRowToVisible(browser.list.table.numberOfRows - 1)
            await isChanged("the window, further down", browser.window, old, new)
            browser.list.table.scrollRowToVisible(0)
            other?.makeKeyAndOrderFront(nil)
            await isChanged("a tab that was behind", other, old, new)
            browser.window?.makeKeyAndOrderFront(nil)
        }
        for (style, show) in [("icons", { browser.showAsIcons(nil) }), ("columns", { browser.showAsColumns(nil) })] as [(String, () -> Void)] {
            show()
            try? await Task.sleep(for: .milliseconds(500))
            Settings.theme = .door
            await isChanged("the window as \(style)", browser.window, .dusk, .door)
            Settings.theme = .dusk
        }
        browser.showAsList(nil)

        await header(browser, in: root)
        Settings.scenery = .off
        for theme in WindowTheme.allCases {
            Settings.theme = theme
            var wanted: [Int] = []
            browser.scene.sky.effectiveAppearance.performAsCurrentDrawingAppearance { wanted = parts(Theme.colour(Theme.plainSky, in: theme)) }
            let sky = browser.scene.sky.picture()?.colorAt(x: 8, y: 8).map(parts) ?? []
            report("theme: with the scenery off, the background has the colour of \(theme)", !sky.isEmpty && isNear(sky, wanted), "\(sky), not \(wanted)")
        }
        other?.close()
        SettingsWindow.window?.close()
        ManualWindowController.shared?.window?.close()
        ShortcutsWindow.window?.close()
        InfoPanel.current?.close()
        (NSApp.appearance, Settings.scenery) = (appearance, scenery)
    }

    /// All 48 files, each in the size it is placed with.
    private static func pictures() {
        var wrong: [String] = []
        for theme in WindowTheme.allCases where theme != .rain {
            for weather in Weather.allCases {
                for night in [false, true] {
                    for cloud in Artwork.clouds(in: weather, theme) {
                        let file = CloudPictures.sceneFile(theme, weather, night: night, cloud), picture = CloudPictures.scene(file)
                        if picture.map({ CGFloat($0.width) != cloud.bounds.width * 2 || CGFloat($0.height) != cloud.bounds.height * 2 }) ?? true { wrong.append(file) }
                    }
                }
            }
        }
        report("theme: every picture is there, in the size it is given", wrong.isEmpty, wrong.joined(separator: ", "))
    }

    /// Not a second one beside the welcome sheet, and not only its head in a small window.
    private static func oneDoor() {
        let before = (Settings.theme, Settings.scenery)
        (Settings.theme, Settings.scenery) = (.door, .full)
        func colours(_ sky: SkyView, _ size: NSSize, at places: [NSPoint]) -> [[Int]] {
            sky.frame = NSRect(origin: .zero, size: size)
            let picture = sky.picture()
            return places.map { picture?.colorAt(x: Int($0.x * 2), y: Int($0.y * 2)).map(parts) ?? [] }
        }
        // The middle of the door, and the same place where the meadow repeats.
        let welcome = colours(SkyView(weather: .rain, isWelcome: true), NSSize(width: 800, height: 700), at: [NSPoint(x: 77, y: 624), NSPoint(x: 717, y: 624)])
        report("theme: one door beside the welcome sheet", !welcome[0].isEmpty && !isNear(welcome[0], welcome[1]), "\(welcome)")
        let small = SkyView(weather: .clear)
        small.sidebarTextEnd = 280
        let edge = colours(small, NSSize(width: 580, height: 320), at: [NSPoint(x: 92, y: 316), NSPoint(x: 20, y: 316)])
        report("theme: a small window shows no head of a door", !edge[0].isEmpty && zip(edge[0], edge[1]).allSatisfy { abs($0 - $1) < 12 }, "\(edge)")
        (Settings.theme, Settings.scenery) = before
    }

    /// The name on the sky is outside of the window's content, so it is looked at by itself. And the bar below it may be away while the theme changes.
    private static func header(_ browser: BrowserWindowController, in root: String) async {
        guard let window = browser.window else { return }
        let header = browser.scene.name, bar = browser.list.projectBar, sky = browser.scene.sky
        browser.naming?.cancel()
        let deep = HeaderSteps("/a/harbor/src/components", title: "components", root: "/a/harbor")
        header.show(deep, path: "/a", facts: [])
        for (old, new) in [(WindowTheme.dusk, WindowTheme.door), (.door, .dusk), (.dusk, .rain), (.rain, .dusk)] {
            Settings.theme = new
            let inks = [Theme.onSky, Theme.onSkySecondary]
            await check("theme: the name in the header changes from \(old) to \(new)", { "\(amount(of: old, not: new, of: inks, in: header, scale: 3)), \(amount(of: new, not: old, of: inks, in: header, scale: 3))" }) {
                amount(of: new, not: old, of: inks, in: header, scale: 3) > 60 && amount(of: old, not: new, of: inks, in: header, scale: 3) < 5
            }
        }

        // Nothing of the picture is behind the words, however long they are and whatever is hidden: each line of it has one colour there.
        let frame = window.frame, long = String(repeating: "customer-portal-", count: 12)
        for theme in [WindowTheme.dusk, .door] {
            Settings.theme = theme
            for isHidden in [false, true] {
                if browser.scene.places.isSidebarHidden != isHidden { browser.toggleSidebar(nil) }
                try? await Task.sleep(for: .milliseconds(500))
                for name in ["src", long] {
                    header.show(HeaderSteps("/a/harbor/x/" + name, title: name, root: "/a/harbor"), path: "/a", facts: [])
                    var wrong: [String] = []
                    for size in [NSSize(width: 580, height: 320), NSSize(width: 980, height: 600), NSSize(width: 1800, height: 900)] {
                        window.setFrame(NSRect(origin: frame.origin, size: size), display: true)
                        try? await Task.sleep(for: .milliseconds(150))
                        window.contentView?.superview?.layoutSubtreeIfNeeded()
                        for weather in Weather.allCases {
                            browser.scene.show(weather)
                            let area = sky.convert(header.convert(header.bounds, to: nil), from: nil)
                            guard let picture = sky.picture(), area.width > 40 else { wrong.append("no picture"); continue }
                            for y in stride(from: area.minY + 4, to: area.maxY, by: 4) {
                                let row = stride(from: area.minX, to: area.maxX, by: 3).compactMap { picture.colorAt(x: Int($0 * 2), y: Int(y * 2)).map(parts) }
                                if !row.allSatisfy({ zip($0, row[0]).allSatisfy { abs($0 - $1) <= 3 } }) { wrong.append("\(weather) at \(Int(size.width)) × \(Int(size.height))"); break }
                            }
                        }
                    }
                    report("theme: in \(theme), the picture stays clear of a \(name == long ? "long" : "short") name, with the sidebar \(isHidden ? "hidden" : "shown")", wrong.isEmpty, wrong.joined(separator: ", "))
                }
            }
            if browser.scene.places.isSidebarHidden { browser.toggleSidebar(nil) }
        }
        window.setFrame(frame, display: true)

        // A change of theme while the bar has nothing to say.
        let repo = root + "/theme-bar"
        try? FileManager.default.createDirectory(atPath: repo, withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: repo + "/a.txt", contents: Data("a".utf8))
        await git(repo, "init", "-q")
        browser.model.open(repo)
        await check("theme: a project with a change") { bar.changes.title == "1 change" && !bar.isHidden }
        browser.model.open(root)
        await check("theme: a folder without a bar") { browser.model.path == root && browser.model.phase == .ready && bar.isHidden }
        Settings.theme = .door
        browser.model.open(repo)
        await check("theme: the bar comes back with the sign of the new theme") { !bar.isHidden && bar.changes.title == "1 change" && bar.changes.image?.tiffRepresentation == Pictures.beforeWords(Pictures.sign(.rain))?.tiffRepresentation }
        browser.model.open(root)
        await check("theme: back in the folder") { browser.model.path == root && browser.model.phase == .ready }
        browser.nameFolder()
        Settings.theme = .dusk
    }

    private static func git(_ folder: String, _ arguments: String...) async {
        let process = Process()
        process.executableURL = URL(filePath: Git.executable!)
        process.arguments = ["-C", folder, "-c", "maintenance.auto=false"] + arguments
        try? process.run()
        while process.isRunning { try? await Task.sleep(for: .milliseconds(20)) }
    }

    private static func isChanged(_ what: String, _ window: NSWindow?, _ old: WindowTheme, _ new: WindowTheme) async {
        // A few dots can be mixed from other colours.
        await check("theme: \(what) changes from \(old) to \(new), and nothing stays behind", { "\(amount(of: old, not: new, in: window)) dots of \(old), \(amount(of: new, not: old, in: window)) of \(new)" }) {
            amount(of: new, not: old, in: window) > 500 && amount(of: old, not: new, in: window) < 20
        }
    }

    private static func parts(_ colour: NSColor) -> [Int] {
        guard let made = colour.usingColorSpace(.sRGB) else { return [] }
        return [made.redComponent, made.greenComponent, made.blueComponent].map { Int(($0 * 255).rounded()) }
    }

    private static func isNear(_ a: [Int], _ b: [Int]) -> Bool { zip(a, b).allSatisfy { abs($0 - $1) <= 2 } }

    private static func themeButtons(in view: NSView) -> [ThemeButton] { view.subviews.flatMap { ($0 as? ThemeButton).map { [$0] } ?? themeButtons(in: $0) } }

    /// How many dots of a window have a colour that only one of the two themes has.
    private static func amount(of theme: WindowTheme, not other: WindowTheme, in window: NSWindow?) -> Int {
        guard let window, let view = window.contentView else { return 0 }
        window.displayIfNeeded()
        return amount(of: theme, not: other, of: [Theme.page, Theme.panel, Theme.wash, Theme.code, Theme.chosen, Theme.accent, Theme.line, Theme.folder.front, Theme.folder.back], in: view)
    }

    private static func amount(of theme: WindowTheme, not other: WindowTheme, of all: [NSColor], in view: NSView, scale: Int = 1) -> Int {
        guard view.bounds.width > 0 else { return 0 }
        view.displayIfNeeded()
        let width = Int(view.bounds.width) * scale, height = Int(view.bounds.height) * scale
        guard let layer = view.layer, let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue), let data = context.data?.assumingMemoryBound(to: UInt8.self) else { return 0 }
        var wanted: [[Int]] = [], others: [[Int]] = []
        view.effectiveAppearance.performAsCurrentDrawingAppearance {
            others = all.map { parts(Theme.colour($0, in: other)) }
            wanted = all.map { parts(Theme.colour($0, in: theme)) }.filter { colour in !others.contains { isNear($0, colour) } }
        }
        context.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
        layer.render(in: context)
        // The small pictures in Settings show every theme at once, on purpose.
        for button in themeButtons(in: view) {
            // A layer is rendered the way its own view counts, upside down or not.
            context.clear(button.convert(button.bounds, to: view))
        }
        // One look for each dot: a window has a million of them, and this is asked many times.
        let known = UnsafeMutablePointer<Bool>.allocate(capacity: 1 << 24)
        known.initialize(repeating: false, count: 1 << 24)
        defer { known.deallocate() }
        func near(_ part: Int) -> ClosedRange<Int> { max(0, part - 2)...min(255, part + 2) }
        for colour in wanted { for red in near(colour[0]) { for green in near(colour[1]) { for blue in near(colour[2]) { known[red << 16 | green << 8 | blue] = true } } } }
        var found = 0, dot = UnsafePointer(data)
        let end = dot + width * height * 4
        while dot < end {
            if dot[3] == 255, known[Int(dot[0]) << 16 | Int(dot[1]) << 8 | Int(dot[2])] { found += 1 }
            dot += 4
        }
        return found
    }
}
#endif
