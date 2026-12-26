import AppKit
import FXCore

/// Above the list anywhere inside a project: its name, where git stands, and a way to run it. What is needed less often is in the menu on the name.
final class ProjectBar: NSView, Repaintable {
    var onChanges: (() -> Void)?
    /// Each is made when it opens.
    var nameMenu: (() -> NSMenu)?
    var runMenu: (() -> NSMenu)?

    let name = BarButton(), changes = BarButton(), run = BarButton()
    let branch = NSTextField(labelWithString: "")
    let sync = NSTextField(labelWithString: "")
    private var shown: (root: String, count: Int)?
    /// The words for the changes, and those for a narrow window.
    private var words = (long: "", short: "")
    /// What the picture in the button says, if it comes from the theme.
    private var sign: Weather?
    private var picture: NSImage?, tint: NSColor?, ink = Theme.text
    private var wishes = ProjectBarLayout.Wishes(name: 0, branch: 0, sync: 0, changes: 0, shortChanges: 0, run: 0)

    init() {
        super.init(frame: .zero)
        name.font = Theme.font(13, .semibold)
        name.onClick = { [weak self] in self.map { $0.open($0.nameMenu, below: $0.name) } }
        changes.onClick = { [weak self] in self?.onChanges?() }
        run.onClick = { [weak self] in self.map { $0.open($0.runMenu, below: $0.run) } }
        run.set("Run", image: Pictures.symbol(Theme.Icon.run, size: 9.5, [Theme.warm]))
        run.surface = .filled
        run.toolTip = "Run one of the project’s commands (⌥⌘R)"
        changes.surface = .outlined
        for label in [branch, sync] {
            label.font = Theme.font(12)
            label.textColor = Theme.secondary
            label.lineBreakMode = .byTruncatingMiddle
        }
        sync.font = Theme.digits(12, .medium)
        let line = LineView()
        line.translatesAutoresizingMaskIntoConstraints = false
        for view in [name, branch, sync, changes, run, line] { addSubview(view) }
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 38), line.leadingAnchor.constraint(equalTo: leadingAnchor),
            line.trailingAnchor.constraint(equalTo: trailingAnchor), line.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel("Project")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    private func open(_ make: (() -> NSMenu)?, below button: BarButton) {
        guard let menu = make?() else { return }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.isFlipped ? button.bounds.maxY + 5 : -5), in: button)
    }

    // MARK: Layout

    override func layout() {
        super.layout()
        let made = ProjectBarLayout(wishes, in: bounds.width - 20)
        write(isShort: made.isShort)
        var x: CGFloat = 10
        for (view, width) in [(name, made.name), (branch, made.branch), (sync, made.sync), (changes, made.changes)] as [(NSView, CGFloat)] {
            view.isHidden = width <= 0
            guard width > 0 else { continue }
            let height = view is BarButton ? Theme.buttonHeight : view.intrinsicContentSize.height
            // A label is wider than its words say: AppKit leaves two points on each side out of what it asks for.
            view.frame = view.frame(forAlignmentRect: NSRect(x: x, y: ((bounds.height - height) / 2).rounded(), width: width, height: height))
            x += width + ProjectBarLayout.gap
        }
        run.isHidden = made.run <= 0
        run.frame = NSRect(x: bounds.width - 10 - made.run, y: (bounds.height - Theme.buttonHeight) / 2, width: made.run, height: Theme.buttonHeight)
    }

    private func write(isShort: Bool) {
        let text = isShort ? words.short : words.long
        guard changes.title != text else { return }
        changes.set(text, image: picture, text: ink)
        changes.contentTintColor = tint
        changes.setAccessibilityLabel(words.long)
    }

    private func describe(_ long: String, _ short: String, image: NSImage?, sign: Weather? = nil, tint: NSColor? = nil, text colour: NSColor = Theme.text) {
        (words, picture, self.sign, self.tint, ink) = ((long, short), image, sign, tint, colour)
        changes.title = ""
        write(isShort: true)
        wishes.shortChanges = changes.intrinsicContentSize.width.rounded(.up)
        write(isShort: false)
        wishes.changes = changes.intrinsicContentSize.width.rounded(.up)
    }

    func repaint() {
        guard let sign else { return }
        describe(words.long, words.short, image: Pictures.sign(sign), sign: sign, text: ink)
        needsLayout = true
    }

    // MARK: Content

    /// - Parameter worktrees: how many there are, with the main one.
    func show(_ project: ProjectInfo, status: GitStatus?, worktrees: Int, looked unseen: Int?, shows scope: BrowserModel.ChangeScope?) {
        // One button for both, because they are one place. Nil before anything was compared, or when FXer doesn't keep track here.
        let review = unseen.flatMap { $0 == 0 ? nil : "\($0.formatted()) to review" }
        let title = SmallFile.displayable(project.name)
        name.setMenu(title)
        let made = project.madeWith.map { "Made with \($0)" }
        // What has no place in the bar is still said to whoever points at it, or can't see it.
        let more = [project.packagePath.map { "In \(SmallFile.displayable($0))" }, project.checkout == .worktree ? "This folder is a worktree" : nil, worktrees > 1 ? "\(worktrees.formatted()) worktrees" : nil, made].compactMap(\.self)
        name.toolTip = ([project.root] + more).joined(separator: "\n")
        name.setAccessibilityLabel(([title] + more).joined(separator: ", "))
        name.setAccessibilityHelp("Opens a menu: the project’s folder, and its worktrees")

        let hasGit = status != nil
        if let status {
            branch.stringValue = SmallFile.displayable(status.branch ?? "detached at \(status.commit?.prefix(7) ?? "?")") + (project.checkout == .submodule ? "  (submodule)" : "")
            branch.toolTip = status.branch.map { "On branch \($0)" } ?? "A commit is checked out, not a branch"
            branch.setAccessibilityLabel(branch.toolTip)
            sync.stringValue = [status.ahead > 0 ? "↑\(status.ahead)" : "", status.behind > 0 ? "↓\(status.behind)" : ""].filter { !$0.isEmpty }.joined(separator: " ")
            sync.toolTip = "\(status.ahead) to push, \(status.behind) to pull, as of the last fetch"
            sync.setAccessibilityLabel(sync.toolTip)
            let count = status.changeCount
            // A commit well done.
            if count == 0, shown?.root == project.root, (shown?.count ?? 0) > 0 { Motion.pop(changes) }
            shown = (project.root, count)
            func say(_ text: String, _ image: NSImage?, _ sign: Weather? = nil, tint: NSColor? = nil, text colour: NSColor = Theme.text) {
                describe(text + (review.map { " · " + $0 } ?? ""), text, image: sign.flatMap(Pictures.sign) ?? image, sign: sign, tint: tint, text: colour)
            }
            if count == 0, status.unsureCount > 0 {
                say("\(status.unsureCount.formatted()) unclear", BarButton.small(Theme.Icon.unclear), tint: Theme.secondary, text: Theme.secondary)
            } else if count == 0 {
                say("All clean", nil, .clear)
            } else if status.conflictCount > 0 {
                say(status.conflictCount == 1 ? "1 conflict" : "\(status.conflictCount.formatted()) conflicts", nil, .storm, text: Theme.red)
            } else {
                say(count == 1 ? "1 change" : "\(count.formatted()) changes", nil, .rain)
            }
        } else {
            (branch.stringValue, sync.stringValue) = ("", "")
            let text = review ?? "Recent files"
            describe(text, text, image: BarButton.small(review == nil ? Theme.Icon.recent : Theme.Icon.looked), tint: Theme.secondary, text: Theme.secondary)
        }
        let conflicts = status?.conflictCount ?? 0, all = status?.changeCount ?? 0
        changes.toolTip = conflicts > 0 ? "\(conflicts) of \(all) changed files are in conflict. Show changes (⌘G)" : hasGit ? "\(all) not committed\(review.map { ", " + $0 } ?? ""). Show changes (⌘G)" : "Show changes (⌘G)"
        changes.isOn = scope != nil

        func width(_ view: NSView, _ isThere: Bool) -> CGFloat { isThere ? view.intrinsicContentSize.width.rounded(.up) : 0 }
        // Until git has answered in a repository, there is nothing to say about changes.
        if !hasGit, project.isRepository { (wishes.changes, wishes.shortChanges) = (0, 0) }
        wishes.name = width(name, true)
        wishes.branch = width(branch, !branch.stringValue.isEmpty)
        wishes.sync = width(sync, !sync.stringValue.isEmpty)
        wishes.run = width(run, !project.commands.isEmpty)
        needsLayout = true
    }
}

/// Plain text until the pointer is over it, then clearly a button.
final class BarButton: NSButton, Repaintable {
    func repaint() { updateLayer() }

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
        image = Self.small(symbol)
        contentTintColor = colour
    }

    static func small(_ symbol: String) -> NSImage? { NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: 9.5, weight: .bold)) }

    /// With the sign that it opens a menu.
    func setMenu(_ text: String) {
        write(text, Theme.text)
        image = NSImage(systemSymbolName: Theme.Icon.menu, accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: 8, weight: .bold))
        imagePosition = .imageTrailing
        contentTintColor = Theme.secondary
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
        // AppKit goes by this one, and not by the button's own, as soon as the title has attributes.
        let style = NSMutableParagraphStyle()
        (style.lineBreakMode, style.alignment) = (lineBreakMode, alignment)
        attributedTitle = NSAttributedString(string: text, attributes: [.font: font!, .foregroundColor: colour, .paragraphStyle: style])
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
