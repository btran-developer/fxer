import AppKit
import FXCore

/// The list itself: a table that also understands Return, Space and right-click the way Finder users expect.
final class FileTableView: NSTableView {
    var onOpen: (() -> Void)?
    var onQuickLook: (() -> Void)?
    var onRename: (() -> Void)?
    /// Returns false when there was nothing to cancel.
    var onCancel: (() -> Bool)?
    /// Whether a point is on the visible name of a row.
    var isOnName: ((NSPoint, Int) -> Bool)?
    var onDragEnd: (() -> Void)?

    private var slowClick: Task<Void, Never>?

    /// A second, unhurried click on the name of the selected item renames it, as in Finder.
    override func mouseDown(with event: NSEvent) {
        slowClick?.cancel()
        let point = convert(event.locationInWindow, from: nil)
        let row = row(at: point)
        let isCandidate = event.clickCount == 1 && row >= 0 && selectedRowIndexes == [row]
            && event.modifierFlags.isDisjoint(with: [.command, .shift, .option, .control])
            && window?.firstResponder === self && isOnName?(point, row) == true
        let before = NSEvent.mouseLocation
        super.mouseDown(with: event) // Returns when the button is up, or a drag has begun.
        let after = NSEvent.mouseLocation
        guard isCandidate, NSEvent.pressedMouseButtons & 1 == 0, hypot(after.x - before.x, after.y - before.y) < 4 else { return }
        slowClick = Task {
            try? await Task.sleep(for: .seconds(NSEvent.doubleClickInterval))
            if !Task.isCancelled, selectedRowIndexes == [row] { onRename?() }
        }
    }

    override func draggingExited(_ sender: (any NSDraggingInfo)?) {
        super.draggingExited(sender)
        onDragEnd?()
    }

    override func draggingEnded(_ sender: any NSDraggingInfo) {
        super.draggingEnded(sender)
        onDragEnd?()
    }

    override func keyDown(with event: NSEvent) {
        slowClick?.cancel()
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        switch event.charactersIgnoringModifiers {
        case "\r" where modifiers.isEmpty, "\u{3}" where modifiers.isEmpty: Settings.returnRenames ? onRename?() : onOpen?()
        case "\u{1b}" where modifiers.isEmpty: if onCancel?() != true { super.keyDown(with: event) }
        case " " where modifiers.isEmpty: onQuickLook?()
        default: super.keyDown(with: event)
        }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        window?.makeFirstResponder(self)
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
final class NameCell: NSTableCellView, NSTextFieldDelegate {
    static let id = NSUserInterfaceItemIdentifier("name")
    private let icon = NSImageView()
    private let title = NSTextField(labelWithString: "")
    private let target = NSTextField(labelWithString: "")
    private var shownPath = ""
    private var editor: NSTextField?
    private var onEdited: ((String?) -> Void)?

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
        let link = item.linkTarget.map { (item.isBrokenLink ? "⚠︎ missing " : "→ ") + $0 }
        target.stringValue = [item.location.map { "in " + $0 }, link].compactMap(\.self).joined(separator: "  ")
        target.textColor = item.location == nil ? .tertiaryLabelColor : .secondaryLabelColor
        target.isHidden = target.stringValue.isEmpty
        target.setAccessibilityElement(false)
        toolTip = item.key
        let isCut = FileClipboard.shared.isCut(item.path)
        alphaValue = isCut ? 0.45 : 1
        icon.alphaValue = item.isHidden || item.isBrokenLink ? 0.5 : 1

        var spoken = item.name
        if item.isBrokenLink { spoken += ", broken link to \(item.linkTarget!)" }
        else if let target = item.linkTarget { spoken += ", link to \(target)" }
        if let location = item.location { spoken += ", in \(location)" }
        if item.isHidden { spoken += ", hidden" }
        if isCut { spoken += ", cut" }
        title.setAccessibilityLabel(spoken)

        icon.image = IconProvider.shared.icon(for: item) { [weak self] image in
            if self?.shownPath == item.path { self?.icon.image = image }
        }
    }

    // MARK: Renaming

    func isOnName(_ point: NSPoint) -> Bool { title.convert(title.bounds, to: self).insetBy(dx: -3, dy: -4).contains(point) }

    /// Puts a text field over the name. `done` gets the new name once, or nil when cancelled.
    func edit(selecting length: Int, done: @escaping (String?) -> Void) {
        endEditing(nil)
        let field = NSTextField(string: title.stringValue)
        field.font = title.font
        field.cell?.isScrollable = true
        field.cell?.wraps = false
        field.delegate = self
        field.setAccessibilityLabel("New name")
        field.translatesAutoresizingMaskIntoConstraints = false
        addSubview(field)
        NSLayoutConstraint.activate([
            field.leadingAnchor.constraint(equalTo: title.leadingAnchor, constant: -4),
            field.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
            field.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        title.isHidden = true
        target.alphaValue = 0
        editor = field
        onEdited = done
        window?.makeFirstResponder(field)
        field.currentEditor()?.selectedRange = NSRange(location: 0, length: length)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
        switch command {
        case #selector(NSResponder.insertNewline(_:)), #selector(NSResponder.insertTab(_:)): endEditing(textView.string)
        case #selector(NSResponder.cancelOperation(_:)): endEditing(nil)
        default: return false
        }
        return true
    }

    /// Clicking elsewhere keeps what was typed, as in Finder.
    func controlTextDidEndEditing(_ notification: Notification) { endEditing(editor?.stringValue) }

    func endEditing(_ name: String?) {
        guard let field = editor, let done = onEdited else { return }
        // Cleared first: removing the field reports the end of editing once more.
        editor = nil
        onEdited = nil
        title.isHidden = false
        target.alphaValue = 1
        let hadFocus = field.currentEditor() != nil
        field.removeFromSuperview()
        if hadFocus, let table = sequence(first: superview, next: { $0?.superview }).first(where: { $0 is NSTableView }) {
            window?.makeFirstResponder(table)
        }
        done(name)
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
