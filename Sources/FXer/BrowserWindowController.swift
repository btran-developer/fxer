import AppKit
import FXCore
import Quartz

/// One tab: sidebar, list and toolbar, plus every action that works on them.
///
/// Actions live here, and not in the list, so that the menus keep working when the sidebar has the focus.
final class BrowserWindowController: NSWindowController, NSWindowDelegate, NSToolbarDelegate, NSMenuItemValidation, NSToolbarItemValidation {
    let model: BrowserModel
    let list: FileListViewController
    /// The self-test swaps in its own, to leave the user's clipboard alone.
    static var pasteboard = NSPasteboard.general

    private let sidebar = SidebarViewController()
    private var goSheet: GoToPathSheet?
    private var previewed: [FileItem] = []

    init(path: String) {
        model = BrowserModel(path: path)
        list = FileListViewController(model: model)

        let split = NSSplitViewController()
        let side = NSSplitViewItem(sidebarWithViewController: sidebar)
        side.minimumThickness = 184
        side.maximumThickness = 320
        split.addSplitViewItem(side)
        let content = NSSplitViewItem(viewController: list)
        content.minimumThickness = 380
        split.addSplitViewItem(content)

        let window = NSWindow(contentViewController: split)
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        window.setContentSize(NSSize(width: 980, height: 600))
        window.minSize = NSSize(width: 580, height: 320)
        window.tabbingMode = .preferred
        window.tabbingIdentifier = "browser"
        window.isRestorable = false
        super.init(window: window)

        window.delegate = self
        let toolbar = NSToolbar(identifier: "browser")
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        window.toolbar = toolbar
        window.toolbarStyle = .unified
        window.initialFirstResponder = list.table

        sidebar.onPick = { [weak self] in self?.go(to: $0) }
        list.pathBar.onPick = { [weak self] in self?.go(to: $0) }
        list.table.onOpen = { [weak self] in self?.openSelection(nil) }
        list.table.onQuickLook = { [weak self] in self?.toggleQuickLook(nil) }
        list.table.menu = MainMenu.context()
        list.onShowHidden = { NSApp.sendAction(#selector(AppDelegate.toggleHiddenFiles), to: nil, from: nil) }
        list.onLocationChange = { [weak self] in self?.locationDidChange() }
        list.onSelectionChange = { [weak self] in self?.selectionDidChange() }
        model.start()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    private func locationDidChange() {
        window?.title = model.path == "/" ? "Top of the Disk" : PathTools.name(of: model.path)
        sidebar.highlight(model.path)
        window?.toolbar?.validateVisibleItems()
    }

    private func go(to path: String) {
        model.open(path)
        window?.makeFirstResponder(list.table)
    }

    // MARK: Actions

    @objc func openSelection(_ sender: Any?) {
        let items = list.selectedItems
        if items.count == 1, items[0].isFolder { return go(to: items[0].path) }
        // Several folders cannot all open in place, so each gets a tab.
        for item in items {
            if item.isFolder { AppDelegate.shared.openTab(at: item.path, beside: window) } else { openFile(item) }
        }
    }

    private func openFile(_ item: FileItem) {
        if item.isBrokenLink { return report("“\(item.name)” points to something that is not there.", detail: item.linkTarget ?? "") }
        Task {
            // A Finder alias to a folder should open here, not in Finder.
            if let folder = await Self.folderBehindAlias(item.url) { return go(to: folder) }
            do {
                _ = try await NSWorkspace.shared.open(item.url, configuration: NSWorkspace.OpenConfiguration())
            } catch {
                report("“\(item.name)” could not be opened.", detail: error.localizedDescription)
            }
        }
    }

    @concurrent private static func folderBehindAlias(_ url: URL) async -> String? {
        guard (try? url.resourceValues(forKeys: [.isAliasFileKey, .isSymbolicLinkKey])).map({ $0.isAliasFile == true && $0.isSymbolicLink != true }) == true,
              let target = try? URL(resolvingAliasFileAt: url, options: .withoutUI) else { return nil }
        let path = target.path(percentEncoded: false)
        return PathTools.isFolder(path) ? PathTools.normalize(path) : nil
    }

    private func report(_ text: String, detail: String) {
        guard let window else { return }
        let alert = NSAlert()
        alert.messageText = text
        alert.informativeText = detail
        alert.beginSheetModal(for: window)
    }

    @objc func goBack(_ sender: Any?) { model.goBack() }
    @objc func goForward(_ sender: Any?) { model.goForward() }
    @objc func goUp(_ sender: Any?) { model.goUp() }
    @objc func refreshFolder(_ sender: Any?) { model.refresh() }

    /// The menu item carries the path.
    @objc func goToPlace(_ sender: NSMenuItem) {
        if let path = sender.representedObject as? String { go(to: path) }
    }

    @objc func goToFolder(_ sender: Any?) {
        guard let window else { return }
        goSheet = GoToPathSheet(folder: model.path) { [weak self] destination in
            guard let self else { return }
            switch destination {
            case .folder(let path): model.open(path)
            case .item(let folder, let name): model.open(folder, selecting: [name])
            }
            window.makeFirstResponder(list.table)
        }
        goSheet?.show(on: window)
    }

    @objc func copyPath(_ sender: Any?) {
        let paths = list.selectedItems.isEmpty ? [model.path] : list.selectedItems.map(\.path)
        Self.pasteboard.clearContents()
        Self.pasteboard.setString(paths.joined(separator: "\n"), forType: .string)
        list.pathBar.flash(paths.count == 1 ? "Path copied" : "\(paths.count) paths copied")
    }

    @objc func sortByColumn(_ sender: NSMenuItem) {
        if let raw = sender.representedObject as? String, let column = ItemOrder.Column(rawValue: raw) { list.sort(by: column) }
    }

    /// Sent by the tab bar's + button.
    override func newWindowForTab(_ sender: Any?) { AppDelegate.shared.openTab(at: model.path, beside: window) }

    // MARK: Validation

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if item.action == #selector(sortByColumn) {
            item.state = item.representedObject as? String == model.order.column.rawValue ? .on : .off
        }
        return canPerform(item.action)
    }

    func validateToolbarItem(_ item: NSToolbarItem) -> Bool { canPerform(item.action) }

    private func canPerform(_ action: Selector?) -> Bool {
        // A sheet's text field needs its own keys, such as Cmd-Up.
        guard window?.attachedSheet == nil else { return false }
        return switch action {
        case #selector(goBack): model.history.canGoBack
        case #selector(goForward): model.history.canGoForward
        case #selector(goUp): model.parentPath != nil
        case #selector(openSelection), #selector(toggleQuickLook): !list.selectedItems.isEmpty
        default: true
        }
    }

    // MARK: Toolbar

    private enum Tool {
        static let back = NSToolbarItem.Identifier("back")
        static let forward = NSToolbarItem.Identifier("forward")
        static let up = NSToolbarItem.Identifier("up")
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [.toggleSidebar, .sidebarTrackingSeparator, Tool.back, Tool.forward, Tool.up]
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarDefaultItemIdentifiers(toolbar)
    }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier id: NSToolbarItem.Identifier, willBeInsertedIntoToolbar: Bool) -> NSToolbarItem? {
        switch id {
        case Tool.back: tool(id, "Back", "chevron.left", "⌘[", #selector(goBack))
        case Tool.forward: tool(id, "Forward", "chevron.right", "⌘]", #selector(goForward))
        case Tool.up: tool(id, "Enclosing Folder", "arrow.up", "⌘↑", #selector(goUp))
        default: nil
        }
    }

    private func tool(_ id: NSToolbarItem.Identifier, _ label: String, _ symbol: String, _ keys: String, _ action: Selector) -> NSToolbarItem {
        let item = NSToolbarItem(itemIdentifier: id)
        item.label = label
        item.toolTip = "\(label) (\(keys))"
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)
        item.isBordered = true
        item.isNavigational = true
        item.target = self
        item.action = action
        return item
    }

    // MARK: Window

    func windowWillClose(_ notification: Notification) { AppDelegate.shared.forget(self) }

    /// Finder users swipe or use the extra mouse buttons to go back.
    override func otherMouseDown(with event: NSEvent) {
        switch event.buttonNumber {
        case 3: model.goBack()
        case 4: model.goForward()
        default: super.otherMouseDown(with: event)
        }
    }

    // MARK: Quick Look

    @objc func toggleQuickLook(_ sender: Any?) {
        guard let panel = QLPreviewPanel.shared() else { return }
        if QLPreviewPanel.sharedPreviewPanelExists(), panel.isVisible {
            panel.orderOut(nil)
        } else if !list.selectedItems.isEmpty {
            previewed = list.selectedItems
            panel.makeKeyAndOrderFront(nil)
        }
    }

    private func selectionDidChange() {
        guard QLPreviewPanel.sharedPreviewPanelExists(), let panel = QLPreviewPanel.shared(),
              panel.isVisible, panel.dataSource === self else { return }
        previewed = list.selectedItems
        panel.reloadData()
    }

    // AppKit calls these on the main thread, but its headers do not say so.
    nonisolated override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool { true }

    nonisolated override func beginPreviewPanelControl(_ panel: QLPreviewPanel!) {
        MainActor.assumeIsolated {
            previewed = list.selectedItems
            QLPreviewPanel.shared().dataSource = self
            QLPreviewPanel.shared().delegate = self
        }
    }

    nonisolated override func endPreviewPanelControl(_ panel: QLPreviewPanel!) {
        MainActor.assumeIsolated {
            QLPreviewPanel.shared().dataSource = nil
            QLPreviewPanel.shared().delegate = nil
        }
    }
}

extension BrowserWindowController: @preconcurrency QLPreviewPanelDataSource, QLPreviewPanelDelegate {
    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int { previewed.count }

    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> (any QLPreviewItem)! {
        previewed[index].url as NSURL
    }

    /// Arrow keys keep moving through the list while the preview is open.
    nonisolated func previewPanel(_ panel: QLPreviewPanel!, handle event: NSEvent!) -> Bool {
        nonisolated(unsafe) let event = event!
        return MainActor.assumeIsolated {
            guard event.type == .keyDown, [125, 126].contains(event.keyCode) else { return false }
            list.table.keyDown(with: event)
            return true
        }
    }
}
