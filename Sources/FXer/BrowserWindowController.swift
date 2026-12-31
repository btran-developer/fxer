import AppKit
import FXCore
import Quartz

/// One tab: sidebar, list and toolbar, plus every action that works on them.
///
/// Actions live here, and not in the list, so that the menus keep working when the sidebar has the focus.
final class BrowserWindowController: NSWindowController, NSWindowDelegate, NSMenuItemValidation, NSToolbarItemValidation, SelectionSource {
    let model: BrowserModel
    let list: FileListViewController
    let sidebar = SidebarViewController()
    let palette = Palette()
    let worktreeList = WorktreeList(), branchList = BranchList(), menuCounts = MenuCounts()
    /// What a branch goes into unless somebody chose otherwise, as the list of branches found it.
    var usualTarget: String?
    private var sheet: PathSheet?
    private var previewed: [FileItem] = []
    let sidePreview = PreviewView()
    let sidePreviewItem: NSSplitViewItem
    private(set) lazy var previewWidth = PreviewWidth(sidePreviewItem, in: scene.sheet.split.splitView)
    private(set) lazy var sides = Sides(scene, preview: sidePreviewItem, width: previewWidth)
    let previewPanel = PreviewPanel()
    /// What was at the top of the code before the focused layout and right after, for somebody who only had a look.
    var focusPlace: (key: String?, before: TextPlace, after: TextPlace)?
    let scene: WindowScene
    private var tools: WindowToolbar?
    /// Until it is known whether a new folder is in a project.
    var naming: Task<Void, Never>?
    /// For Copy As.
    var gitHub = GitHubAnswer()

    init(path: String, style: FolderStyle = Settings.style, view: NavigationHistory.ViewState = .init()) {
        model = BrowserModel(path: path, view: view)
        list = FileListViewController(model: model, style: style)

        let holder = NSViewController()
        holder.view = sidePreview
        sidePreviewItem = NSSplitViewItem(viewController: holder)
        let content = NSSplitViewItem(viewController: list)
        content.minimumThickness = PreviewShare.leastForList
        sidePreviewItem.minimumThickness = PreviewShare.least
        sidePreviewItem.preferredThicknessFraction = 0.4
        sidePreviewItem.canCollapse = true
        sidePreviewItem.holdingPriority = .init(260)
        sidePreviewItem.isCollapsed = !Settings.showsPreview
        let sheet = SheetViewController([content, sidePreviewItem])
        scene = WindowScene(sidebar: sidebar, sheet: sheet)

        let window = BrowserWindow(contentViewController: scene)
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        window.setContentSize(NSSize(width: 980, height: 600))
        window.minSize = NSSize(width: 580, height: 320)
        window.tabbingMode = .preferred
        window.tabbingIdentifier = "browser"
        window.isRestorable = false
        window.collectionBehavior.insert(.fullScreenPrimary)
        super.init(window: window)

        window.edges.attach()
        window.delegate = self
        let tools = WindowToolbar(scene: scene, style: list.style, target: self, actions: .init(
            toggleSidebar: #selector(toggleSidebar), back: #selector(goBack), forward: #selector(goForward), up: #selector(goUp), pickView: #selector(viewPicked), search: #selector(showPalette)))
        self.tools = tools
        window.toolbar = tools.toolbar
        window.toolbarStyle = .unified
        // The sky goes on behind the toolbar, and the title is on it, in its own font.
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.backgroundColor = Theme.plainSky
        window.initialFirstResponder = list.keyboardView
        // Otherwise AppKit works out the Tab order anew for every row it makes, a third of the time a folder takes to show.
        window.autorecalculatesKeyViewLoop = false
        window.recalculateKeyViewLoop()

        sidebar.onOpenTab = { [weak self] in AppDelegate.shared.openTab(at: $0, beside: self?.window) }
        sidebar.onPick = { [weak self] in self?.go(to: $0) }
        sidebar.onEmptyTrash = { [weak self] in self?.emptyTrash(nil) }
        list.onEmptyTrash = { [weak self] in self?.emptyTrash(nil) }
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
        list.onTrashQuiet = { [weak self] in self?.trashGenerated(nil) }
        NotificationCenter.default.addObserver(self, selector: #selector(commentsDidChange), name: Comments.didChange, object: nil)
        list.isPreviewed = { [weak self] in self?.sidePreviewItem.isCollapsed == false }
        list.configure = { [weak self] table in
            table.onOpen = { self?.openSelection(nil) }
            table.onQuickLook = { self?.togglePreview(nil) }
            table.onRename = { self?.renameSelection(nil) }
            table.onCancel = {
                if self?.previewPanel.isVisible == true { self?.previewPanel.close(); return true }
                defer { FileClipboard.shared.endCut() }
                return FileClipboard.shared.isCut || self?.leaveFocus() == true || self?.list.endFilter() == true
            }
            table.menu = self.map(MainMenu.context(for:))
        }
        for view in [sidePreview, previewPanel.preview, list.columnPreview] { connect(view) }
        connectStorage()
        palette.onOpen = { [weak self] in self?.open($0, reveal: $1) }
        palette.onTopic = { ManualWindowController.show($0) }
        palette.onTab = { $0.makeKeyAndOrderFront(nil) }
        palette.onCommand = { [weak self] item in
            guard let action = item.action else { return }
            self?.window?.makeKey()
            NSApp.sendAction(action, to: item.target, from: item)
        }
        sides.onLeave = { [weak self] in if let self, ($0.window?.firstResponder as? NSView)?.isDescendant(of: $0) == true { self.window?.makeFirstResponder(list.keyboardView) } }
        sides.onChange = { [weak self] in self?.previewDidChange() }
        sides.onWantsPlaces = { [weak self] in self?.endFocus() }
        sidePreview.focus.onClick = { [weak self] in self?.toggleFocus(nil) }
        list.onProject = { [weak self] in
            self?.nameFolder()
            self?.changesDidChange()
        }
        scene.name.makeMenu = { [weak self] in self?.projectMenu() ?? NSMenu() }
        list.projectBar.onChanges = { [weak self] in self?.toggleChanges(nil) }
        list.projectBar.runMenu = { [weak self] in
            let menu = NSMenu()
            menu.items = MainMenu.runItems(for: self)
            return menu
        }
        list.onSettled = { [weak self] in
            guard let self else { return }
            switch model.phase {
            case .ready: if model.path != TrashPlace.path { Settings.habits.visit(model.path) }
            case .failed(.notFound): Settings.habits.forget(model.path)
            default: break
            }
        }
        list.onDrop = { [weak self] in self?.run($0) }
        list.onRenamed = { [weak self] item, name in self?.run(.rename(item.path, to: name)) }
        list.onShowHidden = { NSApp.sendAction(#selector(AppDelegate.toggleHiddenFiles), to: nil, from: nil) }
        list.onLocationChange = { [weak self] in self?.locationDidChange() }
        list.onWeather = { [weak self] in self?.scene.show($0) }
        list.onSelectionChange = { [weak self] in self?.selectionDidChange() }
        model.onRead = { [weak self] in
            guard let self else { return }
            updateInfo()
            // A selected file may have another name now.
            SelectionSharing.shared.change(in: self)
        }
        model.start()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    private func locationDidChange() {
        nameFolder()
        changesDidChange()
        sidebar.highlight(model.path)
        AppDelegate.shared.sessionDidChange()
        SelectionSharing.shared.change(in: self)
        findProject()
        window?.toolbar?.validateVisibleItems()
    }

    /// All of it, for a window that nobody sees yet.
    func layOut(in frame: NSRect) {
        window?.setFrame(frame, display: false)
        window?.layoutIfNeeded()
        tools?.settle()
        window?.layoutIfNeeded()
    }

    func go(to path: String) {
        model.open(path)
        window?.makeFirstResponder(list.keyboardView)
    }

    // MARK: Actions

    @objc func openSelection(_ sender: Any?) {
        if list.toggleQuietIfSelected() { return }
        let items = list.selectedItems
        if items.count == 1, items[0].isFolder { return go(to: items[0].path) }
        // Several folders cannot all open in place, so each gets a tab.
        for item in items {
            if item.isFolder { AppDelegate.shared.openTab(at: item.path, beside: window) } else { openFile(item) }
        }
    }

    private func openFile(_ item: FileItem) {
        if ArchiveFormat.looksLikeOne(item.name), !item.isBrokenLink {
            if TrashPlace.contains(item.path) { return report("“\(item.name)” is in the Trash.", detail: "Move it out to extract it. What it holds would only land in the Trash, too.") }
            // Beside the archive, and in view. From ⌘K that can be another folder.
            if let folder = PathTools.parent(of: item.path), folder != model.path || list.showsStorage { reveal(item.path, in: folder) }
            return run(.extract([item.path]))
        }
        if item.isBrokenLink { return report("“\(item.name)” points to something that is not there.", detail: item.linkTarget ?? "") }
        Task {
            // A Finder alias to a folder should open here, not in Finder.
            if let folder = await Self.folderBehindAlias(item.url) { return go(to: folder) }
            #if DEBUG || FXER_TOOLS
            guard SelfTest.mayOpen(item.path) else { return }
            #endif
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

    func report(_ text: String, detail: String) {
        if let scripted = OperationCenter.shared.scriptedReport { return scripted(text + "\n" + detail) }
        guard let window else { return }
        let alert = NSAlert()
        alert.messageText = text
        alert.informativeText = detail
        alert.beginSheetModal(for: window)
    }

    @objc func goBack(_ sender: Any?) { model.goBack() }
    @objc func goForward(_ sender: Any?) { model.goForward() }
    @objc func goUp(_ sender: Any?) { model.goUp() }
    @objc func refreshFolder(_ sender: Any?) { list.countAgain(); model.refresh() }

    /// The menu item carries the path.
    @objc func goToPlace(_ sender: NSMenuItem) {
        if let path = sender.representedObject as? String { go(to: path) }
    }

    // MARK: Palette and filter

    @objc func showPalette(_ sender: Any?) {
        if palette.isVisible { return palette.close() }
        guard let window, !palette.wasClosed(by: NSApp.currentEvent) else { return }
        // Commands are about the files, so the list gets the keyboard back from the filter first.
        if isInFilter { window.makeFirstResponder(list.keyboardView) }
        findProject()
        MainMenu.fillRun(for: self)
        palette.show(on: window, folder: model.path, root: projectRoot ?? model.path, commands: paletteCommands(), tabs: AppDelegate.shared.openTabs(besides: window))
        checkGitHub { [weak self] in
            guard let self, palette.isVisible else { return }
            palette.update(obstacle: copyingObstacle(to: #selector(copyGitHubLink)), to: #selector(copyGitHubLink))
        }
    }

    /// What works on files first, and what can run now before what can't. The app's own menu is last.
    private func paletteCommands() -> [MenuCommands.Command] {
        let all = MenuCommands.all(for: self).filter { $0.item.tag != MainMenu.isPalette }
        let first = all.first?.menu
        let sorted = all.filter { $0.menu != first } + all.filter { $0.menu == first }
        return sorted.filter { $0.obstacle == nil } + sorted.filter { $0.obstacle != nil }
    }

    private func open(_ place: PaletteSearch.Place, reveal: Bool) {
        let location = place.location
        window?.makeFirstResponder(list.keyboardView)
        if reveal, let parent = PathTools.parent(of: location.path) { return self.reveal(location.path, in: parent) }
        if place.isFolder { return go(to: location.path) }
        if location.line != nil, let editor = Launcher.shared.preferred(.editor) {
            if !editor.known.opensAtLine { list.pathBar.flash("\(editor.known.name) can’t open at a line") }
            return launch([location], in: editor)
        }
        Task {
            guard let item = await Task.detached(operation: { FolderReader.item(at: location.path) }).value else {
                return report("“\(PathTools.name(of: location.path))” is no longer there.", detail: location.path)
            }
            openFile(item)
        }
    }

    func reveal(_ path: String, in folder: String) {
        leaveStorage()
        let name = PathTools.name(of: path)
        model.open(folder, selecting: [name])
        window?.makeFirstResponder(list.keyboardView)
        if name.hasPrefix("."), !Settings.showsHidden { list.pathBar.flash("It is hidden: ⇧⌘. shows it") }
    }

    @objc func revealSelection(_ sender: Any?) {
        if let item = list.selectedItems.first, let parent = PathTools.parent(of: item.path) { reveal(item.path, in: parent) }
    }

    @objc func showFilter(_ sender: Any?) { list.beginFilter() }

    private var isEditingName: Bool { textEditor != nil && !isInFilter }
    private var isInFilter: Bool { list.filterBar.field.currentEditor() != nil }

    // MARK: Project

    private var project: (folder: String, root: String?)?
    var projectRoot: String? { project?.folder == model.path ? project?.root : nil }

    private func findProject() {
        let folder = model.path
        guard project?.folder != folder else { return }
        Task {
            let root = await Task.detached { Project.root(of: folder) }.value
            if folder == model.path { project = (folder, root) }
        }
    }

    @objc func goToProject(_ sender: Any?) {
        guard let root = model.project?.root else { return }
        if model.path == root { _ = model.changes.map { _ in model.endChanges() } } else { go(to: root) }
    }

    @objc func toggleChanges(_ sender: Any?) {
        if model.changes != nil { model.endChanges() } else { model.showUsualChanges() }
        window?.makeFirstResponder(list.keyboardView)
    }

    /// The item carries the command, which its title shows in full.
    @objc func runCommand(_ sender: NSMenuItem) {
        guard let command = sender.representedObject as? RunCommand, let app = Launcher.shared.preferred(.terminal) else { return }
        Task {
            switch await Launcher.shared.run(command, in: app) {
            case .started: list.pathBar.flash("Started in \(app.known.name)")
            case .failed(let problem): report("\(app.known.name) could not be opened.", detail: problem)
            case .copyInstead:
                FileClipboard.shared.put(text: command.line)
                list.pathBar.flash("Command copied. Paste it in \(app.known.name)")
                launch([FileLocation(path: command.folder)], in: app)
            }
        }
    }

    @objc func showRunMenu(_ sender: Any?) { list.projectBar.run.performClick(nil) }

    // MARK: Sidebar

    /// The one selected folder, or the one on show.
    var favourite: String? {
        let selected = list.selectedItems
        return selected.isEmpty ? model.path : selected.count == 1 && selected[0].isFolder ? selected[0].path : nil
    }

    @objc func toggleFavourite(_ sender: Any?) {
        guard let path = favourite else { return }
        let name = Places.place(path).name, isThere = Places.paths.contains(path)
        if isThere { Places.remove(path) } else { Places.add([path]) }
        list.pathBar.flash(isThere ? "“\(name)” removed from the sidebar" : "“\(name)” added to the sidebar")
    }

    /// Offers all generated folders on show, with their sizes, before anything moves.
    @objc func trashGenerated(_ sender: Any?) {
        let folders = model.quiet
        guard !folders.isEmpty, let window else { return }
        let project = model.project
        Task {
            // Asked afresh: this is no place for an old answer.
            let tracked: Int? = await withCheckedContinuation { continuation in
                let root = project?.root ?? "", isRepository = project?.isRepository == true
                let paths = folders.compactMap { PathFormats.relative($0.path, to: root) }
                DispatchQueue.global(qos: .userInitiated).async { continuation.resume(returning: isRepository ? GitStatus.trackedFiles(under: paths, in: root) : 0) }
            }
            let lines = folders.map { folder in
                let size = QuietSizes.shared.size(of: folder.path)
                return "\(SmallFile.displayable(folder.name)):  " + (size.map { $0.bytes.formatted(.byteCount(style: .file)) + ($0.isFinal ? "" : " or more") } ?? "size not known yet")
            }
            var warning = ""
            if tracked == nil { warning = "\n\nGit could not be asked whether any of these files are tracked." }
            if let tracked, tracked > 0 { warning = "\n\nCareful: git tracks \(tracked == 1 ? "1 file" : "\(tracked.formatted()) files") in there. Git will list them as deleted." }
            let text = lines.joined(separator: "\n") + "\n\nInstalling or building makes them again. Undo brings them back." + warning
            if let scriptedTrash {
                if scriptedTrash(text) { run(.trash(folders.map(\.path))) }
                return
            }
            let alert = NSAlert()
            alert.messageText = folders.count == 1 ? "Move 1 generated folder to the Trash?" : "Move \(folders.count) generated folders to the Trash?"
            alert.informativeText = text
            alert.addButton(withTitle: "Move to Trash")
            alert.addButton(withTitle: "Cancel")
            if await alert.beginSheetModal(for: window) == .alertFirstButtonReturn { run(.trash(folders.map(\.path))) }
        }
    }

    /// Answers for a person in the self-test.
    var scriptedTrash: ((String) -> Bool)?
    /// Instead of the Mac's own setting.
    var scriptedScreenshots: String?

    /// How this tab looks, to open it again.
    var saved: SavedSession.Tab {
        let view = model.phase == .ready ? list.currentViewState() : model.history.current.view
        // Changes and filters show other rows.
        let isPlain = model.changes == nil && !model.isFiltering
        return .init(path: model.path, style: list.style, selection: isPlain ? view.selection.sorted() : [], scroll: isPlain ? view.scrollOffset : nil)
    }

    /// Asked for by another app or the `fxer` command.
    func show(_ folder: String, selecting names: Set<String>) {
        if names.isEmpty { return go(to: folder) }
        leaveStorage()
        model.open(folder, selecting: names)
        window?.makeFirstResponder(list.keyboardView)
        if !Settings.showsHidden, names.contains(where: { $0.hasPrefix(".") && !QuietFolders.isUsefulHidden($0) }) { list.pathBar.flash("It is hidden: ⇧⌘. shows it") }
    }

    // MARK: Selection

    /// What is selected, or else the folder on show.
    var subjects: [FileItem] {
        let selected = list.selectedItems
        return selected.isEmpty ? [FileItem(path: model.path, name: PathTools.name(of: model.path), isFolder: true)] : selected.eachOnce
    }

    /// For `fxer selection`.
    var sharedSelection: SharedSelection.Content { .init(folder: model.path, paths: here(list.selectedItems).eachOnce.map(\.path)) }
    /// Without what only a branch has: at its path there is another version, or nothing.
    private func here(_ items: [FileItem]) -> [FileItem] { items.filter { !$0.isAway } }

    // MARK: Trash

    @objc func emptyTrash(_ sender: Any?) {
        guard let window else { return }
        Task { await TrashPlace.empty(in: window) { [weak self] in self?.list.pathBar.flash($0, isGood: $1) } }
    }

    private func ask(_ title: String, placeholder: String, button: String, onSubmit: @escaping (String) async -> String?) {
        guard let window else { return }
        sheet = PathSheet(title: title, placeholder: placeholder, button: button, onSubmit: onSubmit)
        sheet?.show(on: window)
    }

    // MARK: Changing files

    /// Runs in the background and selects what comes out, if it landed in the folder on show.
    func run(_ request: Request, done: ((FileOperations.Outcome) -> Void)? = nil) {
        guard let request = TrashPlace.proper(request) else { return NSSound.beep() }
        let begin = ContinuousClock.now
        OperationCenter.shared.run(request, in: window) { [weak self] outcome in
            self?.model.refresh(selecting: outcome.results)
            // Quick ones are seen in the list. After a longer one, a word that it is done.
            if ContinuousClock.now - begin > .seconds(1), outcome.failures.isEmpty, !outcome.wasCancelled { self?.list.pathBar.flash("\(outcome.record.name) finished", isGood: true) }
            done?(outcome)
        }
    }

    private var selectedPaths: [String] { list.selectedItems.eachOnce.map(\.path) }

    @objc func newFolder(_ sender: Any?) {
        // It would hide the new folder.
        _ = list.endFilter()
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
    @objc func compressSelection(_ sender: Any?) { run(.compress(selectedPaths)) }
    @objc func extractSelection(_ sender: Any?) { run(.extract(selectedPaths)) }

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
        if let editor = textEditor { editor.undoManager?.undo() } else if Places.undoTitle != nil { Places.undo() } else { OperationCenter.shared.undo(in: window) }
    }

    @objc func redoLast(_ sender: Any?) {
        if let editor = textEditor { editor.undoManager?.redo() } else if Places.redoTitle != nil { Places.redo() } else { OperationCenter.shared.redo(in: window) }
    }

    /// Not the preview's text, which can only be read.
    private var textEditor: NSTextView? { (NSApp.keyWindow?.firstResponder as? NSTextView).flatMap { $0.isEditable || $0.isFieldEditor ? $0 : nil } }

    @objc func showAsIcons(_ sender: Any?) { setStyle(.icons) }
    @objc func showAsList(_ sender: Any?) { setStyle(.list) }
    @objc func showAsColumns(_ sender: Any?) { setStyle(.columns) }
    /// Asked by its own button, and by the menu and ⌘K when nothing in the window has the keyboard.
    @objc func toggleSidebar(_ sender: Any?) { scene.places.toggleSidebar(sender) }
    @objc private func viewPicked(_ sender: ViewButton) { setStyle(sender.style) }
    @objc func enlargeIcons(_ sender: Any?) { if let size = IconLayout.size(after: Settings.iconSize, larger: true) { Settings.iconSize = size } }
    @objc func shrinkIcons(_ sender: Any?) { if let size = IconLayout.size(after: Settings.iconSize, larger: false) { Settings.iconSize = size } }

    func setStyle(_ wanted: FolderStyle) {
        list.setStyle(wanted)
        tools?.show(wanted)
        if !isInFilter { window?.makeFirstResponder(list.keyboardView) }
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
        let reason = obstacle(to: item.action)
        switch item.action {
        case #selector(showAsIcons): item.state = list.style == .icons ? .on : .off
        case #selector(showAsList): item.state = list.style == .list ? .on : .off
        case #selector(showAsColumns): item.state = list.style == .columns ? .on : .off
        case #selector(showAsStorage): item.state = list.style == .storage ? .on : .off
        case #selector(copyGitHubLink), #selector(copyProjectPath): item.subtitle = reason ?? ""
        case #selector(compressSelection):
            let selected = selectedPaths
            item.title = selected.count > 1 ? "Compress \(selected.count) Items" : "Compress"
        case #selector(toggleChanges): item.title = model.changes != nil ? "Back to the Folder" : "Show Changes"
        case #selector(toggleLooked): item.title = model.changes?.scope == .sinceLooked ? "Back to the Folder" : "To Review"
        case #selector(toggleAnswers): item.title = model.changes?.scope == .answers ? "Back to the Folder" : "Answers"
        case #selector(getInfo): item.title = InfoPanel.isOpen ? "Hide Info" : "Get Info"
        case #selector(toggleSidePreview): item.title = sidePreviewItem.isCollapsed ? "Show Preview Beside the List" : "Hide Preview Beside the List"
        case #selector(toggleFocus): item.state = sides.isFocused ? .on : .off
        case #selector(toggleFavourite): item.title = favourite.map(Places.paths.contains) == true ? "Remove from Sidebar" : "Add to Sidebar"
        case #selector(openInEditor): item.title = "Open in \(Launcher.shared.preferred(.editor)?.known.name ?? "Editor")"
        case #selector(openAgent): item.title = "Open \(Agents.shared.preferred?.agent.name ?? "Agent") Here"
        case #selector(openInAgent): item.state = item.representedObject as? String == Agents.shared.preferred?.agent.name ? .on : .off
        case #selector(openInTerminal): item.title = "Open in \(Launcher.shared.preferred(.terminal)?.known.name ?? "Terminal")"
        default: break
        }
        return reason == nil
    }

    func validateToolbarItem(_ item: NSToolbarItem) -> Bool { obstacle(to: item.action) == nil }

    private func validateUndo(_ item: NSMenuItem) -> Bool {
        let isUndo = item.action == #selector(undoLast), verb = isUndo ? "Undo" : "Redo"
        item.title = verb
        if let manager = textEditor?.undoManager { return isUndo ? manager.canUndo : manager.canRedo }
        if let title = isUndo ? Places.undoTitle : Places.redoTitle { item.title = "\(verb) \(title)"; return obstacle(to: item.action) == nil }
        let center = OperationCenter.shared
        guard let next = isUndo ? center.ledger.undo.last : center.ledger.redo.last else { return false }
        // It asks first when that was before FXer was last quit.
        item.title = "\(verb) \(next.name)" + (next.isEarlier ? "…" : "")
        return obstacle(to: item.action) == nil
    }

    /// These make sense while typing in the filter, where the files are still in view.
    private static let whileFiltering: Set<Selector> = [
        #selector(showPalette), #selector(showFilter), #selector(openSelection), #selector(revealSelection), #selector(toggleQuickLook), #selector(togglePreview), #selector(toggleSidePreview), #selector(toggleFocus),
        #selector(showAsIcons), #selector(showAsList), #selector(showAsColumns), #selector(showAsStorage), #selector(viewPicked), #selector(enlargeIcons), #selector(shrinkIcons),
        #selector(toggleChanges), #selector(toggleLooked), #selector(keepTrack), #selector(stopKeepingTrack), #selector(markSeen), #selector(markAllSeen), #selector(takeBackSeen), #selector(putBack), #selector(discardLines), #selector(commentOnLines), #selector(commentOnFile), #selector(copyComments), #selector(toggleAnswers), #selector(settleComments), #selector(settleAllAnswered), #selector(reply), #selector(goToProject), #selector(runCommand), #selector(showRunMenu), #selector(showWorktrees), #selector(chooseBranch), #selector(chooseTarget), #selector(fetchReviewAgain), #selector(stopFetching), #selector(removeComments), #selector(toggleFavourite),
        #selector(goBack), #selector(goForward), #selector(openInEditor), #selector(openInTerminal), #selector(openInApp), #selector(openAgent), #selector(openInAgent), #selector(emptyTrash),
        #selector(showInFinder), #selector(copyPath), #selector(copyProjectPath), #selector(copyShellPath), #selector(copyName), #selector(copyMarkdown),
        #selector(copyGitHubLink), #selector(checkGitHubLink), #selector(copyScreenshotPath), #selector(copyAgentNote), #selector(sortByColumn), #selector(refreshFolder), #selector(goToPlace), #selector(getInfo),
    ]

    private static let onExistingFiles: Set<Selector> = [
        #selector(openSelection), #selector(toggleQuickLook), #selector(openInEditor), #selector(showInFinder), #selector(renameSelection),
        #selector(duplicateSelection), #selector(trashSelection), #selector(copy(_:)), #selector(cut(_:)),
        #selector(compressSelection), #selector(extractSelection), #selector(getInfo),
    ]

    /// Why an action can't run now, in words for the user, or nil when it can.
    func obstacle(to action: Selector?) -> String? {
        guard let action else { return nil }
        let center = OperationCenter.shared
        guard window?.attachedSheet == nil else { return "Finish the open question first" }
        if action == #selector(showPalette), palette.isVisible { return nil }
        // As the menu and the keys, at any time.
        if action == #selector(toggleSidebar) { return nil }
        if [#selector(showAsIcons), #selector(showAsList), #selector(showAsColumns), #selector(showAsStorage), #selector(viewPicked)].contains(action), !isEditingName { return nil }
        // In a name or another box, keys such as Cmd-Up and Cmd-Delete belong to the text.
        if textEditor != nil, !(isInFilter && window?.isKeyWindow == true && Self.whileFiltering.contains(action)) { return "Finish typing first" }
        if let reason = storageObstacle(to: action) ?? branchObstacle(to: action) { return reason }
        let selected = list.selectedItems
        let unreadable: String? = switch model.phase {
        case .ready: list.isPassing ? "Still opening a folder" : nil
        case .loading: "Still reading this folder"
        case .failed: "This folder can’t be read"
        }
        if Self.onExistingFiles.contains(action), selected.contains(where: \.isDeleted) { return "This file was deleted" }
        if model.changes != nil, [#selector(newFolder), #selector(newItemByPath), #selector(paste(_:)), #selector(pasteMoving)].contains(action) { return "Go back to the folder first" }
        if TrashPlace.contains(model.path) {
            if [#selector(newFolder), #selector(newItemByPath), #selector(paste(_:)), #selector(pasteMoving), #selector(duplicateSelection), #selector(compressSelection), #selector(extractSelection)].contains(action) { return "Not in the Trash" }
            if action == #selector(trashSelection) { return "Already in the Trash" }
        }
        switch action {
        case #selector(emptyTrash): return TrashPlace.obstacle
        case #selector(openInEditor), #selector(openInTerminal), #selector(openAgent), #selector(openInAgent), #selector(runCommand):
            return openingObstacle(to: action)
        case #selector(toggleChanges): return model.project == nil && model.kept == nil ? "Not in a project" : nil
        case #selector(toggleFocus): return model.changes == nil ? "Only in a list of changes (⌘G)" : nil
        case #selector(goToProject): return model.project == nil ? "Not in a project" : nil
        case #selector(enlargeIcons), #selector(shrinkIcons):
            guard list.showsIcons else { return "Only in the icon view (⌘1)" }
            let isLarger = action == #selector(enlargeIcons)
            return IconLayout.size(after: Settings.iconSize, larger: isLarger) == nil ? "They can’t be any \(isLarger ? "larger" : "smaller")" : nil
        case #selector(toggleLooked), #selector(toggleAnswers): return TrashPlace.contains(model.path) ? "Not in the Trash" : unreadable
        case #selector(keepTrack): return TrashPlace.contains(model.path) ? "Not in the Trash" : model.kept != nil ? "FXer tracks it already" : unreadable
        case #selector(stopKeepingTrack): return model.kept == nil ? "FXer doesn’t track this folder" : nil
        case #selector(markSeen), #selector(markAllSeen), #selector(putBack):
            return reviewObstacle(to: action)
        case #selector(commentOnFile), #selector(settleComments), #selector(settleAllAnswered), #selector(reply): return answerObstacle(to: action)
        case #selector(discardLines): return commentingPreview.discardObstacle
        case #selector(commentOnLines): return commentingPreview.canComment ? nil : answerObstacle(to: #selector(commentOnFile))
        case #selector(copyComments): return Comments.shared.of(model.commentsRoot).isEmpty ? "No comments here" : nil
        case #selector(takeBackSeen): return (model.kept?.look?.lastMarked ?? 0) == 0 ? "Nothing was kept yet" : nil
        case #selector(showRunMenu) where sides.isFocused: return "Leave the Focused Layout first (⌘E)"
        case #selector(showRunMenu): return model.project == nil ? "Not in a project" : model.project?.commands.isEmpty == true ? "This project has no commands" : nil
        case #selector(showWorktrees): return worktreeObstacle
        case #selector(toggleFavourite): return favourite == nil ? "Select one folder" : nil
        case #selector(trashGenerated): return model.quiet.isEmpty ? "No generated folders here" : nil
        case #selector(undoLast): return center.isReverting ? "Busy undoing" : center.ledger.undo.isEmpty && Places.undoTitle == nil ? "Nothing to undo" : nil
        case #selector(redoLast): return center.isReverting ? "Busy undoing" : center.ledger.redo.isEmpty && Places.redoTitle == nil ? "Nothing to redo" : nil
        case #selector(goBack): return model.history.canGoBack ? nil : "No earlier folder"
        case #selector(goForward): return model.history.canGoForward ? nil : "No later folder"
        case #selector(goUp): return model.parentPath != nil ? nil : "Already at the top"
        case #selector(openSelection), #selector(toggleQuickLook), #selector(togglePreview): return selected.isEmpty ? "Nothing selected" : nil
        case #selector(revealSelection):
            guard selected.count == 1 else { return selected.isEmpty ? "Nothing selected" : "Select one item" }
            return PathTools.parent(of: selected[0].path) == model.path && !model.isFiltering && model.changes == nil && !list.showsStorage ? "Already in its folder" : nil
        // With the keyboard in the sidebar, Cmd-Delete must not hit files the user isn't looking at.
        case #selector(duplicateSelection), #selector(trashSelection), #selector(copy(_:)), #selector(cut(_:)), #selector(compressSelection):
            return selected.isEmpty ? "Nothing selected" : list.hasKeyboard ? nil : "Click the file list first"
        case #selector(extractSelection):
            guard !selected.isEmpty else { return "Nothing selected" }
            guard selected.allSatisfy({ !$0.isFolder && ArchiveFormat.looksLikeOne($0.name) }) else { return selected.count == 1 ? "This is not an archive" : "Not all of these are archives" }
            return list.hasKeyboard ? nil : "Click the file list first"
        case #selector(renameSelection):
            guard selected.count == 1 else { return selected.isEmpty ? "Nothing selected" : "Select one item" }
            if selected[0].change?.answer != nil { return "Not from a comment" }
            return list.hasKeyboard ? nil : "Click the file list first"
        case #selector(paste(_:)), #selector(pasteMoving):
            return unreadable ?? (FileClipboard.shared.hasFiles ? nil : "No files on the clipboard")
        case #selector(newFolder), #selector(newItemByPath): return unreadable
        // May come first: it applies as soon as the rows are there.
        case #selector(showFilter): return model.phase == .loading ? nil : unreadable
        case #selector(copyProjectPath), #selector(copyGitHubLink): return copyingObstacle(to: action)
        default: return nil
        }
    }

    // MARK: Window

    // In full screen the toolbar is a window of its own, which `FullScreenSky` finds as soon as it is made, before anybody sees it.
    // So the title bar stays see-through all the time. Switching that back and forth was a blink, and in a new tab AppKit kept the plain one.
    func windowDidEnterFullScreen(_ notification: Notification) {
        scene.followToolbar()
        // Should it ever not be found, plain is better than black.
        if scene.fullScreen.strip == nil { window?.titlebarAppearsTransparent = false }
    }
    func windowWillExitFullScreen(_ notification: Notification) { window?.titlebarAppearsTransparent = true }
    func windowDidExitFullScreen(_ notification: Notification) { scene.followToolbar() }
    func windowDidFailToEnterFullScreen(_ window: NSWindow) { scene.followToolbar() }

    func windowDidResize(_ notification: Notification) { sides.fit(); rememberFrame() }
    func windowDidMove(_ notification: Notification) { rememberFrame() }

    private func rememberFrame() {
        if let window, window.isVisible, !window.styleMask.contains(.fullScreen) { Settings.windowFrame = window.frame }
    }

    func windowWillClose(_ notification: Notification) {
        palette.close()
        worktreeList.close()
        branchList.close()
        previewPanel.close()
        sidePreview.stop()
        list.stop()
        model.stop()
        AppDelegate.shared.forget(self)
        TabNaming.lookAgain()
    }

    /// Finder users swipe or use the extra mouse buttons to go back.
    override func otherMouseDown(with event: NSEvent) {
        switch event.buttonNumber {
        case 3: model.goBack()
        case 4: model.goForward()
        default: super.otherMouseDown(with: event)
        }
    }

    /// Another tab came to the front.
    func windowDidResignMain(_ notification: Notification) { previewPanel.close() }
    func windowDidBecomeMain(_ notification: Notification) {
        SelectionSharing.shared.follow(self)
        TabNaming.lookAgain()
        guard InfoPanel.isOpen else { return }
        InfoPanel.shared.follows = self
        updateInfo()
    }

    // MARK: Get Info

    @objc func getInfo(_ sender: Any?) {
        if InfoPanel.isOpen { return InfoPanel.shared.close() }
        guard let window else { return }
        InfoPanel.shared.follows = self
        updateInfo()
        InfoPanel.shared.show(beside: window)
    }

    /// One panel for all windows, which follows the one in front.
    private func updateInfo() {
        guard let panel = InfoPanel.current, panel.follows === self else { return }
        panel.model.run = { [weak self] in self?.run($0) }
        panel.model.show(here(subjects), repository: model.project.flatMap { $0.isRepository ? $0.root : nil })
    }

    // MARK: Quick Look

    @objc func toggleQuickLook(_ sender: Any?) {
        guard let panel = QLPreviewPanel.shared() else { return }
        if QLPreviewPanel.sharedPreviewPanelExists(), panel.isVisible {
            panel.orderOut(nil)
        } else if !list.selectedItems.isEmpty {
            previewed = here(list.selectedItems)
            panel.makeKeyAndOrderFront(nil)
        }
    }

    private func selectionDidChange() {
        updatePreviews()
        updateInfo()
        SelectionSharing.shared.change(in: self)
        guard QLPreviewPanel.sharedPreviewPanelExists(), let panel = QLPreviewPanel.shared(),
              panel.isVisible, panel.dataSource === self else { return }
        previewed = here(list.selectedItems)
        panel.reloadData()
    }

    // AppKit calls these on the main thread, but its headers do not say so.
    nonisolated override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool { true }

    nonisolated override func beginPreviewPanelControl(_ panel: QLPreviewPanel!) {
        MainActor.assumeIsolated {
            previewed = here(list.selectedItems)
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
            guard event.type == .keyDown, [123, 124, 125, 126].contains(event.keyCode), list.style == .icons || event.keyCode > 124 else { return false }
            list.keyboardView.keyDown(with: event)
            return true
        }
    }
}
