import AppKit
import FXCore

/// Every action FXer has is in here, with its shortcut.
enum MainMenu {
    private typealias Browser = BrowserWindowController
    private static let up = String(UnicodeScalar(NSUpArrowFunctionKey)!)
    private static let down = String(UnicodeScalar(NSDownArrowFunctionKey)!)

    /// Marks the items made here, apart from those AppKit adds.
    static let ours = NSUserInterfaceItemIdentifier("fxer")
    /// The tag of the palette's own items, which it leaves out of its list.
    static let isPalette = 7

    static func make() -> NSMenu {
        let main = NSMenu()
        func add(_ title: String, _ items: [NSMenuItem]) -> NSMenu {
            let holder = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            let menu = NSMenu(title: title)
            menu.items = items
            holder.submenu = menu
            main.addItem(holder)
            return menu
        }

        _ = add("FXer", [
            item("About FXer", #selector(NSApplication.orderFrontStandardAboutPanel(_:))),
            .separator(),
            item("Settings…", #selector(AppDelegate.showSettings), ","),
            .separator(),
            item("Hide FXer", #selector(NSApplication.hide(_:)), "h"),
            item("Hide Others", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option]),
            item("Show All", #selector(NSApplication.unhideAllApplications(_:))),
            .separator(),
            item("Quit FXer", #selector(NSApplication.terminate(_:)), "q"),
        ])

        // A menu item can show one shortcut. This twin gives Open its second one.
        let openAgain = item("Open", #selector(Browser.openSelection), down)
        openAgain.isHidden = true
        openAgain.allowsKeyEquivalentWhenHidden = true
        _ = add("File", [
            item("New Window", #selector(AppDelegate.newBrowserWindow), "n"),
            item("New Tab", #selector(AppDelegate.newBrowserTab), "t"),
            item("New Folder", #selector(Browser.newFolder), "n", [.command, .shift]),
            item("New File or Folder by Path…", #selector(Browser.newItemByPath), "n", [.command, .option]),
            .separator(),
            item("Open", #selector(Browser.openSelection), "o"),
            openAgain,
            item("Quick Look", #selector(Browser.toggleQuickLook), "y"),
            item("Show in Enclosing Folder", #selector(Browser.revealSelection), "\r"),
            .separator(),
            item("Open in Editor", #selector(Browser.openInEditor), "e", [.command, .shift]),
            item("Open in Terminal", #selector(Browser.openInTerminal), "t", [.command, .shift]),
            openIn(),
            .separator(),
            item("Rename", #selector(Browser.renameSelection), String(UnicodeScalar(NSF2FunctionKey)!), []),
            item("Duplicate", #selector(Browser.duplicateSelection), "d"),
            item("Move to Trash", #selector(Browser.trashSelection), "\u{8}"),
            .separator(),
            item("Close", #selector(NSWindow.performClose(_:)), "w"),
        ])

        _ = add("Edit", [
            item("Undo", #selector(Browser.undoLast), "z"),
            item("Redo", #selector(Browser.redoLast), "z", [.command, .shift]),
            .separator(),
            item("Cut", #selector(NSText.cut(_:)), "x"),
            item("Copy", #selector(NSText.copy(_:)), "c"),
            copyAs(withKeys: true),
            item("Paste", #selector(NSText.paste(_:)), "v"),
            item("Move Items Here", #selector(Browser.pasteMoving), "v", [.command, .option]),
            item("Select All", #selector(NSText.selectAll(_:)), "a"),
            .separator(),
            item("Filter", #selector(Browser.showFilter), "f"),
        ])

        let sort = NSMenuItem(title: "Sort By", action: nil, keyEquivalent: "")
        sort.submenu = NSMenu(title: "Sort By")
        let columns: [(ItemOrder.Column, String)] = [(.name, "Name"), (.modified, "Date Modified"), (.size, "Size"), (.kind, "Kind")]
        for (index, (column, title)) in columns.enumerated() {
            let entry = item(title, #selector(Browser.sortByColumn), "\(index + 1)", [.command, .control])
            entry.representedObject = column.rawValue
            sort.submenu?.addItem(entry)
        }
        _ = add("View", [
            item("Show Hidden Files", #selector(AppDelegate.toggleHiddenFiles), ".", [.command, .shift]),
            sort,
            item("Refresh", #selector(Browser.refreshFolder), "r"),
            .separator(),
            item("Toggle Sidebar", #selector(NSSplitViewController.toggleSidebar(_:)), "s", [.command, .control]),
            item("Enter Full Screen", #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control]),
        ])

        let shortcuts: [String: (String, NSEvent.ModifierFlags)] = [
            "Home": ("h", [.command, .shift]), "Desktop": ("d", [.command, .shift]),
            "Documents": ("o", [.command, .shift]), "Downloads": ("l", [.command, .option]),
            "Applications": ("a", [.command, .shift]),
        ]
        let places = SidebarViewController.favourites.filter { $0.name != "dev" || PathTools.isFolder($0.path) }.map { place in
            let keys = shortcuts[place.name] ?? ("", [])
            let entry = item(place.name, #selector(Browser.goToPlace), keys.0, keys.1)
            entry.image = NSImage(systemSymbolName: place.symbol, accessibilityDescription: nil)
            entry.representedObject = place.path
            return entry
        }
        _ = add("Go", [
            item("Back", #selector(Browser.goBack), "["),
            item("Forward", #selector(Browser.goForward), "]"),
            item("Enclosing Folder", #selector(Browser.goUp), up),
            .separator(),
        ] + places + [
            .separator(),
            palette("Go to Anything…", "k"),
            palette("Go to Folder…", "g", [.command, .shift]),
        ])

        NSApp.windowsMenu = add("Window", [
            item("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m"),
            item("Zoom", #selector(NSWindow.performZoom(_:))),
        ])
        NSApp.helpMenu = add("Help", [item("Keyboard Shortcuts", #selector(AppDelegate.showShortcuts), "/")])
        return main
    }

    private static func palette(_ title: String, _ key: String, _ modifiers: NSEvent.ModifierFlags = .command) -> NSMenuItem {
        let entry = item(title, #selector(Browser.showPalette), key, modifiers)
        entry.tag = isPalette
        return entry
    }

    // MARK: Submenus

    private static let copyAsDelegate = CopyAsDelegate()

    private static func copyAs(withKeys: Bool) -> NSMenuItem {
        let holder = NSMenuItem(title: "Copy As", action: nil, keyEquivalent: ""), menu = NSMenu(title: "Copy As")
        menu.items = [
            item("Full Path", #selector(Browser.copyPath), withKeys ? "c" : "", [.command, .shift]),
            item("Path in Project", #selector(Browser.copyProjectPath)),
            item("Path for the Shell", #selector(Browser.copyShellPath)),
            item("File Name", #selector(Browser.copyName)),
            item("Markdown Link", #selector(Browser.copyMarkdown)),
            item("GitHub Link", #selector(Browser.copyGitHubLink)),
        ]
        menu.delegate = copyAsDelegate
        holder.submenu = menu
        return holder
    }

    /// Whether there is a GitHub link takes a moment to find out, so it is asked when the menu opens.
    private final class CopyAsDelegate: NSObject, NSMenuDelegate {
        func menuWillOpen(_ menu: NSMenu) { NSApp.sendAction(#selector(Browser.checkGitHubLink), to: nil, from: menu) }
    }

    private static let openInDelegate = OpenInDelegate()

    private static func openIn() -> NSMenuItem {
        let holder = NSMenuItem(title: "Open In", action: nil, keyEquivalent: ""), menu = NSMenu(title: "Open In")
        holder.submenu = menu
        openInDelegate.menus.append(menu)
        openInDelegate.fill()
        return holder
    }

    /// One item for each editor and terminal on this Mac.
    private final class OpenInDelegate: NSObject {
        var menus: [NSMenu] = []

        override init() {
            super.init()
            NotificationCenter.default.addObserver(self, selector: #selector(fill), name: Launcher.didChange, object: nil)
        }

        @objc func fill() {
            func items(_ role: KnownApp.Role) -> [NSMenuItem] {
                Launcher.shared.apps(role).map { app in
                    let entry = item(app.known.name, #selector(Browser.openInApp))
                    entry.representedObject = app.known.id
                    let icon = NSWorkspace.shared.icon(forFile: app.path)
                    icon.size = NSSize(width: 16, height: 16)
                    entry.image = icon
                    return entry
                }
            }
            for menu in menus {
                let editors = items(.editor), terminals = items(.terminal)
                menu.items = editors + (editors.isEmpty || terminals.isEmpty ? [] : [.separator()]) + terminals
                if menu.items.isEmpty { menu.addItem(NSMenuItem(title: "No editors or terminals found", action: nil, keyEquivalent: "")) }
            }
        }
    }

    static func context() -> NSMenu {
        let menu = NSMenu()
        menu.items = [
            item("Open", #selector(Browser.openSelection)),
            item("Quick Look", #selector(Browser.toggleQuickLook)),
            item("Open in Editor", #selector(Browser.openInEditor)),
            item("Open in Terminal", #selector(Browser.openInTerminal)),
            openIn(),
            .separator(),
            item("Rename", #selector(Browser.renameSelection)),
            item("Duplicate", #selector(Browser.duplicateSelection)),
            item("Move to Trash", #selector(Browser.trashSelection)),
            .separator(),
            item("Cut", #selector(NSText.cut(_:))),
            item("Copy", #selector(NSText.copy(_:))),
            item("Paste", #selector(NSText.paste(_:))),
            copyAs(withKeys: false),
            .separator(),
            item("New Folder", #selector(Browser.newFolder)),
        ]
        return menu
    }

    private static func item(
        _ title: String, _ action: Selector, _ key: String = "", _ modifiers: NSEvent.ModifierFlags = .command
    ) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.identifier = ours
        if !key.isEmpty { item.keyEquivalentModifierMask = modifiers }
        return item
    }
}
