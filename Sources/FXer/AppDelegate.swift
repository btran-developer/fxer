import AppKit
import FXCore
import Synchronization

/// Resumes once, for whoever answers first.
private nonisolated final class FirstAnswer: Sendable {
    private let waiting: Mutex<CheckedContinuation<Bool, Never>?>
    init(_ continuation: CheckedContinuation<Bool, Never>) { waiting = Mutex(continuation) }

    func answer(_ value: Bool) {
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
        #if DEBUG || FXER_TOOLS
        if DevTools.runIfAsked() { return }
        #endif
        Launcher.shared.refresh()
        // `FXer ~/some/folder` starts there.
        let argument = CommandLine.arguments.dropFirst().first { !$0.hasPrefix("-") }
        let start = argument.flatMap { PathTools.parse($0, relativeTo: FileManager.default.currentDirectoryPath) }
        if let start { openWindow(at: PathTools.nearestExistingFolder(to: start)) } else { reopenLastFolder() }
        NSApp.activate()
    }

    /// Where you left off, unless that folder is gone or its disk does not answer.
    private func reopenLastFolder() {
        guard let last = Settings.lastFolder else { openWindow(at: NSHomeDirectory()); return }
        Task {
            // Whichever comes first: the disk's answer, or one second.
            let isThere = await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
                let shared = FirstAnswer(continuation)
                DispatchQueue.global().async { shared.answer(PathTools.isFolder(last)) }
                DispatchQueue.global().asyncAfter(deadline: .now() + 1) { shared.answer(false) }
            }
            if controllers.isEmpty { openWindow(at: isThere ? last : NSHomeDirectory()) }
        }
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
        running.forEach { $0.control.cancel() }
        Task {
            while !OperationCenter.shared.active.isEmpty { try? await Task.sleep(for: .milliseconds(50)) }
            NSApp.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    func refreshAll() { controllers.forEach { $0.model.refresh() } }

    @objc func showSettings(_ sender: Any?) { SettingsWindow.show() }
    @objc func showShortcuts(_ sender: Any?) { ShortcutsWindow.toggle() }

    /// Catches what live updates can miss, such as changes on network disks.
    func applicationDidBecomeActive(_ notification: Notification) {
        controllers.forEach { $0.model.refresh() }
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
    func openWindow(at path: String) -> BrowserWindowController {
        let controller = BrowserWindowController(path: path)
        controllers.append(controller)
        guard let window = controller.window else { return controller }
        // Tabbing is automatic for windows that prefer it; a new window should stay a window.
        window.tabbingMode = .disallowed
        if let front = NSApp.mainWindow {
            window.setContentSize(front.contentRect(forFrameRect: front.frame).size)
            window.setFrameTopLeftPoint(NSPoint(x: front.frame.minX + 24, y: front.frame.maxY - 24))
        } else {
            window.center()
            // Only where a screen still is.
            if let frame = Settings.windowFrame, NSScreen.screens.contains(where: { $0.visibleFrame.intersection(frame).width > 200 && $0.visibleFrame.intersection(frame).height > 200 }) {
                window.setFrame(frame, display: false)
            }
        }
        window.makeKeyAndOrderFront(nil)
        window.tabbingMode = .preferred
        return controller
    }

    func openTab(at path: String, beside window: NSWindow?) {
        guard let window else { openWindow(at: path); return }
        let controller = BrowserWindowController(path: path)
        controllers.append(controller)
        guard let tab = controller.window else { return }
        window.addTabbedWindow(tab, ordered: .above)
        tab.makeKeyAndOrderFront(nil)
    }

    func forget(_ controller: BrowserWindowController) { controllers.removeAll { $0 === controller } }

    private var front: BrowserWindowController? { NSApp.mainWindow?.windowController as? BrowserWindowController }

    @objc func newBrowserWindow(_ sender: Any?) { openWindow(at: NSHomeDirectory()) }

    /// A new tab starts where you are, like a new terminal tab.
    @objc func newBrowserTab(_ sender: Any?) { openTab(at: front?.model.path ?? NSHomeDirectory(), beside: front?.window) }

    @objc func toggleHiddenFiles(_ sender: Any?) {
        Settings.showsHidden.toggle()
        controllers.forEach { $0.model.hiddenSettingDidChange() }
    }

    @objc func toggleQuietFolders(_ sender: Any?) {
        Settings.quietFolders.toggle()
        controllers.forEach { $0.model.quietSettingDidChange() }
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if item.action == #selector(toggleQuietFolders) { item.state = Settings.quietFolders ? .on : .off }
        if item.action == #selector(toggleHiddenFiles) { item.title = Settings.showsHidden ? "Hide Hidden Files" : "Show Hidden Files" }
        return true
    }
}
