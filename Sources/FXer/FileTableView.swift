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

    /// Shows these rows as pictures while the table itself is hidden.
    weak var grid: IconGrid?

    override func reloadData() {
        super.reloadData()
        grid?.reloadData()
    }

    override func selectRowIndexes(_ indexes: IndexSet, byExtendingSelection extend: Bool) {
        super.selectRowIndexes(indexes, byExtendingSelection: extend)
        grid?.follow(selection: selectedRowIndexes)
    }

    override func scrollRowToVisible(_ row: Int) {
        if let grid { grid.show(row: row) } else { super.scrollRowToVisible(row) }
    }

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
        let isPlain = event.modifierFlags.isDisjoint(with: [.command, .option, .control, .shift])
        switch event.charactersIgnoringModifiers {
        case "\u{F703}" where isPlain && onFold?(true) == true: break
        case "\u{F702}" where isPlain && onFold?(false) == true: break
        default: if !handle(event) { super.keyDown(with: event) }
        }
    }

    /// The keys that mean the same in every view. False when it is none of them.
    func handle(_ event: NSEvent) -> Bool {
        guard event.modifierFlags.isDisjoint(with: [.command, .option, .control, .shift]) else { return false }
        switch event.charactersIgnoringModifiers {
        case "\r", "\u{3}": Settings.returnRenames ? onRename?() : onOpen?()
        case "\u{1b}": return onCancel?() == true
        case " ": onQuickLook?()
        default: return false
        }
        return true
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
final class NameCell: NSTableCellView, Renaming, Repaintable {
    static let id = NSUserInterfaceItemIdentifier("name")
    private let icon = NSImageView()
    private let title = NSTextField(labelWithString: "")
    private let target = YieldingLabel(labelWithString: "")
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
        let made = NSImageView(image: Pictures.inside)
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
    private var markWidth: NSLayoutConstraint!
    private static let letterWidth: CGFloat = 14
    private var shownPath = ""
    private var editor: NameEditor?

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
        markWidth = mark.widthAnchor.constraint(equalToConstant: Self.letterWidth)
        NSLayoutConstraint.activate([
            icon.widthAnchor.constraint(equalToConstant: Theme.rowIcon),
            icon.heightAnchor.constraint(equalToConstant: Theme.rowIcon),
            line.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
            line.trailingAnchor.constraint(lessThanOrEqualTo: mark.leadingAnchor, constant: -4),
            line.centerYAnchor.constraint(equalTo: centerYAnchor),
            markEnd,
            markWidth,
            mark.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func show(_ item: FileItem, _ decoration: Decoration) {
        shownPath = item.path
        let answer = item.change?.answer
        title.stringValue = (answer?.number ?? "") + item.name + (answer.map { ", " + $0.comment.placeName } ?? "")
        titleColour = item.isBrokenLink || decoration.isIgnored || item.isDeleted ? Theme.secondary : Theme.text
        isStruck = item.isDeleted
        mark.stringValue = answer?.word ?? decoration.change?.letter ?? ""
        markColour = answer?.colour ?? decoration.change.map(Theme.colour) ?? Theme.mark
        mark.font = answer == nil ? Theme.code(11, .bold) : Theme.font(11, .semibold)
        let showsDrop = decoration.change == nil && decoration.hasChangesInside
        // Without a sign, the name has its room.
        markWidth.constant = answer != nil ? ceil(mark.intrinsicContentSize.width) : mark.stringValue.isEmpty && !showsDrop ? 0 : Self.letterWidth
        if showsDrop || hasDrop {
            drop.isHidden = !showsDrop
            drop.toolTip = "Something inside has changed"
        }
        if decoration.leadsOn || hasArrow { arrow.isHidden = !decoration.leadsOn }
        markEnd.constant = decoration.leadsOn ? -12 : -2
        mark.toolTip = answer?.story ?? decoration.change?.word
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
        target.stringValue = answer.map { (item.location.map { "in \($0)  " } ?? "") + "“\($0.comment.text.replacing("\n", with: " "))”" } ?? [original, item.location.map { "in " + $0 }, link].compactMap(\.self).joined(separator: "  ")
        target.lineBreakMode = original == nil && answer == nil ? .byTruncatingMiddle : .byTruncatingTail
        targetColour = item.location == nil ? Theme.tertiary : Theme.secondary
        target.isHidden = target.stringValue.isEmpty
        target.setAccessibilityElement(false)
        toolTip = answer.map { "\($0.comment.path)\n\($0.comment.text)" + ($0.comment.said.map { "\n\nYour agent: \($0)" } ?? "") } ?? (item.change == nil ? item.key : item.change?.path)
        let isCut = FileClipboard.shared.isCut(item.path)
        alphaValue = isCut ? 0.45 : 1
        icon.alphaValue = item.isBrokenLink || item.isDeleted ? 0.4 : decoration.isIgnored || (item.isHidden && !QuietFolders.isUsefulHidden(item.name)) ? 0.55 : 1

        var spoken = (answer?.number ?? "") + item.name
        if item.isBrokenLink { spoken += ", broken link to \(item.linkTarget!)" }
        else if let target = item.linkTarget { spoken += ", link to \(target)" }
        if let location = item.location { spoken += ", in \(location)" }
        if item.isHidden { spoken += ", hidden" }
        if isCut { spoken += ", cut" }
        if let answer { spoken += ", \(answer.comment.placeName), \(answer.comment.text), \(answer.word)" + (answer.comment.said.map { ", your agent: \($0)" } ?? "") } else if let change = decoration.change { spoken += ", " + change.word }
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

    func repaint() {
        if hasDrop { drop.image = Pictures.inside }
        showColours()
    }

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
        let made = NameEditor(title.stringValue, font: title.font) { [weak self] in
            self?.editor = nil
            self?.title.isHidden = false
            self?.target.alphaValue = 1
            done($0)
        }
        let field = made.field
        field.translatesAutoresizingMaskIntoConstraints = false
        addSubview(field)
        NSLayoutConstraint.activate([
            field.leadingAnchor.constraint(equalTo: title.leadingAnchor, constant: -4),
            field.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
            field.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        title.isHidden = true
        target.alphaValue = 0
        editor = made
        made.begin(selecting: length)
    }

    func endEditing(_ name: String?) { editor?.end(name) }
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
