import AppKit
import FXCore

/// The list itself: a table that also understands Return, Space and right-click the way Finder users expect.
final class FileTableView: NSTableView {
    var onOpen: (() -> Void)?
    var onQuickLook: (() -> Void)?

    override func keyDown(with event: NSEvent) {
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        switch event.charactersIgnoringModifiers {
        case "\r" where modifiers.isEmpty, "\u{3}" where modifiers.isEmpty: onOpen?()
        case " " where modifiers.isEmpty: onQuickLook?()
        default: super.keyDown(with: event)
        }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let row = row(at: convert(event.locationInWindow, from: nil))
        if row < 0 {
            deselectAll(nil)
        } else if !selectedRowIndexes.contains(row) {
            selectRowIndexes([row], byExtendingSelection: false)
        }
        return menu
    }
}

/// Icon, name and, for links, where they point.
final class NameCell: NSTableCellView {
    static let id = NSUserInterfaceItemIdentifier("name")
    private let icon = NSImageView()
    private let title = NSTextField(labelWithString: "")
    private let target = NSTextField(labelWithString: "")
    private var shownPath = ""

    init() {
        super.init(frame: .zero)
        identifier = Self.id
        imageView = icon
        textField = title
        icon.setAccessibilityElement(false)
        title.lineBreakMode = .byTruncatingMiddle
        target.lineBreakMode = .byTruncatingMiddle
        target.textColor = .tertiaryLabelColor
        title.setContentCompressionResistancePriority(.init(400), for: .horizontal)
        target.setContentCompressionResistancePriority(.init(300), for: .horizontal)
        let stack = NSStackView(views: [icon, title, target])
        stack.spacing = 7
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            icon.widthAnchor.constraint(equalToConstant: 18),
            icon.heightAnchor.constraint(equalToConstant: 18),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -2),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func show(_ item: FileItem) {
        shownPath = item.path
        title.stringValue = item.name
        title.textColor = item.isBrokenLink ? .secondaryLabelColor : .labelColor
        target.stringValue = item.linkTarget.map { (item.isBrokenLink ? "⚠︎ missing " : "→ ") + $0 } ?? ""
        target.isHidden = item.linkTarget == nil
        target.setAccessibilityElement(false)
        toolTip = item.name
        icon.alphaValue = item.isHidden || item.isBrokenLink ? 0.5 : 1

        var spoken = item.name
        if item.isBrokenLink { spoken += ", broken link to \(item.linkTarget!)" }
        else if let target = item.linkTarget { spoken += ", link to \(target)" }
        if item.isHidden { spoken += ", hidden" }
        title.setAccessibilityLabel(spoken)

        icon.image = IconProvider.shared.icon(for: item) { [weak self] image in
            if self?.shownPath == item.path { self?.icon.image = image }
        }
    }
}

/// A plain text column: date, size or kind.
final class DetailCell: NSTableCellView {
    private let label = NSTextField(labelWithString: "")

    init(id: NSUserInterfaceItemIdentifier, alignment: NSTextAlignment) {
        super.init(frame: .zero)
        identifier = id
        textField = label
        label.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        label.textColor = .secondaryLabelColor
        label.alignment = alignment
        label.lineBreakMode = .byTruncatingTail
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -2),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func show(_ text: String) { label.stringValue = text }
}
