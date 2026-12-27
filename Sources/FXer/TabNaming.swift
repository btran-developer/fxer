import AppKit
import FXCore

/// A window that shows one folder, alone or as a tab beside others.
protocol FolderTab: NSWindowController {
    var tab: TabNames.Tab { get }
}

/// Keeps two tabs with the same name apart. A name depends on the other tabs of the window, so all of them are named together.
/// It is the window's title, which AppKit shows in the tab and in the Window menu, and VoiceOver reads.
enum TabNaming {
    private static var isWaiting = false

    static func name(_ window: NSWindow?) {
        guard let window else { return }
        let tabs = (window.tabbedWindows ?? [window]).compactMap { window in (window.windowController as? any FolderTab).map { (window, $0.tab) } }
        for ((window, tab), name) in zip(tabs, TabNames.names(tabs.map(\.1))) {
            let title = SmallFile.displayable(name)
            if window.title != title { window.title = title }
            if window.tab.toolTip != tab.path { window.tab.toolTip = tab.path }
        }
    }

    /// Tabs were opened, closed or moved. AppKit is still at it when it says so.
    static func lookAgain() {
        guard !isWaiting else { return }
        isWaiting = true
        RunLoop.main.perform(inModes: [.common]) {
            MainActor.assumeIsolated {
                isWaiting = false
                var seen: Set<ObjectIdentifier> = []
                for window in NSApp.windows where window.windowController is any FolderTab && !seen.contains(ObjectIdentifier(window)) {
                    seen.formUnion((window.tabbedWindows ?? [window]).map(ObjectIdentifier.init))
                    name(window)
                }
            }
        }
    }
}
