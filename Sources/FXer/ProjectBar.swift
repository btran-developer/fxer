import AppKit
import FXCore

/// Above the list anywhere inside a project: what it is, where git stands, and a way to run it.
final class ProjectBar: NSView {
    var onRoot: (() -> Void)?
    var onPackage: (() -> Void)?
    var onChanges: (() -> Void)?
    var onWorktree: ((Worktree) -> Void)?
    private var worktrees: [Worktree] = []
    private var counting: Task<Void, Never>?
    /// Fills the menu when it opens.
    var runMenu: (() -> NSMenu)?

    let name = BarButton(), package = BarButton(), tree = BarButton(), changes = BarButton(), run = BarButton()
    let stack = NSTextField(labelWithString: "")
    let branch = NSTextField(labelWithString: "")
    private let branchIcon = NSImageView(image: NSImage(systemSymbolName: Theme.Icon.branch, accessibilityDescription: nil)!)
    private let sync = NSTextField(labelWithString: "")
    private let row = NSStackView()
    private var shown: (root: String, count: Int)?

    init() {
        super.init(frame: .zero)
        name.font = Theme.font(13, .semibold)
        name.onClick = { [weak self] in self?.onRoot?() }
        // The size of the name, so that both stand on one line.
        package.font = Theme.font(13)
        package.onClick = { [weak self] in self?.onPackage?() }
        changes.onClick = { [weak self] in self?.onChanges?() }
        run.onClick = { [weak self] in
            guard let self, let menu = runMenu?() else { return }
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: run.isFlipped ? run.bounds.maxY + 5 : -5), in: run)
        }
        run.set("Run", image: Pictures.symbol(Theme.Icon.run, size: 9.5, [Theme.warm]))
        run.surface = .filled
        changes.surface = .outlined
        tree.onClick = { [weak self] in
            guard let self else { return }
            let menu = worktreeMenu()
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: tree.isFlipped ? tree.bounds.maxY + 5 : -5), in: tree)
        }
        for label in [stack, branch, sync] {
            label.font = Theme.font(11.5)
            label.textColor = Theme.secondary
            label.lineBreakMode = .byTruncatingMiddle
        }
        stack.lineBreakMode = .byTruncatingTail
        sync.font = Theme.digits(11.5, .medium)
        branchIcon.symbolConfiguration = .init(pointSize: 10.5, weight: .medium)
        branchIcon.contentTintColor = Theme.secondary

        let gap = NSView()
        gap.setContentHuggingPriority(.init(1), for: .horizontal)
        row.setViews([name, package, stack, branchIcon, branch, tree, sync, changes, gap, run], in: .leading)
        row.spacing = 6
        row.setCustomSpacing(12, after: stack)
        row.setCustomSpacing(4, after: branchIcon)
        row.setCustomSpacing(8, after: branch)
        // In a narrow window the least needed goes first.
        for (view, priority) in [(name, 700), (package, 350), (stack, 300), (branch, 400), (tree, 645), (sync, 650), (changes, 740), (run, 745)] as [(NSView, Float)] {
            view.setContentCompressionResistancePriority(.init(priority), for: .horizontal)
            view.setContentHuggingPriority(.init(600), for: .horizontal)
        }
        let line = LineView()
        for view in [row, line] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        let trailing = row.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10)
        trailing.priority = .init(999)
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 38),
            row.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10), trailing,
            row.centerYAnchor.constraint(equalTo: centerYAnchor),
            line.leadingAnchor.constraint(equalTo: leadingAnchor), line.trailingAnchor.constraint(equalTo: trailingAnchor),
            line.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel("Project")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func show(_ project: ProjectInfo, status: GitStatus?, worktrees: [Worktree], looked unseen: Int?, shows scope: BrowserModel.ChangeScope?) {
        // One button for both, because they are one place. Nil before anything was compared, or when FXer doesn't keep track here.
        let review = unseen.flatMap { $0 == 0 ? nil : "\($0.formatted()) to review" }, more = review.map { " · " + $0 } ?? ""
        name.set(SmallFile.displayable(project.name))
        name.toolTip = "Go to \(project.root)"
        package.isHidden = project.packagePath == nil
        // Both buttons have room at their sides, which would tear the path apart.
        row.setCustomSpacing(package.isHidden ? 2 : -5, after: name)
        package.set("› " + SmallFile.displayable(project.packagePath ?? ""), colour: Theme.secondary)
        package.toolTip = "Go to \(project.package)"
        stack.stringValue = project.stacks.prefix(2).map(\.title).joined(separator: "  +  ")
        stack.toolTip = project.stacks.map(\.title).joined(separator: ", ")
        stack.isHidden = project.stacks.isEmpty

        let hasGit = status != nil
        for view in [branchIcon, branch] { view.isHidden = !hasGit }
        sync.isHidden = true
        self.worktrees = worktrees
        tree.isHidden = worktrees.count < 2 && project.checkout != .worktree
        tree.set(project.checkout == .worktree ? "Worktree" : "\(worktrees.count) worktrees", symbol: Theme.Icon.worktree, colour: Theme.secondary)
        tree.toolTip = project.checkout == .worktree ? "A worktree of \(worktrees.first { $0.isMain }?.name ?? "another repository"). Click to go to another one" : "Go to another worktree of this repository"
        tree.setAccessibilityLabel(project.checkout == .worktree ? "This folder is a worktree. Go to another one" : "Go to one of \(worktrees.count) worktrees")
        changes.isHidden = !hasGit && project.isRepository
        if let status {
            let checkout = switch project.checkout {
            case .ordinary, .worktree: ""
            case .submodule: "  (submodule)"
            }
            branch.stringValue = SmallFile.displayable(status.branch ?? "detached at \(status.commit?.prefix(7) ?? "?")") + checkout
            branch.toolTip = status.branch.map { "On branch \($0)" } ?? "A commit is checked out, not a branch"
            sync.stringValue = [status.ahead > 0 ? "↑\(status.ahead)" : "", status.behind > 0 ? "↓\(status.behind)" : ""].filter { !$0.isEmpty }.joined(separator: " ")
            sync.isHidden = sync.stringValue.isEmpty
            sync.toolTip = "\(status.ahead) to push, \(status.behind) to pull, as of the last fetch"
            sync.setAccessibilityLabel(sync.toolTip)
            let count = status.changeCount
            // A commit well done.
            if count == 0, shown?.root == project.root, (shown?.count ?? 0) > 0 { Motion.pop(changes) }
            shown = (project.root, count)
            if count == 0, status.unsureCount > 0 {
                changes.set("\(status.unsureCount.formatted()) unclear" + more, symbol: Theme.Icon.unclear, colour: Theme.secondary)
            } else if count == 0 {
                changes.set("All clean" + more, image: Pictures.symbol(Theme.Icon.clear, size: 11, [Theme.warm]))
            } else if status.conflictCount > 0 {
                changes.set((status.conflictCount == 1 ? "1 conflict" : "\(status.conflictCount.formatted()) conflicts") + more, image: Pictures.symbol(Theme.Icon.storm, size: 11, [Theme.secondary, Theme.warm]), text: Theme.red)
            } else {
                changes.set((count == 1 ? "1 change" : "\(count.formatted()) changes") + more, image: Pictures.symbol(Theme.Icon.rain, size: 11, [Theme.folder.front, Theme.mark]))
            }
        } else {
            changes.set(review ?? "Recent files", symbol: review == nil ? Theme.Icon.recent : Theme.Icon.looked, colour: Theme.secondary)
        }
        let conflicts = status?.conflictCount ?? 0, all = status?.changeCount ?? 0
        changes.toolTip = conflicts > 0 ? "\(conflicts) of \(all) changed files are in conflict. Show changes (⌘G)" : hasGit ? "\(all) not committed\(review.map { ", " + $0 } ?? ""). Show changes (⌘G)" : "Show changes (⌘G)"
        changes.isOn = scope != nil
        run.isHidden = project.commands.isEmpty
        run.toolTip = "Run one of the project’s commands (⌥⌘R)"
    }

    /// Every checkout with its branch. The number of changes follows a moment later, while the menu is open.
    func worktreeMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.addItem(.sectionHeader(title: "Worktrees"))
        for tree in worktrees {
            let item = NSMenuItem(title: SmallFile.displayable(tree.name), action: #selector(pickWorktree), keyEquivalent: "")
            item.target = self
            item.representedObject = tree
            item.subtitle = SmallFile.displayable(tree.checkedOut + (tree.isMain ? "  ·  main folder" : "") + "  ·  " + tree.shortLocation)
            item.state = tree.isCurrent ? .on : .off
            item.toolTip = tree.path
            menu.addItem(item)
        }
        if worktrees.isEmpty { menu.addItem(withTitle: "Still looking…", action: nil, keyEquivalent: "").isEnabled = false }
        let paths = worktrees.map(\.path)
        counting?.cancel()
        counting = Task {
            // Three at a time: each one is a run of git over a whole checkout.
            await withTaskGroup(of: (Int, GitStatus?).self) { group in
                var next = 0
                func startOne() {
                    guard next < paths.count, !Task.isCancelled else { return }
                    let index = next, path = paths[index]
                    next += 1
                    group.addTask { (index, await Self.status(of: path)) }
                }
                for _ in 0..<3 { startOne() }
                for await (index, status) in group {
                    startOne()
                    guard !Task.isCancelled else { continue }
                    menu.items[index + 1].badge = NSMenuItemBadge(string: Self.summary(of: status))
                }
            }
        }
        return menu
    }

    nonisolated private static func status(of path: String) async -> GitStatus? {
        await withCheckedContinuation { continuation in DispatchQueue.global(qos: .userInitiated).async { continuation.resume(returning: GitStatus.load(path)) } }
    }

    nonisolated static func summary(of status: GitStatus?) -> String {
        guard let status else { return "no answer" }
        let conflicts = Set(status.changes.lazy.filter { $0.kind == .conflicted }.map(\.path)).count
        if conflicts > 0 { return conflicts == 1 ? "1 conflict" : "\(conflicts) conflicts" }
        if status.changeCount == 0 { return status.unsureCount > 0 ? "\(status.unsureCount) unclear" : "clean" }
        return status.changeCount == 1 ? "1 change" : "\(status.changeCount.formatted()) changes"
    }

    @objc private func pickWorktree(_ sender: NSMenuItem) {
        if let tree = sender.representedObject as? Worktree, !tree.isCurrent { onWorktree?(tree) }
    }
}

/// Plain text until the pointer is over it, then clearly a button.
final class BarButton: NSButton {
    var onClick: (() -> Void)?
    enum Surface { case none, outlined, filled }
    /// What it lies on while the pointer is elsewhere.
    var surface = Surface.none { didSet { updateLayer(); invalidateIntrinsicContentSize() } }
    var isOn = false { didSet { updateLayer(); setAccessibilityValue(isOn ? "on" : nil) } }
    private var isHovered = false { didSet { updateLayer() } }

    init() {
        super.init(frame: .zero)
        isBordered = false
        wantsLayer = true
        layer?.cornerCurve = .continuous
        font = Theme.font(11.5, .medium)
        imagePosition = .imageLeading
        imageHugsTitle = true
        lineBreakMode = .byTruncatingMiddle
        target = self
        action = #selector(clicked)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func set(_ text: String, symbol: String? = nil, colour: NSColor = Theme.text) {
        write(text, colour == Theme.secondary ? Theme.secondary : Theme.text)
        guard let symbol else { return }
        image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: 9.5, weight: .bold))
        contentTintColor = colour
    }

    /// With a picture that has colours of its own.
    func set(_ text: String, image picture: NSImage?, text colour: NSColor = Theme.text) {
        write(text, colour)
        image = Pictures.beforeWords(picture)
        contentTintColor = nil
    }

    private func write(_ text: String, _ colour: NSColor) {
        title = text
        setAccessibilityLabel(text)
        attributedTitle = NSAttributedString(string: text, attributes: [.font: font!, .foregroundColor: colour])
    }

    override var intrinsicContentSize: NSSize {
        let size = super.intrinsicContentSize
        return NSSize(width: size.width + (surface == .none ? 10 : 20), height: Theme.buttonHeight)
    }

    override var wantsUpdateLayer: Bool { false }
    override func updateLayer() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.cornerRadius = surface == .none ? Theme.buttonCorner : Theme.buttonHeight / 2
            layer?.backgroundColor = (isOn ? Theme.accentLine.withAlphaComponent(0.2) : isHovered ? Theme.text.withAlphaComponent(0.09) : surface == .filled ? Theme.wash : .clear).cgColor
            layer?.borderWidth = surface == .outlined ? 1 : 0
            layer?.borderColor = Theme.line.cgColor
        }
    }

    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); updateLayer() }
    override func mouseEntered(with event: NSEvent) { isHovered = true }
    override func mouseExited(with event: NSEvent) { isHovered = false }
    @objc private func clicked() { onClick?() }
}

/// Shows nothing where there is only room for half a letter.
final class YieldingLabel: NSTextField {
    override func setFrameSize(_ size: NSSize) {
        super.setFrameSize(size)
        alphaValue = size.width < min(60, intrinsicContentSize.width) ? 0 : 1
    }
}

/// Above the list while it shows changes: which ones, in a switch, and below that what they are.
final class ChangesBar: NSView {
    var onClose: (() -> Void)?
    var onScope: ((BrowserModel.ChangeScope) -> Void)?
    var onSeen: (() -> Void)?
    var onUnsee: (() -> Void)?
    var onComments: (() -> Void)?
    let note = YieldingLabel(labelWithString: "")
    let seen = BarButton(), unsee = BarButton(), comments = BarButton()
    let choice = NSSegmentedControl(), scopes = NSSegmentedControl(labels: ["Last Hour", "Last Day"], trackingMode: .selectOne, target: nil, action: nil)
    private(set) var choices: [BrowserModel.ChangeScope] = []

    init() {
        super.init(frame: .zero)
        choice.trackingMode = .selectOne
        choice.font = Theme.font(12)
        choice.setAccessibilityLabel("Which changes")
        choice.action = #selector(choose)
        scopes.controlSize = .small
        scopes.action = #selector(scopeChanged)
        for control in [choice, scopes] {
            control.selectedSegmentBezelColor = Theme.accent
            control.target = self
        }
        note.font = Theme.font(11.5)
        note.textColor = Theme.secondary
        note.lineBreakMode = .byTruncatingTail
        note.setContentCompressionResistancePriority(.init(200), for: .horizontal)
        seen.surface = .outlined
        seen.set("Keep All")
        seen.toolTip = "Everything is fine as it is. The list starts anew"
        seen.onClick = { [weak self] in self?.onSeen?() }
        unsee.onClick = { [weak self] in self?.onUnsee?() }
        comments.surface = .filled
        comments.onClick = { [weak self] in self?.onComments?() }
        comments.toolTip = "Copy all comments as one message, to paste into your agent. A connected agent gets them by itself: say “go through my FXer comments”"
        // Even while this bar is hidden, what can't get narrower keeps the window wide.
        for (view, priority) in [(unsee, 250), (seen, 300), (comments, 310), (choice, 320)] as [(NSView, Float)] {
            view.isHidden = view !== choice
            view.setContentCompressionResistancePriority(.init(priority), for: .horizontal)
        }
        let done = BarButton()
        done.surface = .filled
        done.set("Done")
        done.onClick = { [weak self] in self?.onClose?() }
        done.toolTip = "Back to the folder (esc)"
        let gap = NSView(), gapBelow = NSView()
        for view in [gap, gapBelow] { view.setContentHuggingPriority(.init(1), for: .horizontal) }
        // What can be done with the list is beside its explanation, which gives way to it: in a narrow window there is no room for both beside the switch.
        let row = NSStackView(views: [choice, gap, done]), below = NSStackView(views: [note, gapBelow, scopes, unsee, comments, seen])
        for stack in [row, below] { stack.spacing = 10 }
        let line = LineView()
        for view in [row, below, line] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 68),
            row.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 18), row.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            row.centerYAnchor.constraint(equalTo: topAnchor, constant: 20),
            below.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 18), below.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            below.centerYAnchor.constraint(equalTo: topAnchor, constant: 50),
            line.leadingAnchor.constraint(equalTo: leadingAnchor), line.trailingAnchor.constraint(equalTo: trailingAnchor), line.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// - Parameters:
    ///   - all: what the switch offers, each with how many there are, if that is known.
    ///   - marked: how many files the last mark was about, if it can be taken back.
    ///   - open: how many comments wait to be copied.
    func show(_ scope: BrowserModel.ChangeScope, of all: [(BrowserModel.ChangeScope, Int?)], note text: String, count: Int, marked: Int, comments open: Int) {
        choices = all.map(\.0)
        choice.segmentCount = all.count
        for (index, (scope, count)) in all.enumerated() {
            choice.setLabel(scope.title + (count.map { $0 == 0 ? "" : "  \($0.formatted())" } ?? ""), forSegment: index)
            choice.setToolTip(scope.note + (scope.command.map { " " + $0 } ?? ""), forSegment: index)
        }
        choice.selectedSegment = choices.firstIndex(of: scope) ?? -1
        note.stringValue = text
        note.toolTip = text
        comments.isHidden = open == 0
        comments.set(open == 1 ? "Copy 1 Comment" : "Copy \(open.formatted()) Comments", symbol: Theme.Icon.comment, colour: Theme.accentLine)
        seen.isHidden = scope != .sinceLooked || count == 0
        unsee.isHidden = scope != .sinceLooked || marked == 0
        unsee.set(marked == 1 ? "1 kept. Review again" : "\(marked.formatted()) kept. Review again", colour: Theme.secondary)
        unsee.toolTip = "List again what you kept last"
        scopes.isHidden = scope != .lastHour && scope != .lastDay
        scopes.selectedSegment = scope == .lastDay ? 1 : 0
    }

    @objc private func choose() { if choices.indices.contains(choice.selectedSegment) { onScope?(choices[choice.selectedSegment]) } }
    @objc private func scopeChanged() { onScope?(scopes.selectedSegment == 1 ? .lastDay : .lastHour) }

    #if DEBUG || FXER_TOOLS
    /// As a click on the switch does.
    func chooseForTest(_ scope: BrowserModel.ChangeScope) {
        choice.selectedSegment = choices.firstIndex(of: scope) ?? -1
        choose()
    }
    #endif
}

extension BrowserModel.ChangeScope {
    /// On the switch.
    var title: String {
        switch self {
        case .sinceCommit: "Not Committed"
        case .lastHour, .lastDay: "Recent"
        case .sinceLooked: "To Review"
        case .answers: "Answers"
        }
    }

    /// Below it. Short, because a narrow window has little room beside the buttons.
    var note: String {
        switch self {
        case .sinceCommit: "Everything since your last commit: your own work and your agent’s."
        case .lastHour: "Files modified in the last hour."
        case .lastDay: "Files modified in the last day."
        case .sinceLooked: "What changed since you last chose Keep, whoever did it."
        case .answers: "What became of your comments, and what else changed since then."
        }
    }

    /// The way there without the switch.
    var command: String? {
        switch self {
        case .sinceCommit, .lastHour, .lastDay: nil
        case .sinceLooked: "Review Changes (⌥⌘G)"
        case .answers: "Check the Answers (⌃⌘G)"
        }
    }
}
