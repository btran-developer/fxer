import AppKit
import FXCore

/// Behind ⌘K, and behind the list of worktrees that looks like it.
final class PaletteBackground: NSView {
    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let shape = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 16, yRadius: 16)
        Theme.palette.setFill()
        shape.fill()
        Theme.line.setStroke()
        shape.stroke()
    }
}

final class PaletteHeaderCell: NSTableCellView {
    static let id = NSUserInterfaceItemIdentifier("header")
    let label = NSTextField(labelWithString: "")

    init() {
        super.init(frame: .zero)
        identifier = Self.id
        label.font = Theme.font(11, .semibold)
        label.textColor = Theme.secondary
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
            label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -4),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }
}

/// More about the line above it, below its title.
final class PaletteWordsCell: NSTableCellView {
    static let id = NSUserInterfaceItemIdentifier("words")
    let label = NSTextField(labelWithString: "")

    init() {
        super.init(frame: .zero)
        identifier = Self.id
        label.font = Theme.font(12)
        label.textColor = Theme.secondary
        label.lineBreakMode = .byTruncatingTail
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 31), label.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -6),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }
}

/// One line of either.
final class PaletteCell: NSTableCellView {
    static let id = NSUserInterfaceItemIdentifier("entry")
    private let icon = NSImageView()
    private let title = NSTextField(labelWithString: "")
    private let detail = NSTextField(labelWithString: "")
    private let trailing = NSTextField(labelWithString: "")
    private var shown = ""

    init() {
        super.init(frame: .zero)
        identifier = Self.id
        textField = title
        icon.setAccessibilityElement(false)
        title.font = Theme.font(13)
        title.lineBreakMode = .byTruncatingMiddle
        title.setContentCompressionResistancePriority(.init(400), for: .horizontal)
        detail.font = Theme.font(12)
        detail.textColor = Theme.secondary
        detail.lineBreakMode = .byTruncatingMiddle
        detail.setContentCompressionResistancePriority(.init(300), for: .horizontal)
        trailing.font = Theme.font(12)
        trailing.textColor = Theme.secondary
        trailing.setContentHuggingPriority(.required, for: .horizontal)
        for view in [icon, title, detail, trailing] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
            icon.centerYAnchor.constraint(equalTo: centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 18),
            icon.heightAnchor.constraint(equalToConstant: 18),
            title.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 9),
            title.centerYAnchor.constraint(equalTo: centerYAnchor),
            detail.leadingAnchor.constraint(equalTo: title.trailingAnchor, constant: 9),
            detail.firstBaselineAnchor.constraint(equalTo: title.firstBaselineAnchor),
            detail.trailingAnchor.constraint(lessThanOrEqualTo: trailing.leadingAnchor, constant: -12),
            trailing.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            trailing.firstBaselineAnchor.constraint(equalTo: title.firstBaselineAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// A few letters of a place say nothing. The tooltip or the title has it then.
    override func layout() {
        super.layout()
        detail.alphaValue = detail.frame.width < min(64, detail.intrinsicContentSize.width) ? 0 : 1
    }

    private var isEnabled = true
    override var backgroundStyle: NSView.BackgroundStyle { didSet { showColours() } }

    private func showColours() {
        let isChosen = backgroundStyle == .emphasized
        title.textColor = isChosen ? Theme.onAccent : isEnabled ? Theme.text : Theme.tertiary
        for label in [detail, trailing] { label.textColor = isChosen ? Theme.onAccentSecondary : isEnabled ? Theme.secondary : Theme.tertiary }
        icon.contentTintColor = isChosen ? Theme.onAccent : Theme.secondary
    }

    /// For another list than ⌘K's: a tick, or nothing, at the front.
    func show(_ title: String, detail: String, trailing: String, isTicked: Bool, help: String) {
        shown = ""
        self.title.stringValue = title
        self.detail.stringValue = detail
        self.trailing.stringValue = trailing
        isEnabled = true
        showColours()
        icon.image = isTicked ? NSImage(systemSymbolName: Theme.Icon.tick, accessibilityDescription: nil) : nil
        toolTip = help
        self.title.setAccessibilityLabel([title, isTicked ? "this one" : "", detail, trailing].filter { !$0.isEmpty }.joined(separator: ", "))
    }

    func show(_ entry: Palette.Entry) {
        title.stringValue = entry.title
        detail.stringValue = entry.detail
        trailing.stringValue = entry.trailing
        isEnabled = entry.isEnabled
        showColours()
        icon.alphaValue = entry.isEnabled ? 1 : 0.4
        title.setAccessibilityLabel([entry.title, entry.detail, entry.trailing].filter { !$0.isEmpty }.joined(separator: ", "))
        switch entry.action {
        case .place(let place):
            let path = place.location.path
            shown = path
            let item = FileItem(path: path, name: PathTools.name(of: path), isFolder: place.isFolder)
            icon.image = IconProvider.shared.icon(for: item) { [weak self] image in
                if self?.shown == path { self?.icon.image = image }
            }
        case .tab:
            shown = ""
            icon.image = NSImage(systemSymbolName: Theme.Icon.tab, accessibilityDescription: nil)
        case .command(let command):
            shown = ""
            icon.image = command.item.image?.isTemplate == true ? command.item.image : NSImage(systemSymbolName: Theme.Icon.command, accessibilityDescription: nil)
        case .topic:
            shown = ""
            icon.image = NSImage(systemSymbolName: Theme.Icon.manual, accessibilityDescription: nil)
        case .nothing:
            shown = ""
            icon.image = NSImage(systemSymbolName: Theme.Icon.unknown, accessibilityDescription: nil)
        }
    }
}
