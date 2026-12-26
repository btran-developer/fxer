import AppKit
import FXCore

/// The project's name in the header with its menu, and the way to its other checkouts. The window's part of it; see `WorktreeList` for the long list.
extension BrowserWindowController: FolderTab {
    private var folderName: String { model.path == "/" ? "Top of the Disk" : model.path == TrashPlace.path ? "Trash" : PathTools.name(of: model.path) }

    var tab: TabNames.Tab {
        let project = projectOnShow
        return .init(title: folderName, path: model.path, repository: project == nil ? nil : model.repository?.shared, branch: project == nil ? nil : model.status?.branch)
    }

    /// The model still has the one of the folder before, until the new one is read.
    private var projectOnShow: ProjectInfo? { model.project.flatMap { PathFormats.relative(model.path, to: $0.root) == nil ? nil : $0 } }

    /// In the header and on the tab.
    func nameFolder() {
        naming?.cancel()
        TabNaming.name(window)
        let project = projectOnShow, path = model.path, steps = HeaderSteps(path, title: folderName, root: project?.root)
        // The name would jump aside when the project's comes before it. So the header waits for that, as the rows do.
        if project == nil, model.phase == .loading, scene.name.steps != nil {
            naming = Task {
                try? await Task.sleep(for: .milliseconds(200))
                if !Task.isCancelled { scene.name.show(steps, path: path, facts: []) }
            }
            return
        }
        let worktrees = model.repository?.worktrees.count ?? 0
        let facts = project.map { [
            $0.packagePath.map { "In \(SmallFile.displayable($0))" }, $0.checkout == .worktree ? "This folder is a worktree" : nil,
            worktrees > 1 ? "\(worktrees.formatted()) worktrees" : nil, $0.madeWith.map { "Made with \($0)" },
        ].compactMap(\.self) } ?? []
        scene.name.show(steps, path: path, facts: facts)
    }

    var worktreeObstacle: String? {
        model.project == nil ? "Not in a project" : (model.repository?.worktrees.count ?? 0) < 2 ? "This project has only one checkout" : nil
    }

    /// Those there are, and when each was last used.
    private var worktrees: (all: [Worktree], used: [String: Date]) {
        guard let repository = model.repository else { return ([], [:]) }
        return (repository.worktrees, WorktreeChoice.used(repository.worktrees, noted: repository.noted, habits: Settings.habits))
    }

    /// Short however many worktrees there are: with more than five, the ones used last, and a list to search for the rest.
    func projectMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        guard let project = model.project else { return menu }
        let root = NSMenuItem(title: "Go to Project Root", action: #selector(goToProject), keyEquivalent: String(UnicodeScalar(NSUpArrowFunctionKey)!))
        root.keyEquivalentModifierMask = [.command, .shift]
        root.target = self
        root.toolTip = project.root
        root.isEnabled = model.path != project.root || model.changes != nil
        menu.addItem(root)
        if let package = project.packagePath {
            let item = NSMenuItem(title: "Go to " + PathFormats.shortened(SmallFile.displayable(package), to: 40), action: #selector(goToPlace), keyEquivalent: "")
            item.target = self
            item.representedObject = project.package
            item.toolTip = project.package
            item.isEnabled = model.path != project.package || model.changes != nil
            menu.addItem(item)
        }

        let (all, used) = worktrees
        if all.count > 1 {
            let shown = WorktreeChoice.forMenu(all, used: used), labels = WorktreeChoice.labels(shown, most: 40)
            menu.addItem(.separator())
            menu.addItem(.sectionHeader(title: shown.count < all.count ? "Recent Worktrees" : "Worktrees"))
            var items: [String: NSMenuItem] = [:]
            let end = NSMenuItem.countEnd(for: shown.map { labels[$0.path] ?? $0.name })
            for tree in shown {
                let item = NSMenuItem(title: labels[tree.path] ?? tree.name, action: #selector(pickWorktree), keyEquivalent: "")
                item.target = self
                item.representedObject = tree
                item.state = tree.isCurrent ? .on : .off
                item.toolTip = tree.explained(used[tree.path])
                item.show(count: "…", endingAt: end)
                items[tree.path] = item
                menu.addItem(item)
            }
            if shown.count < all.count {
                let more = NSMenuItem(title: all.count > Worktree.most ? "All Worktrees…" : "All \(all.count.formatted()) Worktrees…", action: #selector(showWorktrees), keyEquivalent: "")
                more.target = self
                menu.addItem(more)
            }
            menuCounts.count(items, of: shown.map(\.path), endingAt: end, in: menu)
            model.repository?.findWorktrees()
        }
        if let made = project.madeWith {
            menu.addItem(.separator())
            let item = NSMenuItem(title: "Made with " + PathFormats.shortened(made, to: 60), action: nil, keyEquivalent: "")
            item.isEnabled = false
            menu.addItem(item)
        }
        return menu
    }

    @objc func pickWorktree(_ sender: NSMenuItem) {
        if let tree = sender.representedObject as? Worktree, !tree.isCurrent { go(toWorktree: tree) }
    }

    @objc func showWorktrees(_ sender: Any?) {
        if worktreeList.isVisible { return worktreeList.close() }
        guard let window, worktreeObstacle == nil else { return }
        worktreeList.onPick = { [weak self] tree in if !tree.isCurrent { self?.go(toWorktree: tree) } }
        let (all, used) = worktrees
        worktreeList.show(all, used: used, over: window)
        model.repository?.findWorktrees()
    }

    /// To the same folder over there, or the nearest one it has.
    private func go(toWorktree tree: Worktree) {
        let inside = model.project.flatMap { PathFormats.relative(model.path, to: $0.root) } ?? "."
        Task {
            let path = await Task.detached { () -> String? in
                guard PathTools.isFolder(tree.path) else { return nil }
                return inside == "." ? tree.path : PathTools.nearestExistingFolder(to: tree.path + "/" + inside)
            }.value
            guard let path else { return report("This worktree is no longer there.", detail: tree.path) }
            go(to: path == tree.path || path.hasPrefix(tree.path + "/") ? path : tree.path)
        }
    }
}

extension Worktree {
    /// All there is to say about it, for whoever points at it.
    func explained(_ used: Date?) -> String {
        [SmallFile.displayable(branch.map { "Branch " + $0 } ?? checkedOut) + (isMain ? ", the main folder" : ""), path, used.map { "Used " + $0.formatted(.relative(presentation: .named)) }].compactMap(\.self).joined(separator: "\n")
    }
}

/// A worktree, with its changes at the right edge. The counts come while the menu is open, when AppKit no longer makes room: a badge that got
/// longer lost its end, "2 changes" was "2". So they are part of the words, and their place is there from the start.
extension NSMenuItem {
    /// Where the counts end, for all in one menu.
    static func countEnd(for names: [String]) -> CGFloat {
        let font = NSFont.menuFont(ofSize: 0)
        func width(_ text: String) -> CGFloat { (text as NSString).size(withAttributes: [.font: font]).width }
        return ((names.map(width).max() ?? 0) + Theme.menuGap + width("9,999 changes")).rounded(.up)
    }

    /// Without the count: AppKit makes the title from all the words.
    var name: String { title.components(separatedBy: "\t")[0] }

    /// Nil for one that never had any.
    var count: String? { attributedTitle.flatMap { $0.string.contains("\t") ? $0.string.components(separatedBy: "\t").last : nil } }

    func show(count: String, endingAt end: CGFloat) {
        let style = NSMutableParagraphStyle(), font = NSFont.menuFont(ofSize: 0), name = name
        style.tabStops = [NSTextTab(textAlignment: .right, location: end)]
        let words = NSMutableAttributedString(string: name + "\t", attributes: [.font: font, .paragraphStyle: style])
        words.append(NSAttributedString(string: count, attributes: [.font: font, .paragraphStyle: style, .foregroundColor: Theme.menuDetail]))
        attributedTitle = words
        setAccessibilityLabel(name + ", " + count)
    }
}

/// Fills in the changes while the menu is open, and stops when it closes.
final class MenuCounts: NSObject, NSMenuDelegate {
    private var counts = WorktreeCounts()

    func count(_ items: [String: NSMenuItem], of paths: [String], endingAt end: CGFloat, in menu: NSMenu) {
        counts.stop()
        counts = WorktreeCounts()
        counts.onCount = { path, text in items[path]?.show(count: text, endingAt: end) }
        menu.delegate = self
        counts.want(paths)
    }

    func menuDidClose(_ menu: NSMenu) { counts.stop() }
}

/// How many changes there are in each worktree that is on show. Each count is a run of git over a whole checkout, so only a few run at a time.
final class WorktreeCounts {
    /// Another one in tests, as a slow disk would answer.
    static var load: @Sendable (String) -> GitStatus? = { GitStatus.load($0) }
    static let atOnce = 3

    var onCount: ((String, String) -> Void)?
    private(set) var known: [String: String] = [:]
    private var waiting: [String] = [], running: Set<String> = []
    private var isStopped = false

    /// These next, before what was asked for earlier and is out of sight by now.
    func want(_ paths: [String]) {
        guard !isStopped else { return }
        waiting = paths.filter { known[$0] == nil && !running.contains($0) }
        startNext()
    }

    func stop() {
        isStopped = true
        waiting = []
    }

    private func startNext() {
        while !isStopped, running.count < Self.atOnce, !waiting.isEmpty {
            let path = waiting.removeFirst(), load = Self.load
            running.insert(path)
            Task {
                let status = await withCheckedContinuation { continuation in DispatchQueue.global(qos: .userInitiated).async { continuation.resume(returning: load(path)) } }
                running.remove(path)
                guard !isStopped else { return }
                let text = Self.summary(of: status)
                known[path] = text
                onCount?(path, text)
                startNext()
            }
        }
    }

    static func summary(of status: GitStatus?) -> String {
        guard let status else { return "no answer" }
        let conflicts = Set(status.changes.lazy.filter { $0.kind == .conflicted }.map(\.path)).count
        if conflicts > 0 { return conflicts == 1 ? "1 conflict" : "\(conflicts.formatted()) conflicts" }
        if status.changeCount == 0 { return status.unsureCount > 0 ? "\(status.unsureCount.formatted()) unclear" : "clean" }
        return status.changeCount == 1 ? "1 change" : "\(status.changeCount.formatted()) changes"
    }
}
