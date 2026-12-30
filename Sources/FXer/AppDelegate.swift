import AppKit
import FXCore
import Synchronization

/// Resumes once, for whoever answers first.
private nonisolated final class FirstAnswer<T: Sendable>: Sendable {
    private let waiting: Mutex<CheckedContinuation<T, Never>?>
    init(_ continuation: CheckedContinuation<T, Never>) { waiting = Mutex(continuation) }

    func answer(_ value: T) {
        waiting.withLock { waiting in
            defer { waiting = nil }
            return waiting
        }?.resume(returning: value)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation {
    static var shared: AppDelegate { NSApp.delegate as! AppDelegate }

    private var controllers: [BrowserWindowController] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Before anything asks for a colour.
        Theme.use(Settings.theme)
        ManualLibrary.load()
        // Before the self-test, which needs it as well.
        OperationCenter.shared.onFilesChanged = { [weak self] in self?.refreshAll() }
        #if DEBUG || FXER_TOOLS
        if DevTools.runIfAsked() { return }
        #endif
        CloudPictures.atLaunch()
        Launcher.shared.refresh()
        Agents.shared.refresh()
        Places.setUp()
        Updates.begin()
        // `FXer ~/some/folder` starts there.
        let argument = CommandLine.arguments.dropFirst().first { !$0.hasPrefix("-") }
        let start = argument.flatMap { PathTools.parse($0, relativeTo: FileManager.default.currentDirectoryPath) }
        OperationCenter.shared.restore(from: UndoStore(path: SystemSetup.support + "/undo.json"))
        Task {
            // First, or a folder with comments would look as if it had none.
            await Comments.shared.open(CommentStore(in: SystemSetup.support))
            await Looking.shared.open(KeptFolders(in: SystemSetup.support))
            CommentSharing.shared.begin()
            await reopenSession()
            isReady = true
            Task { await Comments.shared.tidyDaily() }
            Task { await BranchLook.tidyDaily() }
            let asked = [start].compactMap(\.self) + waiting
            waiting = []
            if !asked.isEmpty { show(asked) } else if controllers.isEmpty { openWindow(at: NSHomeDirectory()) }
            if Settings.hasWelcomed { SystemSetup.checkViewer(in: NSApp.mainWindow) } else if asked.isEmpty { WelcomeWindow.show() }
            await SystemSetup.offerNewCommand(in: NSApp.mainWindow)
        }
        NSApp.activate()
    }

    // MARK: Asked by other apps

    private var isReady = false
    private var waiting: [String] = []

    /// From `fxer`, "Show in Finder" in other apps, and files dropped on the icon in the Dock.
    func application(_ application: NSApplication, open urls: [URL]) {
        let paths = urls.filter(\.isFileURL).map(\.standardizedPath)
        // It comes before the windows are there when it is what starts FXer.
        if isReady { show(paths) } else { waiting += paths }
    }

    /// Folders open, and files are selected in theirs.
    func show(_ paths: [String]) {
        Task {
            let places = await Task.detached { RevealPlan.make(for: paths) }.value
            for place in places {
                let front = NSApp.mainWindow?.windowController as? BrowserWindowController ?? controllers.last { $0.window?.isVisible == true }
                if let same = controllers.first(where: { $0.model.path == place.folder && $0.window?.isVisible == true && $0.window?.attachedSheet == nil }) {
                    same.window?.makeKeyAndOrderFront(nil)
                    if !place.names.isEmpty { same.show(place.folder, selecting: place.names) }
                } else {
                    openTab(at: place.folder, beside: front?.window, selecting: place.names)
                }
            }
            if places.isEmpty, controllers.isEmpty { openWindow(at: NSHomeDirectory()) }
            NSApp.activate()
        }
    }

    // MARK: Where you left off

    private var sessionTask: Task<Void, Never>?

    /// All windows and tabs. Folders that are gone lead to the nearest one there is, and a disk that does not answer is not waited for.
    private func reopenSession() async {
        if let saved = Settings.session ?? Settings.lastFolder.map({ SavedSession(windows: [.init(frame: "", tabs: [.init(path: $0, style: .list, selection: [], scroll: nil)], front: 0)]) }) { await reopen(saved) }
    }

    func reopen(_ saved: SavedSession) async {
        for window in saved.windows {
            var tabs: [SavedSession.Tab?] = []
            for task in window.tabs.map({ tab in Task { await Self.place(for: tab) } }) { tabs.append(await task.value) }
            var first: BrowserWindowController?, front: NSWindow?
            for (index, tab) in tabs.enumerated() {
                guard let tab else { continue }
                if let first {
                    let controller = add(BrowserWindowController(path: tab.path, style: tab.style, view: tab.view))
                    if let window = controller.window { (first.window?.tabbedWindows?.last ?? first.window)?.addTabbedWindow(window, ordered: .above) }
                    if index == window.front { front = controller.window }
                } else {
                    first = openWindow(at: tab.path, style: tab.style, view: tab.view, frame: window.frame.isEmpty ? nil : NSRectFromString(window.frame))
                    front = first?.window
                }
            }
            front?.makeKeyAndOrderFront(nil)
        }
    }

    /// Whichever comes first: the disk's answer, or one second.
    private static func place(for tab: SavedSession.Tab) async -> SavedSession.Tab? {
        await withCheckedContinuation { continuation in
            let shared = FirstAnswer(continuation)
            DispatchQueue.global().async { shared.answer(SavedSession.place(for: tab)) }
            DispatchQueue.global().asyncAfter(deadline: .now() + 1) { shared.answer(nil) }
        }
    }

    /// Soon after something changed, so that a crash loses little.
    func sessionDidChange() {
        guard isReady, sessionTask == nil else { return }
        sessionTask = Task {
            try? await Task.sleep(for: .seconds(2))
            sessionTask = nil
            saveSession()
        }
    }

    func session() -> SavedSession {
        var seen: Set<ObjectIdentifier> = [], windows: [SavedSession.Window] = []
        // The front window last, so that it opens on top again. Minimised and hidden ones are not in the order, and go first.
        let ordered = Array(NSApp.orderedWindows.reversed()), others = controllers.compactMap(\.window).filter { !ordered.contains($0) }
        for window in others + ordered where window.windowController is BrowserWindowController {
            let group = window.tabbedWindows ?? [window]
            guard seen.isDisjoint(with: group.map(ObjectIdentifier.init)) else { continue }
            seen.formUnion(group.map(ObjectIdentifier.init))
            let tabs = group.compactMap { ($0.windowController as? BrowserWindowController)?.saved }
            let front = window.tabGroup?.selectedWindow.flatMap { group.firstIndex(of: $0) } ?? 0
            windows.append(.init(frame: NSStringFromRect(window.frame), tabs: tabs, front: front))
        }
        return SavedSession(windows: windows)
    }

    private func saveSession() { if isReady { Settings.session = session() } }

    func applicationWillTerminate(_ notification: Notification) {
        saveSession()
        for controller in controllers { controller.model.branchLook.cancelFetching() }
        SelectionSharing.shared.end()
        Comments.shared.finish()
        CommentSharing.shared.end()
        OperationCenter.shared.finishSaving()
    }

    /// Quitting halfway through a copy is a choice, not an accident.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let running = OperationCenter.shared.active
        guard !running.isEmpty else { return .terminateNow }
        let alert = NSAlert()
        alert.messageText = "FXer is still working: \(running[0].title)."
        alert.informativeText = "If you stop now, finished items stay, and unfinished ones are left as they were."
        alert.addButton(withTitle: "Keep Working")
        alert.addButton(withTitle: "Stop and Quit")
        guard alert.runModal() == .alertSecondButtonReturn else { return .terminateCancel }
        Task {
            await stopWorking()
            NSApp.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    /// Waits until every operation has tidied up. One that is asking a question is answered with Cancel.
    func stopWorking() async {
        let center = OperationCenter.shared
        while !center.active.isEmpty {
            center.active.forEach { $0.control.cancel() }
            for window in controllers.compactMap(\.window) { if let sheet = window.attachedSheet { window.endSheet(sheet, returnCode: .cancel) } }
            try? await Task.sleep(for: .milliseconds(50))
        }
    }

    func refreshAll() { controllers.forEach { $0.list.allModels.forEach { $0.refresh() } } }

    @objc func checkForUpdates(_ sender: Any?) { Updates.check() }

    /// Why an action of the app itself can't run now, or nil when it can.
    func obstacle(to action: Selector?) -> String? { action == #selector(checkForUpdates) ? Updates.obstacle : nil }

    @objc func showSettings(_ sender: Any?) { SettingsWindow.show() }
    @objc func showWelcome(_ sender: Any?) { WelcomeWindow.show() }
    @objc func showManual(_ sender: Any?) { ManualWindowController.show() }
    @objc func chooseScenery(_ sender: NSMenuItem) {
        if let new = (sender.representedObject as? String).flatMap(Scenery.init) { Settings.scenery = new }
    }
    @objc func chooseTheme(_ sender: NSMenuItem) {
        if let raw = sender.representedObject as? String { Settings.theme = WindowTheme(saved: raw) }
    }
    @objc func showShortcuts(_ sender: Any?) { ShortcutsWindow.toggle() }

    /// Catches what live updates can miss, such as changes on network disks.
    func applicationDidBecomeActive(_ notification: Notification) {
        controllers.forEach { $0.list.allModels.forEach { $0.refresh() } }
        // An editor may have been installed in the meantime.
        if !Settings.isEphemeral { Launcher.shared.refresh() }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if controllers.isEmpty { openWindow(at: NSHomeDirectory()) }
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool { true }

    // MARK: Windows and tabs

    @discardableResult
    func openWindow(at path: String, style: FolderStyle = Settings.style, view: NavigationHistory.ViewState = .init(), frame wanted: NSRect? = nil) -> BrowserWindowController {
        let controller = add(BrowserWindowController(path: path, style: style, view: view))
        guard let window = controller.window else { return controller }
        // Tabbing is automatic for windows that prefer it; a new window should stay a window.
        window.tabbingMode = .disallowed
        if let wanted, isOnScreen(wanted) {
            window.setFrame(wanted, display: false)
        } else if let front = NSApp.mainWindow {
            window.setContentSize(front.contentRect(forFrameRect: front.frame).size)
            window.setFrameTopLeftPoint(NSPoint(x: front.frame.minX + 24, y: front.frame.maxY - 24))
        } else {
            window.center()
            // Only where a screen still is.
            if let frame = Settings.windowFrame, isOnScreen(frame) {
                window.setFrame(frame, display: false)
            }
        }
        window.makeKeyAndOrderFront(nil)
        window.tabbingMode = .preferred
        return controller
    }

    private func isOnScreen(_ frame: NSRect) -> Bool {
        NSScreen.screens.contains { $0.visibleFrame.intersection(frame).width > 200 && $0.visibleFrame.intersection(frame).height > 200 }
    }

    private func add(_ controller: BrowserWindowController) -> BrowserWindowController {
        controllers.append(controller)
        return controller
    }

    func openTab(at path: String, beside window: NSWindow?, selecting names: Set<String> = []) {
        let style = (window?.windowController as? BrowserWindowController)?.list.style.inNewTab(else: Settings.style) ?? Settings.style
        guard let window else { openWindow(at: path, view: .init(selection: names)); return }
        let controller = add(BrowserWindowController(path: path, style: style, view: .init(selection: names)))
        guard let tab = controller.window else { return }
        // In its place before anybody sees it. Otherwise its buttons move aside a moment later.
        controller.layOut(in: window.frame)
        window.addTabbedWindow(tab, ordered: .above)
        tab.makeKeyAndOrderFront(nil)
    }

    func forget(_ controller: BrowserWindowController) {
        controllers.removeAll { $0 === controller }
        SelectionSharing.shared.closed(controller, next: controllers.last)
        if controllers.isEmpty, InfoPanel.isOpen { InfoPanel.shared.close() }
        sessionDidChange()
    }

    private var front: BrowserWindowController? { NSApp.mainWindow?.windowController as? BrowserWindowController }

    @objc func newBrowserWindow(_ sender: Any?) { openWindow(at: NSHomeDirectory()) }

    /// A new tab starts where you are, like a new terminal tab.
    @objc func newBrowserTab(_ sender: Any?) { openTab(at: front?.model.path ?? NSHomeDirectory(), beside: front?.window) }

    @objc func toggleHiddenFiles(_ sender: Any?) {
        Settings.showsHidden.toggle()
        controllers.forEach { $0.list.allModels.forEach { $0.hiddenSettingDidChange() } }
    }

    @objc func toggleFoldersFirst(_ sender: Any?) {
        Settings.order.foldersAlwaysFirst.toggle()
        controllers.forEach { $0.list.setFoldersFirst(Settings.order.foldersAlwaysFirst) }
    }

    /// All tabs of all windows but this one, each with its folder.
    func openTabs(besides window: NSWindow) -> [(window: NSWindow, path: String)] {
        controllers.compactMap { controller in controller.window.flatMap { $0 === window ? nil : ($0, controller.model.path) } }
    }

    @objc func toggleQuietFolders(_ sender: Any?) {
        Settings.quietFolders.toggle()
        controllers.forEach { $0.list.allModels.forEach { $0.quietSettingDidChange() } }
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if item.action == #selector(chooseScenery) { item.state = item.representedObject as? String == Settings.scenery.rawValue ? .on : .off }
        if item.action == #selector(chooseTheme) { item.state = item.representedObject as? String == Settings.theme.rawValue ? .on : .off }
        if item.action == #selector(toggleQuietFolders) { item.state = Settings.quietFolders ? .on : .off }
        if item.action == #selector(toggleFoldersFirst) { item.state = Settings.order.foldersAlwaysFirst ? .on : .off }
        if item.action == #selector(toggleHiddenFiles) { item.title = Settings.showsHidden ? "Hide Hidden Files" : "Show Hidden Files" }
        return obstacle(to: item.action) == nil
    }
}
