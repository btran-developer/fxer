import AppKit
import FXCore

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation {
    static var shared: AppDelegate { NSApp.delegate as! AppDelegate }

    private var controllers: [BrowserWindowController] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        #if DEBUG || FXER_TOOLS
        if DevTools.runIfAsked() { return }
        #endif
        // `FXer ~/some/folder` starts there.
        let argument = CommandLine.arguments.dropFirst().first { !$0.hasPrefix("-") }
        let start = argument.flatMap { PathTools.parse($0, relativeTo: FileManager.default.currentDirectoryPath) }
        openWindow(at: start.map(PathTools.nearestExistingFolder) ?? NSHomeDirectory())
        NSApp.activate()
    }

    /// Catches what live updates can miss, such as changes on network disks.
    func applicationDidBecomeActive(_ notification: Notification) { controllers.forEach { $0.model.refresh() } }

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
            window.setFrameTopLeftPoint(NSPoint(x: front.frame.minX + 24, y: front.frame.maxY - 24))
        } else {
            window.center()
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

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if item.action == #selector(toggleHiddenFiles) { item.title = Settings.showsHidden ? "Hide Hidden Files" : "Show Hidden Files" }
        return true
    }
}
