import AppKit
import FXCore

/// The list itself: a table that also understands Return, Space and right-click the way Finder users expect.
final class FileTableView: NSTableView {
    weak var pane: Pane?
    var onOpen: (() -> Void)?
    var onQuickLook: (() -> Void)?
    var onRename: (() -> Void)?
    /// Returns false when there was nothing to cancel.
    var onCancel: (() -> Bool)?
    /// Whether a point is on the visible name of a row.
    var isOnName: ((NSPoint, Int) -> Bool)?
    var onDragEnd: (() -> Void)?
    /// Right and left arrow. Returns false when they mean nothing here.
    var onFold: ((Bool) -> Bool)?
    /// It got the keyboard, by a click or otherwise.
    var onFocus: (() -> Void)?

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

    override func becomeFirstResponder() -> Bool {
        defer { onFocus?() }
        return super.becomeFirstResponder()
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
        case "\u{F703}" where modifiers.isEmpty: if onFold?(true) != true { super.keyDown(with: event) }
        case "\u{F702}" where modifiers.isEmpty: if onFold?(false) != true { super.keyDown(with: event) }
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
    /// Made for the few rows that need it.
    private lazy var stack: StackPill = {
        let made = StackPill()
        line.insertArrangedSubview(made, at: 2)
        made.heightAnchor.constraint(equalToConstant: 14).isActive = true
        hasStack = true
        return made
    }()
    private var hasStack = false
    private let line = NSStackView()
    private lazy var arrow: NSImageView = {
        let made = NSImageView(image: NSImage(systemSymbolName: Theme.Icon.next, accessibilityDescription: nil)!)
        made.symbolConfiguration = .init(pointSize: 8.5, weight: .semibold)
        made.setAccessibilityElement(false)
        made.translatesAutoresizingMaskIntoConstraints = false
        addSubview(made)
        NSLayoutConstraint.activate([made.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -1), made.centerYAnchor.constraint(equalTo: centerYAnchor)])
        hasArrow = true
        return made
    }()
    private var hasArrow = false
    private var markEnd: NSLayoutConstraint!
    private var markColour = Theme.text
    private var titleColour = Theme.text, targetColour = Theme.tertiary
    /// Something inside has changed.
    private lazy var drop: NSImageView = {
        let made = NSImageView(image: NSImage(systemSymbolName: Theme.Icon.drop, accessibilityDescription: nil)!)
        made.symbolConfiguration = .init(pointSize: 8.5, weight: .regular)
        made.setAccessibilityElement(false)
        made.translatesAutoresizingMaskIntoConstraints = false
        addSubview(made)
        NSLayoutConstraint.activate([made.centerXAnchor.constraint(equalTo: mark.centerXAnchor), made.centerYAnchor.constraint(equalTo: centerYAnchor)])
        hasDrop = true
        return made
    }()
    private var hasDrop = false
    /// The letter git gives it, such as `M`.
    private let mark = NSTextField(labelWithString: "")
    private var shownPath = ""
    private var editor: NSTextField?
    private var onEdited: ((String?) -> Void)?

    struct Decoration: Equatable {
        var change: ChangeKind?
        var hasChangesInside = false
        var isIgnored = false
        var mayHaveStack = false
        /// In columns: there is more to the right.
        var leadsOn = false
    }

    init() {
        super.init(frame: .zero)
        identifier = Self.id
        imageView = icon
        textField = title
        icon.setAccessibilityElement(false)
        title.lineBreakMode = .byTruncatingMiddle
        target.lineBreakMode = .byTruncatingMiddle
        target.textColor = Theme.tertiary
        title.setContentCompressionResistancePriority(.init(400), for: .horizontal)
        target.setContentCompressionResistancePriority(.init(300), for: .horizontal)
        mark.font = Theme.code(11, .bold)
        mark.alignment = .center
        mark.translatesAutoresizingMaskIntoConstraints = false
        addSubview(mark)
        line.setViews([icon, title, target], in: .leading)
        line.spacing = Theme.rowGap
        line.translatesAutoresizingMaskIntoConstraints = false
        addSubview(line)
        markEnd = mark.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -2)
        NSLayoutConstraint.activate([
            icon.widthAnchor.constraint(equalToConstant: Theme.rowIcon),
            icon.heightAnchor.constraint(equalToConstant: Theme.rowIcon),
            line.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
            line.trailingAnchor.constraint(lessThanOrEqualTo: mark.leadingAnchor, constant: -4),
            line.centerYAnchor.constraint(equalTo: centerYAnchor),
            markEnd,
            mark.widthAnchor.constraint(equalToConstant: 14),
            mark.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func show(_ item: FileItem, _ decoration: Decoration) {
        shownPath = item.path
        title.stringValue = item.name
        titleColour = item.isBrokenLink || decoration.isIgnored || item.isDeleted ? Theme.secondary : Theme.text
        isStruck = item.isDeleted
        mark.stringValue = decoration.change?.letter ?? ""
        markColour = decoration.change.map(Theme.colour) ?? Theme.mark
        let showsDrop = decoration.change == nil && decoration.hasChangesInside
        if showsDrop || hasDrop {
            drop.isHidden = !showsDrop
            drop.toolTip = "Something inside has changed"
        }
        if decoration.leadsOn || hasArrow { arrow.isHidden = !decoration.leadsOn }
        markEnd.constant = decoration.leadsOn ? -12 : -2
        mark.toolTip = decoration.change?.word
        mark.setAccessibilityElement(false)
        showStack([])
        if decoration.mayHaveStack {
            showStack(StackMarks.shared.stacks(of: item) { [weak self] stacks in
                if self?.shownPath == item.path { self?.showStack(stacks) }
            })
        }
        let original = item.change?.original.map { old in
            // In the same folder, its old name says it all.
            "was " + (PathTools.parent(of: "/" + old) == PathTools.parent(of: "/" + (item.change?.path ?? "")) ? PathTools.name(of: old) : old)
        }
        let link = item.linkTarget.map { (item.isBrokenLink ? "⚠︎ missing " : "→ ") + $0 }
        target.stringValue = [original, item.location.map { "in " + $0 }, link].compactMap(\.self).joined(separator: "  ")
        target.lineBreakMode = original == nil ? .byTruncatingMiddle : .byTruncatingTail
        targetColour = item.location == nil ? Theme.tertiary : Theme.secondary
        target.isHidden = target.stringValue.isEmpty
        target.setAccessibilityElement(false)
        toolTip = item.key
        let isCut = FileClipboard.shared.isCut(item.path)
        alphaValue = isCut ? 0.45 : 1
        icon.alphaValue = item.isBrokenLink || item.isDeleted ? 0.4 : decoration.isIgnored || (item.isHidden && !QuietFolders.isUsefulHidden(item.name)) ? 0.55 : 1

        var spoken = item.name
        if item.isBrokenLink { spoken += ", broken link to \(item.linkTarget!)" }
        else if let target = item.linkTarget { spoken += ", link to \(target)" }
        if let location = item.location { spoken += ", in \(location)" }
        if item.isHidden { spoken += ", hidden" }
        if isCut { spoken += ", cut" }
        if let change = decoration.change { spoken += ", " + change.word }
        if decoration.hasChangesInside { spoken += ", something inside has changed" }
        if decoration.isIgnored { spoken += ", ignored by git" }
        title.setAccessibilityLabel(spoken)

        icon.image = IconProvider.shared.icon(for: item) { [weak self] image in
            guard let self, shownPath == item.path else { return }
            // The lighter folder stays in a chosen row.
            icon.image = image === Pictures.folder && backgroundStyle == .emphasized ? Pictures.chosenFolder : image
        }
        showColours()
    }

    /// White on the blue of a selected row, where no other colour can be read.
    override var backgroundStyle: NSView.BackgroundStyle { didSet { showColours() } }

    private var isStruck = false

    private func showColours() {
        let isOnBlue = backgroundStyle == .emphasized
        // Setting a colour draws the text again, even when it is the same one.
        func ink(_ label: NSTextField, _ colour: NSColor) { if label.textColor !== colour { label.textColor = colour } }
        ink(title, isOnBlue ? Theme.onAccent : titleColour)
        if !target.isHidden { ink(target, isOnBlue ? Theme.onAccentSecondary : targetColour) }
        if isStruck {
            title.attributedStringValue = NSAttributedString(string: title.stringValue, attributes: [
                .strikethroughStyle: NSUnderlineStyle.single.rawValue, .foregroundColor: isOnBlue ? Theme.onAccent : titleColour, .font: title.font!,
            ])
        }
        if hasDrop { drop.contentTintColor = isOnBlue ? Theme.onAccent : Theme.mark }
        if isOnBlue, icon.image === Pictures.folder { icon.image = Pictures.chosenFolder }
        if !isOnBlue, icon.image === Pictures.chosenFolder { icon.image = Pictures.folder }
        if !mark.stringValue.isEmpty { ink(mark, isOnBlue ? Theme.onAccent : markColour) }
        if hasStack { stack.isOnBlue = isOnBlue }
        if hasArrow { arrow.contentTintColor = isOnBlue ? Theme.onAccent : Theme.secondary }
    }

    private func showStack(_ stacks: [Stack]) {
        let languages = stacks.filter { $0.mark != nil }
        guard let first = languages.first else {
            if hasStack { stack.isHidden = true }
            return
        }
        stack.isHidden = false
        stack.isOnBlue = backgroundStyle == .emphasized
        stack.show(first.mark!, Theme.colour(of: first.family), others: languages.count - 1)
        stack.toolTip = stacks.map(\.title).joined(separator: ", ")
        stack.setAccessibilityLabel(languages.map(\.title).formatted(.list(type: .and)) + " project")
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
        label.font = Theme.digits(12)
        label.textColor = Theme.secondary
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

    override var backgroundStyle: NSView.BackgroundStyle {
        didSet {
            // Setting a colour draws the text again, even when it is the same one.
            let ink = backgroundStyle == .emphasized ? Theme.onAccentSecondary : Theme.secondary
            if label.textColor !== ink { label.textColor = ink }
        }
    }

    func show(_ text: String) { label.stringValue = text }
}
