#if DEBUG || FXER_TOOLS
import AppKit
import FXCore

/// Launch options for checking the app without a person. Not in normal release builds.
///
///     FXer --snapshot out.png --folder /some/folder [--dark] [--select name]
///     FXer --snapshot out.png --folder /some/folder --palette text
///     FXer --snapshot out.png --folder /some/folder --filter text [--subfolders]
///     FXer --snapshot out.png --folder /some/folder --shortcuts
///     FXer --snapshot out.png --folder /some/project [--columns] [--expand] [--changes [--recent]] [--side-preview | --panel] [--width 1200] [--height 700] [--from /some]
///     FXer --snapshot out.png --folder /some/folder --welcome | --settings
///     FXer --snapshot out.png --folder /some/folder --manual rename [--find text] [--width 620] [--height 660]     the beginning of a topic's or chapter's title
///     FXer --check-manual     compares the manual with the menus and tries its links and search; needs no keyboard
///     FXer --soak 600 --folder /some/folder     stays open and reports time, memory and open files each minute
///     FXer --measure-git --folder /some/project
///     FXer --measure-palette 100000 --folder /some/folder
///     FXer --snapshot out.png --folder /some/folder --progress
///     FXer --snapshot out.png --folder /some/folder --conflict /other/item
///     FXer --trash-check --folder /some/folder     one file through the real Trash and back
///     FXer --measure --folder /some/folder
///     FXer --self-test --folder /an/empty/temporary/folder
enum DevTools {
    static func runIfAsked() -> Bool {
        let arguments = CommandLine.arguments
        func value(_ flag: String) -> String? {
            guard let i = arguments.firstIndex(of: flag), i + 1 < arguments.count else { return nil }
            return arguments[i + 1]
        }
        if arguments.contains("--check-manual") {
            Settings.isEphemeral = true
            Task { exit(await ManualCheck.report() ? 0 : 1) }
            return true
        }
        let output = value("--snapshot")
        let isSelfTest = arguments.contains("--self-test")
        let isTrashCheck = arguments.contains("--trash-check")
        guard output != nil || isSelfTest || isTrashCheck || arguments.contains("--measure-palette") || arguments.contains("--measure-git") || arguments.contains("--soak") || arguments.contains("--measure") else {
            // A mistyped option must not start the real thing, with its real preferences.
            if let unknown = arguments.dropFirst().first(where: { $0.hasPrefix("--") }) { fail("unknown option \(unknown)") }
            return false
        }
        guard let folder = value("--folder") else { fail("--folder is missing") }

        Settings.isEphemeral = true
        Settings.showsHidden = arguments.contains("--hidden")
        Settings.order = ItemOrder()
        Settings.returnRenames = false
        Settings.habits = FolderHabits()
        Settings.quietFolders = !arguments.contains("--no-quiet")
        Settings.showsPreview = arguments.contains("--side-preview")
        Settings.showsColumns = arguments.contains("--columns")
        Settings.wrapsCode = !arguments.contains("--no-wrap")
        Settings.previewWidth = nil
        Settings.editor = nil
        Settings.terminal = nil
        // The same on every Mac.
        Launcher.shared.apps = ["dev.zed.Zed", "com.microsoft.VSCode", "com.mitchellh.ghostty", "com.apple.Terminal"].compactMap { id in
            KnownApp.all.first { $0.id == id }.map { Launcher.App(known: $0, path: "/Applications/\($0.name).app", executable: nil) }
        }
        // No personal places or disk names in pictures.
        Settings.favourites = Places.standard.map(\.path)
        SidebarViewController.fixedVolumes = [.header("Volumes"), .place(name: "Macintosh HD", symbol: "internaldrive", path: "/")]
        NSApp.appearance = NSAppearance(named: arguments.contains("--dark") ? .darkAqua : .aqua)

        Task {
            if isSelfTest { exit(await SelfTest.run(in: folder) ? 0 : 1) }
            if isTrashCheck { trashCheck(folder) }
            if let count = value("--measure-palette").flatMap({ Int($0) }) { await measurePalette(folder, count) }
            if let seconds = value("--soak").flatMap({ Int($0) }) { await soak(folder, seconds) }
            if arguments.contains("--measure-git") { await measureGit(folder) }
            if arguments.contains("--progress") { OperationCenter.shared.addSample() }
            if let output, let item = value("--conflict") { await snapshotConflict(folder, item, to: output) }
            if let output { await snapshot(folder, to: output, select: value("--select")) } else { await measure(folder) }
            exit(0)
        }
        return true
    }

    private static func snapshot(_ folder: String, to output: String, select: String?) async {
        let browser = AppDelegate.shared.openWindow(at: folder)
        try? await Task.sleep(for: .seconds(1))
        // Down from a folder above, as with the right arrow.
        if let top = CommandLine.arguments.firstIndex(of: "--from").map({ CommandLine.arguments[$0 + 1] }), let inside = PathFormats.relative(folder, to: top) {
            browser.model.open(top)
            try? await Task.sleep(for: .milliseconds(500))
            for name in inside.split(separator: "/") {
                browser.list.selectForTest(String(name))
                try? await Task.sleep(for: .milliseconds(350))
                browser.list.enterForTest()
                try? await Task.sleep(for: .milliseconds(350))
            }
            if let select { browser.list.selectForTest(select) }
        } else if let select { browser.model.open(folder, selecting: [select]) }
        // Long enough for icons, which arrive after the rows.
        try? await Task.sleep(for: .seconds(1))
        let arguments = CommandLine.arguments
        func value(_ flag: String) -> String? { arguments.firstIndex(of: flag).flatMap { $0 + 1 < arguments.count ? arguments[$0 + 1] : nil } }
        var frame = browser.window?.contentView?.superview
        if let width = value("--width").flatMap({ Double($0) }), let window = browser.window { window.setContentSize(NSSize(width: width, height: value("--height").flatMap { Double($0) } ?? 640)) }
        if arguments.contains("--side-preview") { browser.toggleSidePreview(nil); browser.toggleSidePreview(nil) }
        if arguments.contains("--expand") { browser.list.toggleQuiet() }
        if arguments.contains("--changes") {
            browser.model.showChanges(arguments.contains("--recent") ? .lastHour : .sinceCommit)
            try? await Task.sleep(for: .seconds(1))
            if let select, let row = browser.model.items.firstIndex(where: { $0.name == select }) { browser.list.selectForTest(browser.model.items[row].key) }
        }
        if arguments.contains("--panel") { browser.togglePreview(nil); frame = browser.previewPanel.preview }
        try? await Task.sleep(for: .seconds(1))
        if let text = value("--filter") {
            browser.showFilter(nil)
            browser.list.filterBar.field.stringValue = text
            if arguments.contains("--subfolders") { browser.list.filterBar.subfolders.state = .on }
            browser.list.filterBar.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification))
            try? await Task.sleep(for: .seconds(1.5))
        }
        if arguments.contains("--shortcuts") {
            ShortcutsWindow.toggle()
            try? await Task.sleep(for: .seconds(1))
            frame = ShortcutsWindow.window?.contentView
        }
        if arguments.contains("--welcome") || arguments.contains("--settings") {
            arguments.contains("--welcome") ? WelcomeWindow.show() : SettingsWindow.show()
            try? await Task.sleep(for: .seconds(1))
            frame = (WelcomeWindow.window ?? SettingsWindow.window)?.contentView
        }
        if let title = value("--manual") {
            let manual = await ManualLibrary.loading.value
            ManualWindowController.show(manual.topics.first { $0.title.lowercased().hasPrefix(title.lowercased()) })
            try? await Task.sleep(for: .seconds(1))
            let shown = ManualWindowController.shared
            if let width = value("--width").flatMap({ Double($0) }) { shown?.window?.setContentSize(NSSize(width: width, height: value("--height").flatMap { Double($0) } ?? 660)) }
            shown?.window?.layoutIfNeeded()
            if let chapter = manual.chapters.firstIndex(where: { $0.title.lowercased().hasPrefix(title.lowercased()) }) { shown?.open(chapter: chapter) } else { shown?.scroll() }
            if let text = value("--find") { shown?.find(text) }
            try? await Task.sleep(for: .seconds(1))
            frame = ManualWindowController.shared?.window?.contentView?.superview
        }
        if let text = value("--palette") {
            for path in ["website", "website/src", "website", "design notes"] { Settings.habits.visit((PathTools.parent(of: folder) ?? "") + "/" + path) }
            browser.showPalette(nil)
            browser.palette.field.stringValue = text
            browser.palette.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification))
            try? await Task.sleep(for: .seconds(1.5))
        }
        guard let frame else { fail("nothing to draw") }
        let bitmap = draw(frame)
        let context = NSGraphicsContext(bitmapImageRep: bitmap)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        frame.effectiveAppearance.performAsCurrentDrawingAppearance {
            if arguments.contains("--shortcuts") || arguments.contains("--panel") || arguments.contains("--welcome") || arguments.contains("--settings") {
                NSColor.windowBackgroundColor.setFill()
                frame.bounds.fill()
                draw(frame).draw(in: frame.bounds)
            } else {
                drawGlass(in: frame)
            }
            if browser.palette.isVisible, let panel = browser.palette.contentView.window, let window = browser.window {
                let view = browser.palette.contentView
                draw(view).draw(in: NSRect(x: panel.frame.minX - window.frame.minX, y: panel.frame.minY - window.frame.minY,
                                           width: view.bounds.width, height: view.bounds.height),
                                from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            }
        }
        NSGraphicsContext.restoreGraphicsState()
        guard let png = bitmap.representation(using: .png, properties: [:]) else { fail("no PNG") }
        do { try png.write(to: URL(filePath: output)) } catch { fail("\(error)") }
        print("wrote \(output), \(bitmap.pixelsWide)x\(bitmap.pixelsHigh)")
    }

    private static func snapshotConflict(_ folder: String, _ item: String, to output: String) async {
        let browser = AppDelegate.shared.openWindow(at: folder)
        OperationCenter.shared.run(.copy([item], to: folder), in: browser.window)
        try? await Task.sleep(for: .seconds(2))
        guard let sheet = browser.window?.attachedSheet, let view = sheet.contentView?.superview ?? sheet.contentView,
              let png = draw(view).representation(using: .png, properties: [:]) else { fail("no sheet") }
        do { try png.write(to: URL(filePath: output)) } catch { fail("\(error)") }
        print("wrote \(output)")
        exit(0)
    }

    /// Whether macOS lets the app itself take things back out of the Trash.
    private static func trashCheck(_ folder: String) -> Never {
        let path = folder + "/FXer trash test - safe to delete.txt"
        FileManager.default.createFile(atPath: path, contents: Data("hello".utf8))
        let operations = FileOperations()
        let outcome = operations.perform(.trash([path]))
        print("to the Trash: \(outcome.failures.isEmpty && !FileManager.default.fileExists(atPath: path) ? "ok" : "FAILED \(outcome.failures)")")
        let undone = operations.revert(outcome.record)
        print("and back: \(undone.failure == nil && FileManager.default.fileExists(atPath: path) ? "ok" : "FAILED \(undone.failure?.message ?? "")")")
        exit(0)
    }

    /// From asking for a folder to its rows laid out in the table, in the real window.
    private static func measure(_ folder: String) async {
        let parent = PathTools.parent(of: folder) ?? "/"
        let browser = AppDelegate.shared.openWindow(at: parent)
        try? await Task.sleep(for: .seconds(1))
        var times: [Double] = []
        for _ in 0..<11 {
            let begin = ContinuousClock.now
            await withCheckedContinuation { continuation in
                browser.list.onArrival = { continuation.resume() }
                browser.model.open(folder)
            }
            browser.window?.contentView?.layoutSubtreeIfNeeded()
            times.append((ContinuousClock.now - begin) / .milliseconds(1))
            await withCheckedContinuation { continuation in
                browser.list.onArrival = { continuation.resume() }
                browser.model.open(parent)
            }
            browser.list.onArrival = nil
            try? await Task.sleep(for: .milliseconds(150))
        }
        browser.model.open(folder)
        try? await Task.sleep(for: .seconds(1))
        let sorted = times.dropFirst().sorted()
        print(String(format: "rows: %d, first: %.1f ms, then median: %.1f ms, slowest: %.1f ms",
                     browser.model.items.count, times[0], sorted[sorted.count / 2], sorted.last!))
    }

    /// From opening a repository to its rows, and to git's answer showing in the header.
    private static func measureGit(_ folder: String) async -> Never {
        let parent = PathTools.parent(of: folder) ?? "/"
        let browser = AppDelegate.shared.openWindow(at: parent)
        try? await Task.sleep(for: .seconds(1))
        let begin = ContinuousClock.now
        await withCheckedContinuation { continuation in
            browser.list.onArrival = { browser.list.onArrival = nil; continuation.resume() }
            browser.model.open(folder)
        }
        browser.window?.contentView?.layoutSubtreeIfNeeded()
        let rows = (ContinuousClock.now - begin) / .milliseconds(1)
        while browser.model.status == nil { try? await Task.sleep(for: .milliseconds(1)) }
        browser.window?.contentView?.layoutSubtreeIfNeeded()
        print(String(format: "repository: rows after %.1f ms, git status on show after %.1f ms (%d changes, header %@)", rows, (ContinuousClock.now - begin) / .milliseconds(1),
                     browser.model.status!.changeCount, browser.list.projectBar.isHidden ? "missing" : "shown"))
        exit(0)
    }

    /// From each letter to its rows laid out in the real palette, over made-up names. Also the longest the letter itself held up typing.
    private static func measurePalette(_ folder: String, _ count: Int) async -> Never {
        let browser = AppDelegate.shared.openWindow(at: folder), palette = browser.palette
        try? await Task.sleep(for: .seconds(1))
        browser.showPalette(nil)
        try? await Task.sleep(for: .milliseconds(500))
        palette.stopIndexing()
        let words = ["user", "date", "network", "Invoice", "search", "layout", "parser", "Window", "cache", "theme", "billing", "session"]
        let kinds = ["Controller.swift", "View.tsx", "-helper.ts", "_test.go", ".module.css", "Service.kt", ".md", "Model.swift"]
        let begin = ContinuousClock.now
        let index = FileIndex(root: folder, found: (0..<count).map { i in
            TreeWalker.Found(path: "packages/\(words[i % 12])/src/\(words[i / 12 % 12])/\(words[i / 144 % 12])\(words[(i / 7) % 12])\(i)\(kinds[i % 8])", isFolder: false)
        })
        let building = (ContinuousClock.now - begin) / .milliseconds(1)
        palette.use(index)
        var times: [Double] = [], blocked: [Double] = []
        for query in ["userdatecontroller", "src/parser", "ntwrkview", "invoice 4242", "e", "zzzz", "window cache go", "new folder"] {
            for length in 1...query.count {
                let begin = ContinuousClock.now
                await withCheckedContinuation { continuation in
                    palette.onResults = { palette.onResults = nil; continuation.resume() }
                    palette.field.stringValue = String(query.prefix(length))
                    palette.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification))
                    blocked.append((ContinuousClock.now - begin) / .milliseconds(1))
                }
                times.append((ContinuousClock.now - begin) / .milliseconds(1))
            }
        }
        times.sort()
        print(String(format: "palette: %d names, %d topics, %d keystrokes, median: %.1f ms, 95%%: %.1f ms, slowest: %.1f ms; typing held up at most %.1f ms; index made in %.0f ms",
                     index.count, ManualLibrary.manual?.topics.count ?? 0, times.count, times[times.count / 2], times[times.count * 95 / 100], times.last!, blocked.max()!, building))
        exit(0)
    }

    /// Left alone, with a list in one tab and columns in another, while something else changes the files.
    private static func soak(_ folder: String, _ seconds: Int) async -> Never {
        let browser = AppDelegate.shared.openWindow(at: folder, columns: false)
        AppDelegate.shared.openTab(at: folder, beside: browser.window)
        browser.window?.tabbedWindows?.compactMap { $0.windowController as? BrowserWindowController }.last?.list.setColumns(true)
        func spent() -> Double {
            var usage = rusage()
            getrusage(RUSAGE_SELF, &usage)
            return Double(usage.ru_utime.tv_sec + usage.ru_stime.tv_sec) + Double(usage.ru_utime.tv_usec + usage.ru_stime.tv_usec) / 1e6
        }
        func memory() -> Double {
            var info = rusage_info_v4()
            _ = withUnsafeMutablePointer(to: &info) { $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0) } }
            return Double(info.ri_phys_footprint) / 1e6
        }
        func files() -> Int { (try? FileManager.default.contentsOfDirectory(atPath: "/dev/fd").count) ?? -1 }
        let step = 30
        var before = spent()
        for elapsed in stride(from: step, through: seconds, by: step) {
            try? await Task.sleep(for: .seconds(step))
            let now = spent()
            print(String(format: "%4d s  cpu %.2f%%  memory %.1f MB  open files %d  rows %d  git readings %d", elapsed, (now - before) / Double(step) * 100, memory(), files(), browser.list.table.numberOfRows, Repository.readings))
            fflush(stdout)
            before = now
        }
        exit(0)
    }

    /// A view's own drawing at twice the size, whatever display is attached.
    private static func draw(_ view: NSView) -> NSBitmapImageRep {
        let size = view.bounds.size
        guard let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2), pixelsHigh: Int(size.height * 2),
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ) else { fail("no bitmap") }
        bitmap.size = size
        view.cacheDisplay(in: view.bounds, to: bitmap)
        return bitmap
    }

    /// Glass is made by the window server and comes out blank here. So each glass
    /// surface gets a plain fill, and what lies on it is drawn again on top.
    private static func drawGlass(in frame: NSView) {
        func all(_ view: NSView, _ matches: (NSView) -> Bool) -> [NSView] {
            (matches(view) ? [view] : []) + view.subviews.flatMap { all($0, matches) }
        }
        func place(_ view: NSView) {
            draw(view).draw(in: view.convert(view.bounds, to: frame), from: .zero, operation: .sourceOver,
                            fraction: 1, respectFlipped: true, hints: nil)
        }
        // Text that scrolls below a title bar is missing altogether, and the bar with it.
        for page in all(frame, { $0 is ManualTextView }) {
            guard let scroll = page.enclosingScrollView else { continue }
            let whole = scroll.convert(scroll.bounds, to: frame)
            Theme.page.setFill()
            whole.fill()
            all(frame) { ($0 as? NSTextField)?.stringValue == frame.window?.title }.forEach(place)
            NSGraphicsContext.saveGraphicsState()
            var area = whole
            area.size.height -= scroll.contentInsets.top
            if frame.isFlipped { area.origin.y += scroll.contentInsets.top }
            area.clip()
            place(page)
            NSGraphicsContext.restoreGraphicsState()
        }
        for glass in all(frame, { String(describing: type(of: $0)).hasSuffix("GlassEffectView") && !$0.isHiddenOrHasHiddenAncestor }) {
            let area = glass.convert(glass.bounds, to: frame)
            let table = all(glass) { $0 is NSTableView }.first as? NSTableView
            // The sidebar's surface hides the smeared blur around it too.
            if table != nil {
                NSColor.windowBackgroundColor.setFill()
                NSRect(x: 0, y: 0, width: area.maxX, height: frame.bounds.height).fill()
            }
            let shape = NSBezierPath(roundedRect: area, xRadius: 18, yRadius: 18)
            NSColor.controlBackgroundColor.blended(withFraction: 0.05, of: .labelColor)?.setFill()
            shape.fill()
            NSColor.separatorColor.setStroke()
            shape.stroke()
            // A sidebar's selection comes out black, so it is painted too.
            if let table {
                let chosen = table.selectedRowIndexes.compactMap { table.rowView(atRow: $0, makeIfNecessary: false) }
                for row in chosen {
                    row.isSelected = false
                    NSColor.unemphasizedSelectedContentBackgroundColor.setFill()
                    NSBezierPath(roundedRect: row.convert(row.bounds, to: frame).insetBy(dx: 10, dy: 0), xRadius: 8, yRadius: 8).fill()
                }
                place(table)
                chosen.forEach { $0.isSelected = true }
            }
            for field in all(glass, { $0 is NSSearchField }) {
                field.superview?.subviews.filter { $0 is NSTextField && !$0.isHidden }.forEach(place)
            }
        }
        all(frame) { String(describing: type(of: $0)) == "NSToolbarItemViewer" }.forEach(place)
        for kind in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            if let button = frame.window?.standardWindowButton(kind) { place(button) }
        }
    }

    private static func fail(_ message: String) -> Never {
        FileHandle.standardError.write(Data("FXer: \(message)\n".utf8))
        exit(1)
    }
}
#endif
