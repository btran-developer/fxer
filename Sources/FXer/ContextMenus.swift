import AppKit
import FXCore

/// The menus of a right-click: one for files, and one for the folder itself, on empty space. Everything in them is in the menu bar, too.
extension MainMenu {
    private typealias Browser = BrowserWindowController

    /// Tags that say to which of the two an item belongs.
    fileprivate static let onFiles = 8, onFolder = 9

    /// Both in one, because the views that show it know only one. `menuNeedsUpdate` hides what doesn't belong.
    static func context(for browser: BrowserWindowController) -> NSMenu {
        let menu = NSMenu()
        menu.delegate = browser
        let files = [
            item("Open", #selector(Browser.openSelection)),
            item("Open in Editor", #selector(Browser.openInEditor)),
            item("Open in Terminal", #selector(Browser.openInTerminal)),
            openInAny(browser),
            item("Get Info", #selector(Browser.getInfo)),
            .separator(),
            item("Keep Change", #selector(Browser.markSeen)),
            item("Discard Change", #selector(Browser.putBack)),
            item("Settle Comment", #selector(Browser.settleComments)),
            item("Reply…", #selector(Browser.reply)),
            item("Comment on File…", #selector(Browser.commentOnFile)),
            .separator(),
            item("Rename", #selector(Browser.renameSelection)),
            item("Duplicate", #selector(Browser.duplicateSelection)),
            item("Compress", #selector(Browser.compressSelection)),
            item("Extract", #selector(Browser.extractSelection)),
            item("Move to Trash", #selector(Browser.trashSelection)),
            .separator(),
            item("Cut", #selector(NSText.cut(_:))),
            item("Copy", #selector(NSText.copy(_:))),
            copyAs(withKeys: false),
            .separator(),
            item("Add to Sidebar", #selector(Browser.toggleFavourite)),
        ]
        let folder = [
            item("New Folder", #selector(Browser.newFolder)),
            item("New File or Folder by Path…", #selector(Browser.newItemByPath)),
            item("Paste", #selector(NSText.paste(_:))),
            .separator(),
            item("Open in Editor", #selector(Browser.openInEditor)),
            item("Open in Terminal", #selector(Browser.openInTerminal)),
            openInAny(browser),
            .separator(),
            sortBy(withKeys: false),
            copyAs(withKeys: false),
            item("Get Info", #selector(Browser.getInfo)),
            item("Add to Sidebar", #selector(Browser.toggleFavourite)),
        ]
        files.forEach { $0.tag = onFiles }
        folder.forEach { $0.tag = onFolder }
        menu.items = files + folder
        return menu
    }

    private static func openInAny(_ browser: BrowserWindowController) -> NSMenuItem {
        let holder = NSMenuItem(title: "Open In", action: nil, keyEquivalent: "")
        let menu = NSMenu(title: "Open In"), apps = EveryApp(menu, for: browser)
        holder.submenu = menu
        // A menu doesn't hold on to its delegate.
        holder.representedObject = apps
        return holder
    }
}

/// Every app for a file or folder in one list. The menu bar has a menu for the agents alone, because there each can be started without looking for it here.
private final class EveryApp: NSObject, NSMenuDelegate {
    private weak var menu: NSMenu?
    private weak var browser: BrowserWindowController?

    init(_ menu: NSMenu, for browser: BrowserWindowController) {
        self.menu = menu
        self.browser = browser
        super.init()
        menu.delegate = self
        for name in [Launcher.didChange, Agents.didChange] { NotificationCenter.default.addObserver(self, selector: #selector(fill), name: name, object: nil) }
        fill()
    }

    func menuWillOpen(_ menu: NSMenu) { Agents.shared.refresh(askingShell: true) }

    @objc private func fill() {
        func section(_ title: String, _ items: [NSMenuItem]) -> [NSMenuItem] { items.isEmpty ? [] : [.sectionHeader(title: title)] + items }
        let finder = MainMenu.item("Finder", #selector(BrowserWindowController.showInFinder))
        finder.image = MainMenu.icon(ofFile: "/System/Library/CoreServices/Finder.app")
        let items = section("Editors", MainMenu.appItems(.editor)) + section("Terminals", MainMenu.appItems(.terminal)) + section("Agents", MainMenu.agentItems()) + [.separator(), finder]
        menu?.items = items
        // It can come while the menu is open.
        if let browser { items.forEach { browser.take($0) } }
    }
}

/// The context menu asks its own window: while another app is in front, as a terminal is, AppKit finds no window to ask, and a right-click works all the same.
extension BrowserWindowController: NSMenuDelegate {
    /// What can't be done here is left out, and not grey: the menu bar says what else there is, and ⌘K why it can't run.
    func menuNeedsUpdate(_ menu: NSMenu) {
        let selected = list.selectedItems, wanted = selected.isEmpty ? MainMenu.onFolder : MainMenu.onFiles
        for item in menu.items where !item.isSeparatorItem {
            take(item)
            item.isHidden = item.tag != wanted || !isPossible(item) || (item.action == #selector(openInTerminal) && !selected.allSatisfy(\.isFolder))
        }
        // One line between two groups, and none at an end.
        var line: NSMenuItem?, hasGroup = false
        for item in menu.items {
            if item.isSeparatorItem {
                item.isHidden = true
                if hasGroup { line = item }
            } else if !item.isHidden {
                line?.isHidden = false
                (line, hasGroup) = (nil, true)
            }
        }
    }

    /// Without asking who is in front.
    fileprivate func take(_ item: NSMenuItem) {
        if let action = item.action, responds(to: action) { item.target = self }
        item.submenu?.items.forEach(take)
    }

    /// A submenu, as long as anything in it is.
    private func isPossible(_ item: NSMenuItem) -> Bool {
        if let submenu = item.submenu { return submenu.items.contains { $0.action != nil && isPossible($0) } }
        return obstacle(to: item.action) == nil
    }
}
