import AppKit
import FXCore

/// Every action FXer has is in here, with its shortcut. None takes three of ⌃⌥⇧⌘, which is hard on the hand: rather none, and a button where it is needed.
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
            item("Check for Updates…", #selector(AppDelegate.checkForUpdates)),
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
        let openAgain = twin(item("Open", #selector(Browser.openSelection), down))
        _ = add("File", [
            item("New Window", #selector(AppDelegate.newBrowserWindow), "n"),
            item("New Tab", #selector(AppDelegate.newBrowserTab), "t"),
            item("New Folder", #selector(Browser.newFolder), "n", [.command, .shift]),
            item("New File or Folder by Path…", #selector(Browser.newItemByPath), "n", [.command, .option]),
            .separator(),
            item("Open", #selector(Browser.openSelection), "o"),
            openAgain,
            item("Preview", #selector(Browser.togglePreview)),
            item("Quick Look", #selector(Browser.toggleQuickLook), "y"),
            item("Get Info", #selector(Browser.getInfo), "i"),
            item("Show in Enclosing Folder", #selector(Browser.revealSelection), "\r"),
            item("Show in Finder", #selector(Browser.showInFinder)),
            .separator(),
            item("Open in Editor", #selector(Browser.openInEditor), "e", [.command, .shift]),
            item("Open in Terminal", #selector(Browser.openInTerminal), "t", [.command, .shift]),
            openIn(),
            item("Open Agent Here", #selector(Browser.openAgent), "a", [.command, .control]),
            openInAgent(),
            .separator(),
            item("Rename", #selector(Browser.renameSelection), String(UnicodeScalar(NSF2FunctionKey)!), []),
            item("Duplicate", #selector(Browser.duplicateSelection), "d"),
            item("Compress", #selector(Browser.compressSelection)),
            item("Extract", #selector(Browser.extractSelection)),
            item("Move to Trash", #selector(Browser.trashSelection), "\u{8}"),
            item("Empty Trash…", #selector(Browser.emptyTrash)),
            item("Add to Sidebar", #selector(Browser.toggleFavourite), "t", [.command, .control]),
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
            item("Copy Path of Latest Screenshot", #selector(Browser.copyScreenshotPath)),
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
        let theme = NSMenuItem(title: "Theme", action: nil, keyEquivalent: "")
        theme.submenu = NSMenu(title: "Theme")
        for value in WindowTheme.allCases {
            let entry = item(value.title, #selector(AppDelegate.chooseTheme))
            entry.representedObject = value.rawValue
            theme.submenu?.addItem(entry)
        }
        let scenery = NSMenuItem(title: "Scenery", action: nil, keyEquivalent: "")
        scenery.submenu = NSMenu(title: "Scenery")
        for (title, value) in [("Full", Scenery.full), ("Soft", .soft), ("Off", .off)] {
            let entry = item(title, #selector(AppDelegate.chooseScenery))
            entry.representedObject = value.rawValue
            scenery.submenu?.addItem(entry)
        }
        _ = add("View", [
            item("As Icons", #selector(Browser.showAsIcons), "1"),
            item("As List", #selector(Browser.showAsList), "2"),
            item("As Columns", #selector(Browser.showAsColumns), "3"),
            item("As Storage", #selector(Browser.showAsStorage), "4"),
            item("Larger Icons", #selector(Browser.enlargeIcons), "+"),
            // Without Shift, as on most keyboards.
            twin(item("Larger Icons", #selector(Browser.enlargeIcons), "=")),
            item("Smaller Icons", #selector(Browser.shrinkIcons), "-"),
            .separator(),
            item("Show Hidden Files", #selector(AppDelegate.toggleHiddenFiles), ".", [.command, .shift]),
            item("Quiet Folders in Projects", #selector(AppDelegate.toggleQuietFolders)),
            sort,
            foldersFirst(),
            item("Refresh", #selector(Browser.refreshFolder), "r"),
            .separator(),
            item("Show Preview Beside the List", #selector(Browser.toggleSidePreview), "p", [.command, .shift]),
            item("Focused Layout", #selector(Browser.toggleFocus), "e"),
            item("Toggle Sidebar", #selector(NSSplitViewController.toggleSidebar(_:)), "s", [.command, .option]),
            // macOS lists this one among its own, so it may not arrive everywhere.
            twin(item("Toggle Sidebar", #selector(NSSplitViewController.toggleSidebar(_:)), "s", [.command, .control])),
            theme,
            scenery,
            item("Enter Full Screen", #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control]),
        ])

        goMenu = add("Go", [])
        fillGo()
        NotificationCenter.default.addObserver(forName: Places.didChange, object: nil, queue: .main) { _ in MainActor.assumeIsolated { fillGo() } }

        let run = NSMenuItem(title: "Run", action: nil, keyEquivalent: "")
        run.submenu = runMenu
        runMenu.delegate = runDelegate
        _ = add("Project", [
            item("Show Changes", #selector(Browser.toggleChanges), "g"),
            item("Review Changes", #selector(Browser.toggleLooked), "g", [.command, .option]),
            item("Keep Change", #selector(Browser.markSeen), "m", [.command, .shift]),
            item("Keep All Changes", #selector(Browser.markAllSeen)),
            item("Review Kept Changes Again", #selector(Browser.takeBackSeen)),
            item("Discard Change", #selector(Browser.putBack)),
            item("Discard Selected Lines", #selector(Browser.discardLines)),
            item("Comment…", #selector(Browser.commentOnLines), "c", [.command, .control]),
            item("Comment on File…", #selector(Browser.commentOnFile)),
            item("Copy Comments for Agent", #selector(Browser.copyComments)),
            item("Remove Comments…", #selector(Browser.removeComments)),
            item("Check the Answers", #selector(Browser.toggleAnswers), "g", [.command, .control]),
            item("Settle Comment", #selector(Browser.settleComments), "m", [.command, .control]),
            item("Settle All Comments…", #selector(Browser.settleAllAnswered)),
            item("Reply…", #selector(Browser.reply), "r", [.command, .control]),
            item("Review a Branch or MR…", #selector(Browser.chooseBranch)),
            item("Choose Target Branch…", #selector(Browser.chooseTarget)),
            item("Fetch the MR Again", #selector(Browser.fetchReviewAgain)),
            item("Track Changes Here", #selector(Browser.keepTrack)),
            item("Stop Tracking Changes…", #selector(Browser.stopKeepingTrack)),
            .separator(),
            item("Go to Project Root", #selector(Browser.goToProject), up, [.command, .shift]),
            item("Go to Another Worktree…", #selector(Browser.showWorktrees)),
            .separator(),
            item("Choose a Command to Run…", #selector(Browser.showRunMenu), "r", [.command, .option]),
            run,
            .separator(),
            item("Move Generated Folders to Trash…", #selector(Browser.trashGenerated)),
            .separator(),
            item("Connect AI Agents…", #selector(AppDelegate.showSettings)),
            item("Copy Note for Agents", #selector(Browser.copyAgentNote)),
        ])

        NSApp.windowsMenu = add("Window", [
            item("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m"),
            item("Zoom", #selector(NSWindow.performZoom(_:))),
            .separator(),
            item("Show Previous Tab", #selector(NSWindow.selectPreviousTab(_:)), "\t", [.control, .shift]),
            item("Show Next Tab", #selector(NSWindow.selectNextTab(_:)), "\t", [.control]),
            twin(item("Show Previous Tab", #selector(NSWindow.selectPreviousTab(_:)), "{", [.command, .shift])),
            twin(item("Show Next Tab", #selector(NSWindow.selectNextTab(_:)), "}", [.command, .shift])),
        ])
        NSApp.helpMenu = add("Help", [
            // Not Cmd-?, which macOS keeps for the search in this menu. It takes the key away from an item that has it.
            item("FXer Manual", #selector(AppDelegate.showManual), "/", [.command, .option]),
            item("Welcome to FXer", #selector(AppDelegate.showWelcome)),
            item("Keyboard Shortcuts", #selector(AppDelegate.showShortcuts), "/"),
        ])
        return main
    }

    private static func foldersFirst() -> NSMenuItem {
        let entry = item("Folders First", #selector(AppDelegate.toggleFoldersFirst))
        entry.subtitle = "Also by date and size"
        return entry
    }

    /// A second shortcut for something that has one, which only shows in the documentation.
    private static func twin(_ item: NSMenuItem) -> NSMenuItem {
        item.isHidden = true
        item.allowsKeyEquivalentWhenHidden = true
        return item
    }

    private static var goMenu: NSMenu?

    /// The usual places keep their shortcuts, also when they are not in the sidebar. Below them those people added.
    private static func fillGo() {
        let shortcuts: [String: (String, NSEvent.ModifierFlags)] = [
            "Home": ("h", [.command, .shift]), "Desktop": ("d", [.command, .shift]),
            "Documents": ("o", [.command, .shift]), "Downloads": ("l", [.command, .shift]),
            "Applications": ("a", [.command, .shift]),
        ]
        func entry(_ place: Places.Place, _ keys: (String, NSEvent.ModifierFlags)?) -> NSMenuItem {
            let entry = item(place.name, #selector(Browser.goToPlace), keys?.0 ?? "", keys?.1 ?? [])
            entry.image = NSImage(systemSymbolName: place.symbol, accessibilityDescription: nil)
            entry.representedObject = place.path
            return entry
        }
        let own = Places.own.map { entry($0, nil) }
        // Finder's own shortcut for it.
        let downloads = Places.standard.filter { $0.name == "Downloads" }.map { twin(entry($0, ("l", [.command, .option]))) }
        goMenu?.items = [
            item("Back", #selector(Browser.goBack), "["),
            item("Forward", #selector(Browser.goForward), "]"),
            item("Enclosing Folder", #selector(Browser.goUp), up),
            .separator(),
        ] + Places.standard.map { entry($0, shortcuts[$0.name]) } + downloads + (own.isEmpty ? [] : [.separator()]) + own + [
            .separator(),
            palette("Go to Anything…", "k"),
            palette("Go to Folder…", "g", [.command, .shift]),
        ]
    }

    private static func palette(_ title: String, _ key: String, _ modifiers: NSEvent.ModifierFlags = .command) -> NSMenuItem {
        let entry = item(title, #selector(Browser.showPalette), key, modifiers)
        entry.tag = isPalette
        return entry
    }

    // MARK: Submenus

    private static let runMenu = NSMenu(title: "Run")
    private static let runDelegate = RunDelegate()

    /// The project's own commands, as they are when the menu opens.
    private final class RunDelegate: NSObject, NSMenuDelegate {
        func menuNeedsUpdate(_ menu: NSMenu) { fillRun(for: NSApp.mainWindow?.windowController as? Browser) }
    }

    static func fillRun(for browser: BrowserWindowController?) { runMenu.items = runItems(for: browser) }

    /// Each shows exactly what it will run, and below that what it stands for.
    static func runItems(for browser: BrowserWindowController?) -> [NSMenuItem] {
        let commands = browser?.model.project?.commands ?? []
        var items: [NSMenuItem] = [], source: String?
        for command in commands {
            if command.source != source {
                items.append(.sectionHeader(title: command.source))
                source = command.source
            }
            let entry = item(command.title, #selector(Browser.runCommand))
            entry.representedObject = command
            entry.subtitle = command.detail.isEmpty || command.detail == command.line ? nil : command.detail
            if !command.isSafe {
                entry.action = nil
                entry.subtitle = "Not run: its name could be taken for something else"
            }
            items.append(entry)
        }
        if items.isEmpty { items = [NSMenuItem(title: "No commands found", action: nil, keyEquivalent: "")] }
        return items
    }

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

    private static let agentDelegate = AgentDelegate()

    private static func openInAgent() -> NSMenuItem {
        let holder = NSMenuItem(title: "Open In Agent", action: nil, keyEquivalent: ""), menu = NSMenu(title: "Open In Agent")
        holder.submenu = menu
        menu.delegate = agentDelegate
        agentDelegate.menus.append(menu)
        agentDelegate.fill()
        return holder
    }

    /// One item for each agent on this Mac, and a way to add another.
    private final class AgentDelegate: NSObject, NSMenuDelegate {
        var menus: [NSMenu] = []

        override init() {
            super.init()
            NotificationCenter.default.addObserver(self, selector: #selector(fill), name: Agents.didChange, object: nil)
        }

        func menuWillOpen(_ menu: NSMenu) { Agents.shared.refresh(askingShell: true) }

        @objc func fill() {
            for menu in menus {
                let agents = Agents.shared.found.map { found in
                    let entry = item(found.agent.name, #selector(Browser.openInAgent))
                    entry.representedObject = found.agent.name
                    return entry
                }
                menu.items = (agents.isEmpty ? [NSMenuItem(title: "No agents found", action: nil, keyEquivalent: "")] : agents)
                    + [.separator(), item("Add Your Own…", #selector(AppDelegate.showSettings))]
            }
        }
    }

    /// What a context menu leaves out when it makes no sense for the files at hand.
    fileprivate static let isOptional = 8

    private static func onlyWhenPossible(_ item: NSMenuItem) -> NSMenuItem {
        item.tag = isOptional
        return item
    }

    static func context(for browser: BrowserWindowController) -> NSMenu {
        let menu = NSMenu()
        menu.delegate = browser
        menu.items = [
            item("Open", #selector(Browser.openSelection)),
            item("Preview", #selector(Browser.togglePreview)),
            item("Open in Editor", #selector(Browser.openInEditor)),
            item("Open in Terminal", #selector(Browser.openInTerminal)),
            openIn(),
            openInAgent(),
            item("Show in Finder", #selector(Browser.showInFinder)),
            item("Get Info", #selector(Browser.getInfo)),
            onlyWhenPossible(item("Keep Change", #selector(Browser.markSeen))),
            onlyWhenPossible(item("Discard Change", #selector(Browser.putBack))),
            onlyWhenPossible(item("Settle Comment", #selector(Browser.settleComments))),
            onlyWhenPossible(item("Reply…", #selector(Browser.reply))),
            onlyWhenPossible(item("Comment on File…", #selector(Browser.commentOnFile))),
            .separator(),
            item("Rename", #selector(Browser.renameSelection)),
            item("Duplicate", #selector(Browser.duplicateSelection)),
            item("Compress", #selector(Browser.compressSelection)),
            onlyWhenPossible(item("Extract", #selector(Browser.extractSelection))),
            item("Move to Trash", #selector(Browser.trashSelection)),
            .separator(),
            item("Cut", #selector(NSText.cut(_:))),
            item("Copy", #selector(NSText.copy(_:))),
            item("Paste", #selector(NSText.paste(_:))),
            copyAs(withKeys: false),
            .separator(),
            item("New Folder", #selector(Browser.newFolder)),
            item("Add to Sidebar", #selector(Browser.toggleFavourite)),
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

/// The context menu asks its own window: while another app is in front, as a terminal is, AppKit finds no window to ask, and a right-click works all the same.
extension BrowserWindowController: NSMenuDelegate {
    func menuNeedsUpdate(_ menu: NSMenu) {
        for item in menu.items where item.tag == MainMenu.isOptional {
            item.target = self
            item.isHidden = obstacle(to: item.action) != nil
        }
    }
}
