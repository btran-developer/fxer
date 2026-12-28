import AppKit
import FXCore

extension NSTextField {
    /// Puts a line of text so that the middle of its capital letters is at `middle`: that is where an icon or a bar beside it has its own.
    /// Two sizes of type then look as if they were on one line.
    func place(x: CGFloat, width: CGFloat, middle: CGFloat, baseline: CGFloat? = nil) {
        let size = intrinsicContentSize, capital = font?.capHeight ?? 0
        let below = baseline ?? (middle + capital / 2)
        frame = frame(forAlignmentRect: NSRect(x: x, y: ((below - firstBaselineOffsetFromTop) * 2).rounded() / 2, width: max(0, width), height: size.height))
    }

    /// How much room its words take.
    var wantedWidth: CGFloat { ceil(intrinsicContentSize.width) }
}

/// The table of the kinds, and the one of the places.
final class StorageTable: NSTableView {
    var onOpen: (() -> Void)?
    var onQuickLook: (() -> Void)?
    /// Returns false when there was nothing to let go.
    var onCancel: (() -> Bool)?
    /// A click on the row that is chosen already lets go of it.
    var clickLetsGo = false

    init(_ name: String) {
        super.init(frame: .zero)
        style = .plain
        headerView = nil
        rowHeight = Theme.storageRow
        intercellSpacing = .zero
        backgroundColor = Theme.page
        focusRingType = .none
        allowsEmptySelection = true
        addTableColumn(NSTableColumn(identifier: .init(name)))
        columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        target = self
        doubleAction = #selector(opened)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    @objc private func opened() { if clickedRow >= 0, !clickLetsGo { onOpen?() } }

    override func mouseDown(with event: NSEvent) {
        let row = row(at: convert(event.locationInWindow, from: nil))
        let letsGo = clickLetsGo && row >= 0 && selectedRowIndexes == [row] && event.clickCount == 1
        super.mouseDown(with: event)
        if letsGo { deselectAll(nil) }
    }

    /// For what is chosen, so the row below the pointer is chosen first, as in the list.
    override func menu(for event: NSEvent) -> NSMenu? {
        guard menu != nil else { return nil }
        window?.makeFirstResponder(self)
        let row = row(at: convert(event.locationInWindow, from: nil))
        guard row >= 0, delegate?.tableView?(self, shouldSelectRow: row) != false else { deselectAll(nil); return menu }
        if !selectedRowIndexes.contains(row) { selectRowIndexes([row], byExtendingSelection: false) }
        return menu
    }

    override func keyDown(with event: NSEvent) {
        guard event.modifierFlags.isDisjoint(with: [.command, .option, .control, .shift]) else { return super.keyDown(with: event) }
        switch event.charactersIgnoringModifiers {
        case "\r", "\u{3}": onOpen?()
        case " " where onQuickLook != nil: onQuickLook?()
        case "\u{1b}" where onCancel?() == true: break
        default: super.keyDown(with: event)
        }
    }
}

/// A row of either table, placed by hand so that everything in it is on one line.
final class StorageCell: NSTableCellView, Repaintable {
    static let id = NSUserInterfaceItemIdentifier("storage")
    let swatch = Swatch(), icon = NSImageView(), bar = RowBar()
    let name = NSTextField(labelWithString: ""), detail = NSTextField(labelWithString: ""), size = NSTextField(labelWithString: "")
    /// Room for the longest number, and for the longest bar.
    private var sizeWidth: CGFloat = 0, barWidth: CGFloat = 0, hasIcon = false
    var margin: CGFloat = 0, gap: CGFloat = 0
    private var shownPath = ""

    init() {
        super.init(frame: .zero)
        identifier = Self.id
        name.font = Theme.font(13)
        name.lineBreakMode = .byTruncatingMiddle
        detail.font = Theme.font(12)
        detail.lineBreakMode = .byTruncatingMiddle
        size.font = Theme.digits(12)
        size.alignment = .right
        for view in [swatch, icon, name, detail, bar, size] { addSubview(view) }
        for view in [swatch, icon, detail, bar, size] as [NSView] { view.setAccessibilityElement(false) }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    /// Pictures with a made-up count have files that are nowhere.
    static var picture: (FileItem, @escaping (NSImage) -> Void) -> NSImage = { IconProvider.shared.icon(for: $0, whenReady: $1) }

    func show(kind: StorageKind, size bytes: Int64, sizeWidth: CGFloat) {
        write(kind.title, "", bytes, sizeWidth: sizeWidth, bar: 0)
        swatch.kind = kind
        (swatch.isHidden, icon.isHidden, hasIcon) = (false, true, false)
        toolTip = "\(kind.title), \(size.stringValue)"
        name.setAccessibilityLabel(toolTip)
    }

    /// How much room a row's name wants, with the folder it is in.
    static func nameWidth(_ row: StorageCount.Row, in folder: String) -> CGFloat {
        func width(_ text: String, _ size: CGFloat) -> CGFloat { ceil((text as NSString).size(withAttributes: [.font: Theme.font(size)]).width) + 5 }
        return width(SmallFile.displayable(row.name), 13) + (folder.isEmpty ? 0 : 8 + width("in " + SmallFile.displayable(folder), 12))
    }

    /// - Parameter share: of the largest there is.
    func show(_ row: StorageCount.Row, in folder: String, share: Double, sizeWidth: CGFloat, bar width: CGFloat) {
        let title = SmallFile.displayable(row.name)
        write(title, folder.isEmpty ? "" : "in " + SmallFile.displayable(folder), row.size, sizeWidth: sizeWidth, bar: width)
        let parts = row.kind.map { [(kind: $0, size: row.size)] } ?? row.sizes.parts
        bar.show(parts, share: share)
        shownPath = row.path
        (swatch.isHidden, icon.isHidden, hasIcon) = (true, false, true)
        icon.image = Self.picture(StorageView.item(row)) { [weak self] image in
            guard let self, shownPath == row.path else { return }
            icon.image = image
            showColours()
        }
        // All that goes with it into the Trash, also what is of other kinds.
        let inside = row.sizes.parts.map { "\($0.kind.title) \(StorageView.words($0.size))" }
        toolTip = ([row.path] + inside).joined(separator: "\n")
        name.setAccessibilityLabel(([title + (detail.stringValue.isEmpty ? "" : ", " + detail.stringValue), size.stringValue] + (row.kind == nil ? inside : [])).joined(separator: ", "))
        showColours()
    }

    func show(_ rest: StorageCount.Smaller, isOfKind: Bool, share: Double, sizeWidth: CGFloat, bar width: CGFloat) {
        write(rest.count == 1 ? (isOfKind ? "1 smaller one" : "1 smaller place") : rest.count.formatted() + (isOfKind ? " smaller ones" : " smaller places"), "", rest.size, sizeWidth: sizeWidth, bar: width)
        bar.show(rest.sizes.parts, share: share)
        shownPath = ""
        (swatch.isHidden, icon.isHidden, hasIcon) = (true, true, true)
        toolTip = "\(name.stringValue), \(size.stringValue)"
        name.setAccessibilityLabel(toolTip)
    }

    private func write(_ title: String, _ more: String, _ bytes: Int64, sizeWidth: CGFloat, bar width: CGFloat) {
        name.stringValue = title
        detail.stringValue = more
        size.stringValue = StorageView.words(bytes)
        (self.sizeWidth, barWidth) = (sizeWidth, width)
        bar.isHidden = width == 0
        needsLayout = true
        showColours()
    }

    override func layout() {
        super.layout()
        let middle = bounds.midY
        var end = bounds.width - margin - sizeWidth - gap
        if barWidth > 0 {
            bar.frame = NSRect(x: end - barWidth, y: middle - Theme.storageRowBar / 2, width: barWidth, height: Theme.storageRowBar).insetBy(dx: -RowBar.edge, dy: -RowBar.edge)
            end -= barWidth + gap
        }
        let side = hasIcon ? Theme.rowIcon : Theme.swatch, from = margin + side + (hasIcon ? Theme.rowGap : 9)
        icon.frame = NSRect(x: margin, y: middle - Theme.rowIcon / 2, width: Theme.rowIcon, height: Theme.rowIcon)
        swatch.frame = NSRect(x: margin, y: middle - Theme.swatch / 2, width: Theme.swatch, height: Theme.swatch).insetBy(dx: -1.5, dy: -1.5)
        let room = max(0, end - from), wanted = min(room, name.wantedWidth), left = room - wanted - 8
        // A few letters of a folder's name say nothing.
        detail.isHidden = detail.stringValue.isEmpty || left < min(48, detail.wantedWidth)
        name.place(x: from, width: wanted, middle: middle)
        // Words of two sizes stand on the same line.
        if !detail.isHidden { detail.place(x: from + wanted + 8, width: min(left, detail.wantedWidth), middle: middle, baseline: middle + (name.font?.capHeight ?? 0) / 2) }
        size.place(x: bounds.width - margin - sizeWidth, width: sizeWidth, middle: middle, baseline: middle + (name.font?.capHeight ?? 0) / 2)
    }

    override var backgroundStyle: NSView.BackgroundStyle { didSet { showColours() } }
    func repaint() { showColours() }

    private func showColours() {
        let isOnAccent = backgroundStyle == .emphasized
        name.textColor = isOnAccent ? Theme.onAccent : Theme.text
        detail.textColor = isOnAccent ? Theme.onAccentSecondary : Theme.secondary
        size.textColor = isOnAccent ? Theme.onAccentSecondary : Theme.secondary
        (swatch.isOnAccent, bar.isOnAccent) = (isOnAccent, isOnAccent)
        if isOnAccent, icon.image === Pictures.folder { icon.image = Pictures.chosenFolder }
        if !isOnAccent, icon.image === Pictures.chosenFolder { icon.image = Pictures.folder }
    }
}
