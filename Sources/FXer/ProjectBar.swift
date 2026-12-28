import AppKit
import FXCore

/// Above the list anywhere inside a project: where git stands, and a way to run it. The project’s name is in `FolderHeader`, with a menu for what is needed less often.
final class ProjectBar: NSView, Repaintable {
    var onChanges: (() -> Void)?
    /// Made when it opens.
    var runMenu: (() -> NSMenu)?

    let changes = BarButton(), run = BarButton()
    let branch = NSTextField(labelWithString: "")
    let sync = NSTextField(labelWithString: "")
    private var shown: (root: String, count: Int)?
    /// The words for the changes, and those for a narrow window.
    private var words = (long: "", short: "")
    /// What the picture in the button says, if it comes from the theme.
    private var sign: Weather?
    private var picture: NSImage?, tint: NSColor?, ink = Theme.text
    private var wishes = ProjectBarLayout.Wishes(branch: 0, sync: 0, changes: 0, shortChanges: 0, run: 0)

    init() {
        super.init(frame: .zero)
        changes.onClick = { [weak self] in self?.onChanges?() }
        run.onClick = { [weak self] in self.map { $0.run.open($0.runMenu?()) } }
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
        for view in [branch, sync, changes, run, line] { addSubview(view) }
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

    // MARK: Layout

    /// In line with the words of the list below, and the same in every folder of a project.
    private static let start: CGFloat = 18
    /// Git can’t answer, and there is nothing to run.
    var isEmpty: Bool { wishes.isEmpty }

    override func layout() {
        super.layout()
        let made = ProjectBarLayout(wishes, in: bounds.width - Self.start - 10)
        write(isShort: made.isShort)
        var x = Self.start
        for (view, width) in [(branch, made.branch), (sync, made.sync), (changes, made.changes)] as [(NSView, CGFloat)] {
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

    func show(_ project: ProjectInfo, status: GitStatus?, looked unseen: Int?, shows scope: BrowserModel.ChangeScope?) {
        // One button for both, because they are one place. Nil before anything was compared, or when FXer doesn't keep track here.
        let review = unseen.flatMap { $0 == 0 ? nil : "\($0.formatted()) to review" }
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
        wishes.branch = width(branch, !branch.stringValue.isEmpty)
        wishes.sync = width(sync, !sync.stringValue.isEmpty)
        wishes.run = width(run, !project.commands.isEmpty)
        needsLayout = true
    }
}
