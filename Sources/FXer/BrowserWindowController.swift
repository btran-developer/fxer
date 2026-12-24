import AppKit
import FXCore
import Quartz

/// One tab: sidebar, list and toolbar, plus every action that works on them.
///
/// Actions live here, and not in the list, so that the menus keep working when the sidebar has the focus.
final class BrowserWindowController: NSWindowController, NSWindowDelegate, NSToolbarDelegate, NSMenuItemValidation, NSToolbarItemValidation {
    let model: BrowserModel
    let list: FileListViewController
    let sidebar = SidebarViewController()
    private var sheet: PathSheet?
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
        sidebar.onDrop = { [weak self] request, place in
            self?.run(request) { [weak self] outcome in
                // The result is out of sight, so say where it went.
                let count = outcome.results.count
                guard count > 0, outcome.failures.isEmpty else { return }
                let verb = if case .move = request { "Moved" } else { "Copied" }
                self?.list.pathBar.flash("\(verb) \(count == 1 ? PathTools.name(of: outcome.results[0]) : "\(count) items") to \(place)")
            }
        }
        list.pathBar.onPick = { [weak self] in self?.go(to: $0) }
        list.table.onOpen = { [weak self] in self?.openSelection(nil) }
        list.table.onQuickLook = { [weak self] in self?.toggleQuickLook(nil) }
        list.table.onRename = { [weak self] in self?.renameSelection(nil) }
        list.table.onCancel = {
            defer { FileClipboard.shared.endCut() }
            return FileClipboard.shared.isCut
        }
        list.table.menu = MainMenu.context()
        list.onDrop = { [weak self] in self?.run($0) }
        list.onRenamed = { [weak self] item, name in self?.run(.rename(item.path, to: name)) }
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
        Settings.lastFolder = model.path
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
        ask("Go to Folder", placeholder: "~/dev, ../other or a pasted path", button: "Go") { [weak self] text in
            guard let self, let path = PathTools.parse(text, relativeTo: model.path) else { return "" }
            guard let destination = await Self.find(path) else { return "Nothing at \(path)" }
            switch destination {
            case .folder(let path): model.open(path)
            case .item(let folder, let name): model.open(folder, selecting: [name])
            }
            return nil
        }
    }

    private enum Destination: Sendable {
        case folder(String)
        case item(folder: String, name: String)
    }

    @concurrent private static func find(_ path: String) async -> Destination? {
        if PathTools.isFolder(path) { return .folder(path) }
        var info = stat()
        guard lstat(path, &info) == 0, let parent = PathTools.parent(of: path) else { return nil }
        return .item(folder: parent, name: PathTools.name(of: path))
    }

    private func ask(_ title: String, placeholder: String, button: String, onSubmit: @escaping (String) async -> String?) {
        guard let window else { return }
        sheet = PathSheet(title: title, placeholder: placeholder, button: button, onSubmit: onSubmit)
        sheet?.show(on: window)
    }

    // MARK: Changing files

    /// Runs in the background and selects what comes out, if it landed in the folder on show.
    private func run(_ request: Request, done: ((FileOperations.Outcome) -> Void)? = nil) {
        OperationCenter.shared.run(request, in: window) { [weak self] outcome in
            self?.model.refresh(selecting: outcome.results)
            done?(outcome)
        }
    }

    private var selectedPaths: [String] { list.selectedItems.map(\.path) }

    @objc func newFolder(_ sender: Any?) {
        run(.newFolder(in: model.path)) { [weak self] outcome in
            // Straight to naming it, as in Finder.
            if let made = outcome.results.first { self?.list.renameOnceShown(PathTools.name(of: made)) }
        }
    }

    @objc func newItemByPath(_ sender: Any?) {
        let folder = model.path
        ask("New File or Folder", placeholder: "src/utils/date.ts, or src/utils/ for folders", button: "Create") { [weak self] text in
            await withCheckedContinuation { continuation in
                let center = OperationCenter.shared
                center.run(.create(text, in: folder), in: nil, reportsFailures: false) { outcome in
                    self?.model.refresh(selecting: outcome.results)
                    if outcome.failures.isEmpty { self?.list.pathBar.flash("Created") }
                    continuation.resume(returning: outcome.failures.first?.error.message)
                }
            }
        }
    }

    @objc func renameSelection(_ sender: Any?) { list.beginRename() }
    @objc func duplicateSelection(_ sender: Any?) { run(.duplicate(selectedPaths)) }
    @objc func trashSelection(_ sender: Any?) { run(.trash(selectedPaths)) }

    // These three share their names with the text actions, so one menu item serves both.
    @objc func copy(_ sender: Any?) { FileClipboard.shared.put(selectedPaths, cut: false) }
    @objc func cut(_ sender: Any?) { FileClipboard.shared.put(selectedPaths, cut: true) }
    @objc func paste(_ sender: Any?) { paste(moving: FileClipboard.shared.isCut) }
    @objc func pasteMoving(_ sender: Any?) { paste(moving: true) }

    private func paste(moving: Bool) {
        let clipboard = FileClipboard.shared, paths = clipboard.paths
        guard !paths.isEmpty else { return }
        run(moving ? .move(paths, to: model.path) : .copy(paths, to: model.path)) { outcome in
            // Whatever did not move stays where it was, no longer cut.
            if moving, !outcome.wasCancelled { clipboard.endCut() }
        }
    }

    @objc func undoLast(_ sender: Any?) {
        if let editor = textEditor { editor.undoManager?.undo() } else { OperationCenter.shared.undo(in: window) }
    }

    @objc func redoLast(_ sender: Any?) {
        if let editor = textEditor { editor.undoManager?.redo() } else { OperationCenter.shared.redo(in: window) }
    }

    private var textEditor: NSTextView? { NSApp.keyWindow?.firstResponder as? NSTextView }

    @objc func copyPath(_ sender: Any?) {
        let paths = list.selectedItems.isEmpty ? [model.path] : list.selectedItems.map(\.path)
        FileClipboard.shared.put(text: paths.joined(separator: "\n"))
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
        if item.action == #selector(undoLast) || item.action == #selector(redoLast) { return validateUndo(item) }
        return canPerform(item.action)
    }

    func validateToolbarItem(_ item: NSToolbarItem) -> Bool { canPerform(item.action) }

    private func validateUndo(_ item: NSMenuItem) -> Bool {
        let isUndo = item.action == #selector(undoLast), verb = isUndo ? "Undo" : "Redo"
        item.title = verb
        if let manager = textEditor?.undoManager { return isUndo ? manager.canUndo : manager.canRedo }
        let center = OperationCenter.shared
        guard let next = isUndo ? center.ledger.undo.last : center.ledger.redo.last else { return false }
        item.title = "\(verb) \(next.name)"
        return !center.isReverting && window?.attachedSheet == nil
    }

    private func canPerform(_ action: Selector?) -> Bool {
        // While typing, in a sheet or a name, keys such as Cmd-Up and Cmd-Delete belong to the text.
        guard window?.attachedSheet == nil, textEditor == nil else { return false }
        return switch action {
        case #selector(goBack): model.history.canGoBack
        case #selector(goForward): model.history.canGoForward
        case #selector(goUp): model.parentPath != nil
        case #selector(openSelection), #selector(toggleQuickLook): !list.selectedItems.isEmpty
        // With the keyboard in the sidebar, Cmd-Delete must not hit files the user isn't looking at.
        case #selector(duplicateSelection), #selector(trashSelection), #selector(copy(_:)), #selector(cut(_:)):
            window?.firstResponder === list.table && !list.selectedItems.isEmpty
        case #selector(renameSelection): window?.firstResponder === list.table && list.selectedItems.count == 1
        case #selector(paste(_:)), #selector(pasteMoving): model.phase == .ready && FileClipboard.shared.hasFiles
        case #selector(newFolder), #selector(newItemByPath): model.phase == .ready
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

    func windowDidResize(_ notification: Notification) { rememberFrame() }
    func windowDidMove(_ notification: Notification) { rememberFrame() }

    private func rememberFrame() {
        if let window, window.isVisible, !window.styleMask.contains(.fullScreen) { Settings.windowFrame = window.frame }
    }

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
