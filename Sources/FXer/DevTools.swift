#if DEBUG || FXER_TOOLS
import AppKit
import FXCore

/// Launch options for checking the app without a person. Not in normal release builds.
///
///     FXer --snapshot out.png --folder /some/folder [--dark] [--select name]
///     FXer --snapshot out.png --folder /some/folder --palette text
///     FXer --snapshot out.png --folder /some/folder --filter text [--subfolders]
///     FXer --snapshot out.png --folder /some/folder --shortcuts
///     FXer --snapshot out.png --folder /some/project --project-menu | --worktrees     what the menu on the name says, or the list of all worktrees
///     FXer --snapshot out.png --folder /some/project --context-menu [--select name] | --menu Review     what a right-click on that file or on empty space offers, or a menu of the menu bar
///     FXer --snapshot out.png --folder /some/project [--columns | --icons [--icon-size 160]] [--expand] [--changes [--recent | --looked [--keep 5]] [--focus]] [--side-preview | --panel | --info [--sum]] [--width 1200] [--height 700] [--from /some]
///         --keep 5: keeps track of the folder, prints "keeping" and leaves 5 seconds to change something in it
///         --focus: the changes in the focused layout
///         --answers 5: also gives three comments on the --select file to a pretend agent, prints "copied", leaves 5 seconds to answer them, and shows Check the Answers, with --comment 2 the second one
///         --talk earlier | waiting | code | long [--unfold | --write "words"]: more was said about the second one. "earlier" prints "again" and waits once more
///     FXer --snapshot out.png --folder /some/folder --welcome | --settings
///     FXer --snapshot out.png --folder /some/folder --manual rename [--find text] [--focused] [--width 620] [--height 660]     the beginning of a topic's or chapter's title
///     FXer --check-manual docs/commands.txt [--accept]     compares the menus with that list and the manual, and tries its links and search; needs no keyboard
///     FXer --snapshot out.png --folder /some/folder [--theme dusk | door] [--scenery soft | off] [--no-sidebar] [--tabs] [--height 400]
///     FXer --snapshot out.png --folder /some/folder --real --active --full-screen [--tab-there [--stay]]     in real full screen, also with a tab opened there
///     FXer --snapshot out.png --folder /some/folder [--tab /other/folder] [--point-at-name]     beside another tab; with the pointer on the name in the header
///     FXer --snapshot out.png --folder /some/folder --in-use     with the colours of a window in use, unseen
///     FXer --snapshot out.png --folder /some/folder --real     as the window server shows it, glass included, without screen recording
///     FXer --snapshot out.png --folder /some/folder [--favourite /some/folder] [--say "a message in the footer"]
///     FXer --snapshot out.png --folder /some/project --changes --branch [--remark "a comment|another"]     what a branch changes, with comments on its new lines
///         --branches "words" [--return [--online]]: the list of branches with that typed. Return with a link fetches it, from the real server only with --online
///         --servers DIR [--fetch 128]: from a folder that stands for servers, as scripts/sample-branches.sh makes it; with --next-version its author then pushes another one, and it is fetched again
///     FXer --snapshot out.png --folder /some/folder --as-full-screen     the sky in its two pieces, one for the toolbar's window
///     FXer --soak 600 --folder /some/folder     stays open and reports time, memory and open files each minute
///     FXer --storage out.png --state disk | tools | … [--dark] [--width 380]     the storage view alone, with a made-up count: see StorageCheck.swift
///     FXer --snapshot out.png --folder /some/home --as-storage [apps | tools | …] [--choose dev/app/target]     the storage view in the window, in a made-up home that is counted; see SelfTestStorage.swift
///     FXer --storage-check     only its checks, which are also in `ui-test.sh --without-keyboard`
///     FXer --stage-review comments.json --folder /some/project --data /an/empty/folder     waits for a real agent to read made-up comments: see ReviewStage.swift
///     FXer --measure-git --folder /some/project
///     FXer --measure-palette 100000 --folder /some/folder
///     FXer --snapshot out.png --folder /some/folder --progress
///     FXer --snapshot out.png --folder /some/folder --conflict /other/item
///     FXer --trash-check --folder /some/folder     one file through the real Trash and back
///     FXer --measure --folder /some/folder
///     FXer --sky-check --folder /an/empty/temporary/folder      the weather and contrast part, without the keyboard
///     FXer --edges --folder /some/folder            no window is shown
///     FXer --edges-on-screen --folder /some/folder  moves the real pointer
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
            guard let list = value("--check-manual"), !list.hasPrefix("--") else { fail("--check-manual needs docs/commands.txt") }
            Task { exit(await ManualCheck.report(list: list, accepts: arguments.contains("--accept")) ? 0 : 1) }
            return true
        }
        if arguments.contains("--storage-check") {
            Settings.isEphemeral = true
            Motion.isStill = true
            setlinebuf(stdout)
            Task { exit(await SelfTest.storageAlone() ? 0 : 1) }
            return true
        }
        if let output = value("--storage") {
            guard let state = StorageCheck.State(rawValue: value("--state") ?? "disk") else { fail("--state is one of \(StorageCheck.State.allCases.map(\.rawValue))") }
            Settings.isEphemeral = true
            Motion.isStill = true
            Theme.use(WindowTheme(saved: value("--theme")))
            NSApp.appearance = NSAppearance(named: arguments.contains("--dark") ? .darkAqua : .aqua)
            Task {
                guard let view = await StorageCheck.picture(state, width: value("--width").flatMap { Double($0) } ?? 780, height: value("--height").flatMap { Double($0) } ?? 520, choosing: value("--row").flatMap { Int($0) }) else { fail("nothing to draw") }
                do { try onPage(view).representation(using: .png, properties: [:])?.write(to: URL(filePath: output)) } catch { fail("\(error)") }
                exit(0)
            }
            return true
        }
        if let comments = value("--stage-review") {
            guard let folder = value("--folder"), let data = value("--data") else { fail("--stage-review needs --folder and --data") }
            Settings.isEphemeral = true
            setlinebuf(stdout)
            Task { await ReviewStage.run(comments, in: folder, data: data) }
            return true
        }
        let output = value("--snapshot")
        let isSelfTest = arguments.contains("--self-test")
        let isTrashCheck = arguments.contains("--trash-check")
        guard output != nil || isSelfTest || isTrashCheck || arguments.contains("--measure-palette") || arguments.contains("--measure-git") || arguments.contains("--soak") || arguments.contains("--sky-check") || arguments.contains("--edges") || arguments.contains("--edges-on-screen") || arguments.contains("--measure") else {
            // A mistyped option must not start the real thing, with its real preferences.
            if let unknown = arguments.dropFirst().first(where: { $0.hasPrefix("--") }) { fail("unknown option \(unknown)") }
            return false
        }
        guard let folder = value("--folder") else { fail("--folder is missing") }
        if ProcessInfo.processInfo.environment["FXER_UNSEEN"] != nil { hideWindows() }

        Settings.isEphemeral = true
        Motion.isStill = output != nil
        // macOS hands out its own drawing of an icon, and another one while it doesn't know this copy of the app yet.
        if output != nil, let icon = Bundle.main.url(forResource: "AppIcon", withExtension: "icns").flatMap(NSImage.init(contentsOf:)) { NSApp.applicationIconImage = icon }
        // Whole lines, or what macOS says in between cuts an "ok" in two, and it isn't counted.
        setlinebuf(stdout)
        Settings.showsHidden = arguments.contains("--hidden")
        Settings.order = ItemOrder()
        Settings.returnRenames = false
        Settings.habits = FolderHabits()
        Settings.quietFolders = !arguments.contains("--no-quiet")
        Settings.showsPreview = arguments.contains("--side-preview")
        Settings.style = arguments.contains("--columns") ? .columns : arguments.contains("--icons") ? .icons : .list
        Settings.iconSize = value("--icon-size").flatMap { Double($0) } ?? IconLayout.usual
        Settings.scenery = value("--scenery").flatMap(Scenery.init) ?? .full
        Settings.theme = WindowTheme(saved: value("--theme"))
        CloudPictures.atLaunch()
        Settings.wrapsCode = !arguments.contains("--no-wrap")
        Settings.previewShare = nil
        Settings.agent = nil
        Settings.ownAgents = []
        Settings.knownAgentNotes = []
        Agents.shared.found = Agent.known.prefix(3).map { Agent.Installed(agent: $0, path: "/usr/local/bin/" + $0.command) }
        Settings.editor = nil
        Settings.terminal = nil
        // The same on every Mac.
        Launcher.shared.apps = ["dev.zed.Zed", "com.microsoft.VSCode", "com.mitchellh.ghostty", "com.apple.Terminal"].compactMap { id in
            KnownApp.all.first { $0.id == id }.map { Launcher.App(known: $0, path: id == "com.apple.Terminal" ? "/System/Applications/Utilities/Terminal.app" : "/Applications/\($0.name).app", executable: nil) }
        }
        // No personal places or disk names in pictures.
        Settings.favourites = Places.standard.map(\.path) + [value("--favourite")].compactMap(\.self)
        SidebarViewController.fixedVolumes = [.header("Volumes"), .place(name: "Macintosh HD", symbol: "internaldrive", path: "/")]
        NSApp.appearance = NSAppearance(named: arguments.contains("--dark") ? .darkAqua : .aqua)

        Task {
            if isSelfTest { exit(await SelfTest.run(in: folder) ? 0 : 1) }
            if isTrashCheck { trashCheck(folder) }
            if arguments.contains("--sky-check") {
                await SkyCheck.run(AppDelegate.shared.openWindow(at: folder), in: PathTools.realPath(folder) ?? folder)
                print("\(SkyCheck.checks - SkyCheck.failures) of \(SkyCheck.checks) checks passed")
                exit(SkyCheck.failures == 0 ? 0 : 1)
            }
            if arguments.contains("--edges") { await EdgeCheck.hidden(folder) }
            if arguments.contains("--edges-on-screen") { await EdgeCheck.onScreen(folder) }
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

    /// Nobody sees them, and clicks go through. Set again each time before anything is drawn, so that it holds for every window, whoever makes it.
    private static func hideWindows() {
        NSApp.setActivationPolicy(.accessory)
        let observer = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.beforeWaiting.rawValue, true, -1000) { _, _ in
            MainActor.assumeIsolated { for window in NSApp.windows where window.alphaValue != 0 { (window.alphaValue, window.ignoresMouseEvents) = (0, true) } }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
    }

    private static func snapshot(_ folder: String, to output: String, select: String?) async {
        // For Review Changes: keeps track of the folder from now on, and leaves that many seconds to change something in it.
        if let seconds = CommandLine.arguments.firstIndex(of: "--keep").flatMap({ $0 + 1 < CommandLine.arguments.count ? Double(CommandLine.arguments[$0 + 1]) : nil }) {
            await Looking.shared.open(KeptFolders(in: NSTemporaryDirectory() + "fxer-look-" + UUID().uuidString))
            print(await Looking.shared.keep(folder) ?? "keeping")
            fflush(stdout)
            try? await Task.sleep(for: .seconds(seconds))
        }
        if let seconds = CommandLine.arguments.firstIndex(of: "--answers").flatMap({ $0 + 1 < CommandLine.arguments.count ? Double(CommandLine.arguments[$0 + 1]) : nil }), let select {
            let lines = ReviewComment.Line.all(in: (try? String(contentsOfFile: folder + "/" + select, encoding: .utf8)) ?? "")
            guard lines.count >= 10 else { fail("--answers needs a --select file with ten lines or more") }
            Comments.shared.change(folder) { comments in
                for new in [ReviewComment(path: select, lines: Array(lines[2...3]), text: "Use the harbour’s own range here, as before. This number is only right for one of them."),
                            ReviewComment(path: select, lines: [lines[9]], text: "Why is this here?", isQuestion: true), ReviewComment(path: select, text: "Shorter, please.")] { if let new { comments.add(new) } }
            }
            guard let given = Comments.shared.handOver(folder), let kept = Looking.shared.folder(around: folder), await kept.beginRound(given.comments) else { fail("--answers goes with --keep") }
            print("copied")
            fflush(stdout)
            try? await Task.sleep(for: .seconds(seconds))
            // By their numbers: the whole file, the two lines, and the question, about which it says nothing.
            Comments.shared.change(folder) { comments in
                comments.say("Shorter now: I took out what nobody called.", about: 1)
                comments.say("Uses the harbour’s own range again, from its settings. Without one there, it stays at the usual value.", about: 2)
            }
            if let kind = CommandLine.arguments.firstIndex(of: "--talk").map({ CommandLine.arguments[$0 + 1] }) { await SelfTest.talk(kind, in: folder, waiting: seconds) }
        }
        // What `IconProvider` gets before macOS has the icons, it keeps.
        let late = await PictureCheck.waitForIcons(of: (FileManager.default.enumerator(atPath: folder)?.lazy.compactMap { $0 as? String }.filter { !$0.contains(".git/") }.prefix(2000)).map(Array.init) ?? [])
        if !late.isEmpty { print("no icon of their own: \(late.joined(separator: ", "))") }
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
        var frame = browser.window?.contentView?.superview, pretendToolbar: NSWindow?
        let width = value("--width").flatMap { Double($0) }, height = value("--height").flatMap { Double($0) }
        if width != nil || height != nil, let window = browser.window { window.setContentSize(NSSize(width: width ?? 980, height: height ?? 640)) }
        if arguments.contains("--no-sidebar") { NSApp.sendAction(#selector(NSSplitViewController.toggleSidebar(_:)), to: browser.scene.children[0], from: nil) }
        if arguments.contains("--tabs") {
            AppDelegate.shared.openTab(at: PathTools.parent(of: folder) ?? "/", beside: browser.window)
            browser.window?.makeKeyAndOrderFront(nil)
        }
        if let other = arguments.firstIndex(of: "--tab").map({ arguments[$0 + 1] }) {
            AppDelegate.shared.openTab(at: other, beside: browser.window)
            browser.window?.makeKeyAndOrderFront(nil)
            try? await Task.sleep(for: .seconds(1))
        }
        if arguments.contains("--point-at-name") { browser.scene.name.button.mouseEntered(with: NSEvent()) }
        if arguments.contains("--side-preview") { browser.toggleSidePreview(nil); browser.toggleSidePreview(nil) }
        if arguments.contains("--as-storage") { await SelfTest.showStorage(browser, home: folder, kind: value("--as-storage"), choosing: value("--choose")) }
        if arguments.contains("--expand") { browser.list.toggleQuiet() }
        if arguments.contains("--changes") {
            browser.model.showChanges(arguments.contains("--branch") ? .branch : arguments.contains("--answers") ? .answers : arguments.contains("--looked") ? .sinceLooked : arguments.contains("--recent") ? .lastHour : .sinceCommit)
            try? await Task.sleep(for: .seconds(1))
            if let select, let row = browser.model.items.firstIndex(where: { $0.name == select }) { browser.list.selectForTest(browser.model.items[row].key) }
            if let number = value("--comment").flatMap({ Int($0) }), let item = browser.model.items.first(where: { $0.change?.answer?.comment.number == number }) { browser.list.selectForTest(item.key) }
            // The conversation unfolded, or a reply being written.
            if arguments.contains("--unfold") || arguments.contains("--write") {
                try? await Task.sleep(for: .milliseconds(700))
                let card = browser.sidePreview.answerCard
                if arguments.contains("--unfold") { card.earlier.performClick(nil) }
                if let words = value("--write") { card.write(); card.field.words = words; card.field.currentEditor()?.string = words }
            }
        }
        if arguments.contains("--focus") {
            browser.toggleFocus(nil)
            try? await Task.sleep(for: .seconds(1))
        }
        // With the pointer on the arrow of that change, or a click on it.
        if let number = (value("--point-at-arrow") ?? value("--discard")).flatMap({ Int($0) }) {
            try? await Task.sleep(for: .milliseconds(500))
            let arrows = browser.sidePreview.code.arrows.arrows
            guard arrows.indices.contains(number) else { fail("there are \(arrows.count) arrows") }
            if arguments.contains("--discard") { SelfTest.click(arrows[number]); try? await Task.sleep(for: .seconds(1.5)) } else { arrows[number].point(true) }
        }
        let bubble = arguments.contains("--bubble") ? CommentEditor.windowForPicture(about: "Lines 18–19", discard: "Discard Lines") : nil
        if let bubble { frame = bubble.contentView }
        if arguments.contains("--info") {
            browser.getInfo(nil)
            try? await Task.sleep(for: .seconds(1))
            if arguments.contains("--sum") { InfoPanel.shared.model.computeSum() }
            frame = InfoPanel.shared.contentView
        }
        if arguments.contains("--panel") { browser.togglePreview(nil); frame = browser.previewPanel.preview }
        try? await Task.sleep(for: .seconds(1))
        if let text = value("--filter") {
            browser.showFilter(nil)
            browser.list.filterBar.field.stringValue = text
            if arguments.contains("--subfolders") { browser.list.filterBar.subfolders.state = .on }
            browser.list.filterBar.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification))
            browser.list.filterBar.field.currentEditor()?.moveToEndOfDocument(nil)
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
            if arguments.contains("--focused") { shown?.showAsFocused() }
            try? await Task.sleep(for: .seconds(1))
            frame = ManualWindowController.shared?.window?.contentView?.superview
        }
        if let text = value("--palette") {
            for path in ["website", "website/src", "website", "design notes"] { Settings.habits.visit((PathTools.parent(of: folder) ?? "") + "/" + path) }
            browser.showPalette(nil)
            browser.palette.field.stringValue = text
            browser.palette.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification))
            // As after typing, and not all of it marked.
            browser.palette.field.currentEditor()?.moveToEndOfDocument(nil)
            try? await Task.sleep(for: .seconds(1.5))
        }
        if let text = value("--say") { browser.list.pathBar.flash(text, isGood: true); try? await Task.sleep(for: .milliseconds(300)) }
        if arguments.contains("--as-full-screen"), let window = browser.window {
            // The window's own buttons are left out: only the sky in its two pieces, and the sheet.
            let host = SkyCheck.pretendToolbar(over: window, height: 88, isAbove: true)
            browser.scene.fullScreen.follow(host)
            try? await Task.sleep(for: .milliseconds(500))
            pretendToolbar = host
        }
        if arguments.contains("--worktrees") {
            browser.showWorktrees(nil)
            try? await Task.sleep(for: .seconds(2))
        }
        // A merge request from a folder that stands for a server.
        if let servers = value("--servers") {
            PretendServers.use(servers)
            BranchLook.store = ReviewStore(in: NSTemporaryDirectory() + "fxer-fetched-" + UUID().uuidString)
        }
        if let number = value("--fetch").flatMap({ Int($0) }) {
            browser.model.fetch(ForgeWish(number: number, kind: .merge, remote: value("--from-remote") ?? "origin"))
            try? await Task.sleep(for: .seconds(arguments.contains("--while-fetching") ? 0.05 : 3))
            if let select, let item = browser.model.items.first(where: { $0.name == select }) { browser.list.selectForTest(item.key) }
            if arguments.contains("--focus") { browser.toggleFocus(nil) }
            try? await Task.sleep(for: .seconds(arguments.contains("--while-fetching") ? 0 : 1))
        }
        // Comments on lines that a branch adds there, with a bar between them.
        if let words = value("--remark") { browser.sidePreview.commentForTest(onNew: words.split(separator: "|").map(String.init)); try? await Task.sleep(for: .seconds(0.5)) }
        // Then its author pushes what sample-branches.sh has as the next version, and somebody fetches again.
        if arguments.contains("--next-version"), let servers = value("--servers"), let number = value("--fetch") {
            let request = URL(filePath: "\(servers)/git.example.com/sea/lighthouse.git/refs/merge-requests/\(number)")
            guard let next = try? Data(contentsOf: request.appending(path: "next")), (try? next.write(to: request.appending(path: "head"))) != nil else { fail("there is no next version") }
            browser.fetchReviewAgain(nil)
            try? await Task.sleep(for: .seconds(4))
        }
        // The list of branches, with words typed into it.
        if let text = value("--branches") {
            browser.chooseBranch(nil)
            try? await Task.sleep(for: .seconds(1))
            browser.branchList.field.stringValue = text
            browser.branchList.search()
            browser.branchList.field.currentEditor()?.moveToEndOfDocument(nil)
            try? await Task.sleep(for: .milliseconds(500))
            // Return, as a person presses it. With `--online` the real server is asked, so only somebody who wants that says it.
            if arguments.contains("--return") {
                if arguments.contains("--online") { BranchLook.store = ReviewStore(in: NSTemporaryDirectory() + "fxer-fetched-" + UUID().uuidString) }
                _ = browser.branchList.control(browser.branchList.field, textView: NSTextView(), doCommandBy: #selector(NSResponder.insertNewline(_:)))
                for _ in 0..<600 where browser.model.branchLook.fetching?.isRunning == true { try? await Task.sleep(for: .milliseconds(100)) }
                try? await Task.sleep(for: .seconds(1))
                if let select, let item = browser.model.items.first(where: { $0.name == select }) { browser.list.selectForTest(item.key) }
                try? await Task.sleep(for: .seconds(1))
            }
        }
        if arguments.contains("--project-menu") {
            // Only the window server draws menus, so this is the same words in the same order, not the same look.
            let menu = browser.projectMenu()
            try? await Task.sleep(for: .seconds(3))
            frame = MenuSketch(menu)
        }
        if arguments.contains("--context-menu") || arguments.contains("--menu") {
            // Git, and what was found in the project, decide what is in there.
            try? await Task.sleep(for: .seconds(3))
            let name = value("--menu")
            guard let menu = name == nil ? browser.list.table.menu : NSApp.mainMenu?.items.compactMap(\.submenu).first(where: { $0.title == name }) else { fail("no such menu") }
            if menu === browser.list.table.menu { browser.window?.makeFirstResponder(browser.list.table) }
            menu.delegate?.menuNeedsUpdate?(menu)
            for item in menu.items where item.action.map(browser.responds) == true { item.isEnabled = browser.validateMenuItem(item) }
            frame = MenuSketch(menu)
        }
        if arguments.contains("--real") {
            guard let window = arguments.contains("--panel") ? browser.previewPanel : arguments.contains("--info") ? InfoPanel.shared : browser.palette.isVisible ? browser.palette.contentView.window : frame?.window else { fail("no window") }
            // Takes the keyboard for a moment, so only when nobody is using the Mac.
            if arguments.contains("--active") { NSApp.activate(); window.makeKeyAndOrderFront(nil) }
            if arguments.contains("--full-screen") { window.toggleFullScreen(nil); try? await Task.sleep(for: .seconds(3)) }
            // A tab opened there, and back to the first one. `--stay` shows the new one.
            if arguments.contains("--tab-there") {
                AppDelegate.shared.openTab(at: folder, beside: browser.window)
                if !arguments.contains("--stay") { browser.window?.makeKeyAndOrderFront(nil) }
                try? await Task.sleep(for: .seconds(2))
            }
            // Movements have to be over.
            try? await Task.sleep(for: .seconds(1.2))
            // With what floats above it: the palette, or the toolbar in full screen, which is a window of its own there.
            let isWhole = arguments.contains("--full-screen") || arguments.contains("--whole")
            guard let bitmap = isWhole ? wholePicture(of: browser.window!) : realPicture(of: window).map({ NSBitmapImageRep(cgImage: $0) }) else { fail("the window server gave no picture") }
            do { try bitmap.representation(using: .png, properties: [:])?.write(to: URL(filePath: output)) } catch { fail("\(error)") }
            print("wrote \(output), \(bitmap.pixelsWide)x\(bitmap.pixelsHigh)")
            return
        }
        if let top = pretendToolbar?.contentView, let below = browser.window?.contentView {
            // One above the other, as they would be on the screen.
            let both = NSImage(size: NSSize(width: below.bounds.width, height: top.bounds.height + below.bounds.height), flipped: false) { _ in
                draw(below).draw(in: NSRect(origin: .zero, size: below.bounds.size))
                draw(top).draw(in: NSRect(x: 0, y: below.bounds.height, width: top.bounds.width, height: top.bounds.height))
                return true
            }
            let view = NSImageView(image: both)
            view.frame = NSRect(origin: .zero, size: both.size)
            frame = view
        }
        guard let frame else { fail("nothing to draw") }
        if arguments.contains("--in-use"), let window = frame.window { SelfTest.drawnInUse(window, true) }
        let bitmap = draw(frame)
        let context = NSGraphicsContext(bitmapImageRep: bitmap)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        frame.effectiveAppearance.performAsCurrentDrawingAppearance {
            if bubble != nil || arguments.contains("--as-full-screen") || arguments.contains("--project-menu") || arguments.contains("--context-menu") || arguments.contains("--menu") || arguments.contains("--shortcuts") || arguments.contains("--panel") || arguments.contains("--welcome") || arguments.contains("--settings") {
                NSColor.windowBackgroundColor.setFill()
                frame.bounds.fill()
                // Over the fill, and not instead of it: the bubble has no ground of its own.
                draw(frame).draw(in: frame.bounds, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            } else {
                drawGlass(in: frame)
            }
            for view in [browser.palette.isVisible ? browser.palette.contentView : nil, browser.worktreeList.isVisible ? browser.worktreeList.contentView : nil, browser.branchList.isVisible ? browser.branchList.contentView : nil] {
                guard let view, let panel = view.window, let window = browser.window else { continue }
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

    /// One of our own windows, which macOS allows without asking. The function is no longer in the SDK, so it is looked up by name.
    private static func realPicture(of window: NSWindow) -> CGImage? {
        typealias Function = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage") else { return nil }
        // Only this window, without its shadow, at full resolution.
        return unsafeBitCast(symbol, to: Function.self)(.null, 1 << 3, UInt32(window.windowNumber), 1 << 0 | 1 << 3)?.takeRetainedValue()
    }

    /// Put together by the window server, so that glass shows what is behind it. Only FXer's own windows.
    static func wholePicture(of main: NSWindow) -> NSBitmapImageRep? {
        typealias Function = @convention(c) (CGRect, CFArray, UInt32) -> Unmanaged<CGImage>?
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImageFromArray"), let top = NSScreen.screens.first?.frame.maxY else { return nil }
        // From front to back, which is also the order in which these float.
        // Those that macOS really has on the screen: the window behind a tab that isn't chosen calls itself visible, too.
        let onScreen = Set((CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]] ?? []).compactMap { $0[kCGWindowNumber as String] as? Int })
        let others = NSApp.windows.filter { $0 !== main && onScreen.contains($0.windowNumber) && $0.frame.intersects(main.frame) }
        var numbers = (others + [main]).map { UnsafeRawPointer(bitPattern: UInt($0.windowNumber)) }
        let list = CFArrayCreate(nil, &numbers, numbers.count, nil)!
        let area = CGRect(x: main.frame.minX, y: top - main.frame.maxY, width: main.frame.width, height: main.frame.height)
        return unsafeBitCast(symbol, to: Function.self)(area, list, 1 << 3).map { NSBitmapImageRep(cgImage: $0.takeRetainedValue()) }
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

        // One frame each: what dragging the window's corner and scrolling ask for.
        func frames(_ what: String, _ step: (Int) -> Void) async {
            var times: [Double] = []
            for index in 0..<120 {
                let begin = ContinuousClock.now
                step(index)
                browser.window?.displayIfNeeded()
                CATransaction.flush()
                times.append((ContinuousClock.now - begin) / .milliseconds(1))
                try? await Task.sleep(for: .milliseconds(8))
            }
            times.sort()
            print(String(format: "%@: median %.1f ms a frame, 95%%: %.1f ms, slowest: %.1f ms", what, times[60], times[114], times[119]))
        }
        guard let window = browser.window else { return }
        let frame = window.frame
        await frames("resizing") { index in
            let more = CGFloat(index < 60 ? index : 120 - index) * 6
            window.setFrame(NSRect(x: frame.minX, y: frame.minY, width: frame.width + more, height: frame.height + more / 2), display: true)
        }
        let list: NSView = browser.list.isGridShown ? browser.list.grid : browser.list.table
        await frames("scrolling") { index in list.scroll(NSPoint(x: 0, y: CGFloat(index) * 400)) }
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
    /// The pictures that a window's layers hold, the largest first: what an idle window costs.
    private static func pictures(in window: NSWindow) -> [(what: String, bytes: Int)] {
        var found: [(String, Int)] = [], seen: Set<ObjectIdentifier> = []
        func walk(_ layer: CALayer, _ owner: String) {
            let owner = (layer.delegate as? NSView).map { String(describing: type(of: $0)) } ?? owner
            if let contents = layer.contents as AnyObject?, seen.insert(ObjectIdentifier(contents)).inserted {
                let scale = layer.contentsScale
                found.append(("\(owner) \(Int(layer.bounds.width)) × \(Int(layer.bounds.height))\(layer.isHidden ? " hidden" : "")", Int(layer.bounds.width * scale * layer.bounds.height * scale) * 4))
            }
            layer.sublayers?.forEach { walk($0, owner) }
        }
        window.contentView?.superview?.displayIfNeeded()
        if let layer = window.contentView?.superview?.layer { walk(layer, "window") }
        return found.sorted { $0.1 > $1.1 }
    }

    private static func soak(_ folder: String, _ seconds: Int) async -> Never {
        let browser = AppDelegate.shared.openWindow(at: folder, style: .list)
        AppDelegate.shared.openTab(at: folder, beside: browser.window)
        try? await Task.sleep(for: .seconds(3))
        let held = pictures(in: browser.window!)
        print("pictures in the window: \(held.reduce(0) { $0 + $1.bytes } / 1_000_000) MB, the largest:", held.prefix(8).map { "\($0.what) \($0.bytes / 100_000 * 100) KB" }.joined(separator: ", "))
        browser.window?.tabbedWindows?.compactMap { $0.windowController as? BrowserWindowController }.last?.list.setStyle(.columns)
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

    /// The window's own colour is not in the picture of a view.
    private static func onPage(_ view: NSView) -> NSBitmapImageRep {
        let bitmap = draw(view), below = draw(view)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: below)
        view.effectiveAppearance.performAsCurrentDrawingAppearance { Theme.page.setFill(); view.bounds.fill() }
        bitmap.draw(in: view.bounds, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        NSGraphicsContext.restoreGraphicsState()
        return below
    }

    /// The window as in a picture, without what floats above it.
    static func flat(_ frame: NSView) -> NSBitmapImageRep {
        let bitmap = draw(frame)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        frame.effectiveAppearance.performAsCurrentDrawingAppearance { drawGlass(in: frame) }
        NSGraphicsContext.restoreGraphicsState()
        return bitmap
    }

    /// Glass is made by the window server and comes out blank here. So each glass
    /// surface gets a plain fill, and what lies on it is drawn again on top.
    private static func drawGlass(in frame: NSView) {
        PictureCheck.settleGlass(in: frame)
        func all(_ view: NSView, _ matches: (NSView) -> Bool) -> [NSView] {
            (matches(view) ? [view] : []) + view.subviews.flatMap { all($0, matches) }
        }
        func place(_ view: NSView) {
            var area = view.convert(view.bounds, to: frame)
            // The picture counts from below, also where the view counts from above, as Get Info does.
            if frame.isFlipped { area.origin.y = frame.bounds.height - area.maxY }
            draw(view).draw(in: area, from: .zero, operation: .sourceOver,
                            fraction: 1, respectFlipped: true, hints: nil)
        }
        // A clear title bar has the window's colour, which is missing here.
        if let window = frame.window, window.titlebarAppearsTransparent, let scroll = all(frame, { $0 is ManualTextView }).first?.enclosingScrollView {
            window.backgroundColor.setFill()
            frame.bounds.fill()
            all(frame) { ($0 as? NSTextField)?.stringValue == window.title }.forEach(place)
            place(scroll)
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
            if let table { place((table.enclosingScrollView as? QuietScrollView) ?? table) }
            for field in all(glass, { $0 is NSSearchField }) {
                field.superview?.subviews.filter { $0 is NSTextField && !$0.isHidden }.forEach(place)
            }
        }
        all(frame) { ["NSToolbarItemViewer", "NSTabButton"].contains(String(describing: type(of: $0))) }.forEach(place)
        // The tab in front has its words in the glass.
        for tab in all(frame, { String(describing: type(of: $0)) == "NSTabButton" }) { all(tab) { $0 is NSTextField }.forEach(place) }
        for kind in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            if let button = frame.window?.standardWindowButton(kind) { place(button) }
        }
    }

    private static func fail(_ message: String) -> Never {
        FileHandle.standardError.write(Data("FXer: \(message)\n".utf8))
        exit(1)
    }
}

/// The words of a menu, for pictures.
private final class MenuSketch: NSView {
    private let shown: NSMenu

    init(_ menu: NSMenu) {
        shown = menu
        super.init(frame: NSRect(x: 0, y: 0, width: max(320, menu.size.width), height: menu.items.filter { !$0.isHidden }.map(Self.height).reduce(12, +)))
        appearance = NSApp.appearance
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    private static func height(_ item: NSMenuItem) -> CGFloat { item.isSeparatorItem ? 11 : 24 }

    override func draw(_ dirtyRect: NSRect) {
        Theme.palette.setFill()
        bounds.fill()
        var y: CGFloat = 6
        for item in shown.items where !item.isHidden {
            let height = Self.height(item)
            defer { y += height }
            if item.isSeparatorItem {
                Theme.line.setFill()
                NSRect(x: 14, y: y + 5, width: bounds.width - 28, height: 1).fill()
                continue
            }
            let words: [NSAttributedString.Key: Any] = [.font: item.isSectionHeader ? Theme.font(11, .semibold) : Theme.font(13), .foregroundColor: item.isEnabled && !item.isSectionHeader ? Theme.text : Theme.secondary]
            if item.state == .on { ("✓" as NSString).draw(at: NSPoint(x: 10, y: y + 4), withAttributes: words) }
            (item.name as NSString).draw(at: NSPoint(x: item.isSectionHeader ? 14 : 26, y: y + 4), withAttributes: words)
            let right = (item.count ?? (item.submenu != nil ? "▸" : MenuCommands.keys(of: item))) as NSString
            let quiet: [NSAttributedString.Key: Any] = [.font: Theme.font(11), .foregroundColor: Theme.secondary]
            right.draw(at: NSPoint(x: bounds.width - 14 - right.size(withAttributes: quiet).width, y: y + 5), withAttributes: quiet)
        }
    }
}
#endif
