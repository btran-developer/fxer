import AppKit
import FXCore

/// Above the list anywhere inside a project: what it is, where git stands, and a way to run it.
final class ProjectBar: NSView {
    var onRoot: (() -> Void)?
    var onPackage: (() -> Void)?
    var onChanges: (() -> Void)?
    /// Fills the menu when it opens.
    var runMenu: (() -> NSMenu)?

    let name = BarButton(), package = BarButton(), changes = BarButton(), run = BarButton()
    let stack = NSTextField(labelWithString: "")
    let branch = NSTextField(labelWithString: "")
    private let branchIcon = NSImageView(image: NSImage(systemSymbolName: "arrow.triangle.branch", accessibilityDescription: nil)!)
    private let sync = NSTextField(labelWithString: "")
    private let row = NSStackView()
    private var shown: (root: String, count: Int)?

    init() {
        super.init(frame: .zero)
        name.font = .systemFont(ofSize: 13, weight: .semibold)
        name.onClick = { [weak self] in self?.onRoot?() }
        // The size of the name, so that both stand on one line.
        package.font = .systemFont(ofSize: 13)
        package.onClick = { [weak self] in self?.onPackage?() }
        changes.onClick = { [weak self] in self?.onChanges?() }
        run.onClick = { [weak self] in
            guard let self, let menu = runMenu?() else { return }
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: run.isFlipped ? run.bounds.maxY + 5 : -5), in: run)
        }
        run.set("Run", symbol: "play.fill", colour: .controlAccentColor)
        for label in [stack, branch, sync] {
            label.font = .systemFont(ofSize: 11.5)
            label.textColor = .secondaryLabelColor
            label.lineBreakMode = .byTruncatingMiddle
        }
        stack.lineBreakMode = .byTruncatingTail
        sync.font = .monospacedDigitSystemFont(ofSize: 11.5, weight: .medium)
        branchIcon.symbolConfiguration = .init(pointSize: 10.5, weight: .medium)
        branchIcon.contentTintColor = .secondaryLabelColor

        let gap = NSView()
        gap.setContentHuggingPriority(.init(1), for: .horizontal)
        row.setViews([name, package, stack, branchIcon, branch, sync, changes, gap, run], in: .leading)
        row.spacing = 6
        row.setCustomSpacing(12, after: stack)
        row.setCustomSpacing(4, after: branchIcon)
        row.setCustomSpacing(8, after: branch)
        // In a narrow window the least needed goes first.
        for (view, priority) in [(name, 700), (package, 350), (stack, 300), (branch, 400), (sync, 650), (changes, 740), (run, 745)] as [(NSView, Float)] {
            view.setContentCompressionResistancePriority(.init(priority), for: .horizontal)
            view.setContentHuggingPriority(.init(600), for: .horizontal)
        }
        let line = NSBox()
        line.boxType = .separator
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

    func show(_ project: ProjectInfo, status: GitStatus?, showsChanges: Bool) {
        name.set(SmallFile.displayable(project.name))
        name.toolTip = "Go to \(project.root)"
        package.isHidden = project.packagePath == nil
        // Both buttons have room at their sides, which would tear the path apart.
        row.setCustomSpacing(package.isHidden ? 2 : -5, after: name)
        package.set("› " + SmallFile.displayable(project.packagePath ?? ""), colour: .secondaryLabelColor)
        package.toolTip = "Go to \(project.package)"
        stack.stringValue = project.stacks.prefix(2).map(\.title).joined(separator: "  +  ")
        stack.toolTip = project.stacks.map(\.title).joined(separator: ", ")
        stack.isHidden = project.stacks.isEmpty

        let hasGit = status != nil
        for view in [branchIcon, branch] { view.isHidden = !hasGit }
        sync.isHidden = true
        changes.isHidden = !hasGit && project.isRepository
        if let status {
            let checkout = switch project.checkout {
            case .ordinary: ""
            case .worktree: "  (worktree)"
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
                changes.set("\(status.unsureCount.formatted()) unclear", symbol: "questionmark", colour: .secondaryLabelColor)
            } else if count == 0 {
                changes.set("Clean", symbol: "checkmark", colour: .secondaryLabelColor)
            } else {
                changes.set(count == 1 ? "1 change" : "\(count.formatted()) changes", symbol: "circle.fill", colour: ProjectStyle.orange)
            }
        } else {
            changes.set("Recent files", symbol: "clock", colour: .secondaryLabelColor)
        }
        changes.toolTip = "What changed (⌘G)"
        changes.isOn = showsChanges
        run.isHidden = project.commands.isEmpty
        run.toolTip = "Run one of the project’s commands (⌥⌘R)"
    }
}

/// Plain text until the pointer is over it, then clearly a button.
final class BarButton: NSButton {
    var onClick: (() -> Void)?
    var isOn = false { didSet { updateLayer(); setAccessibilityValue(isOn ? "on" : nil) } }
    private var isHovered = false { didSet { updateLayer() } }

    init() {
        super.init(frame: .zero)
        isBordered = false
        wantsLayer = true
        layer?.cornerRadius = 6
        font = .systemFont(ofSize: 11.5, weight: .medium)
        imagePosition = .imageLeading
        imageHugsTitle = true
        lineBreakMode = .byTruncatingMiddle
        target = self
        action = #selector(clicked)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func set(_ text: String, symbol: String? = nil, colour: NSColor = .labelColor) {
        title = text
        setAccessibilityLabel(text)
        attributedTitle = NSAttributedString(string: text, attributes: [.font: font!, .foregroundColor: colour == .secondaryLabelColor ? NSColor.secondaryLabelColor : .labelColor])
        guard let symbol else { return }
        let size: CGFloat = symbol == "circle.fill" ? 6.5 : 9.5
        image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: size, weight: .bold))
        contentTintColor = colour
    }

    override var intrinsicContentSize: NSSize {
        let size = super.intrinsicContentSize
        return NSSize(width: size.width + 10, height: 24)
    }

    override var wantsUpdateLayer: Bool { false }
    override func updateLayer() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = (isOn ? NSColor.controlAccentColor.withAlphaComponent(0.18) : isHovered ? NSColor.labelColor.withAlphaComponent(0.08) : .clear).cgColor
        }
    }

    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); updateLayer() }
    override func mouseEntered(with event: NSEvent) { isHovered = true }
    override func mouseExited(with event: NSEvent) { isHovered = false }
    @objc private func clicked() { onClick?() }
}

/// Above the list while it shows what changed.
final class ChangesBar: NSView {
    var onClose: (() -> Void)?
    var onScope: ((BrowserModel.ChangeScope) -> Void)?
    let title = NSTextField(labelWithString: "What Changed")
    let status = NSTextField(labelWithString: "")
    let scopes = NSSegmentedControl(labels: ["Last Hour", "Last Day"], trackingMode: .selectOne, target: nil, action: nil)

    init() {
        super.init(frame: .zero)
        title.font = .systemFont(ofSize: 12, weight: .semibold)
        status.font = .systemFont(ofSize: 11.5)
        status.textColor = .secondaryLabelColor
        status.lineBreakMode = .byTruncatingTail
        status.setContentCompressionResistancePriority(.init(200), for: .horizontal)
        scopes.controlSize = .small
        scopes.target = self
        scopes.action = #selector(scopeChanged)
        let done = NSButton(title: "Done", target: self, action: #selector(close))
        done.controlSize = .small
        done.toolTip = "Back to the folder (esc)"
        let gap = NSView()
        gap.setContentHuggingPriority(.init(1), for: .horizontal)
        let row = NSStackView(views: [title, scopes, status, gap, done])
        row.spacing = 10
        let line = NSBox()
        line.boxType = .separator
        for view in [row, line] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 36),
            row.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 15), row.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            row.centerYAnchor.constraint(equalTo: centerYAnchor),
            line.leadingAnchor.constraint(equalTo: leadingAnchor), line.trailingAnchor.constraint(equalTo: trailingAnchor), line.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func show(_ scope: BrowserModel.ChangeScope, status text: String) {
        scopes.isHidden = scope == .sinceCommit
        scopes.selectedSegment = scope == .lastDay ? 1 : 0
        status.stringValue = text
    }

    @objc private func close() { onClose?() }
    @objc private func scopeChanged() { onScope?(scopes.selectedSegment == 1 ? .lastDay : .lastHour) }
}
