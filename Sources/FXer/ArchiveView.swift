import AppKit
import FXCore

/// What is in an archive, as a quiet tree. It can be looked at and scrolled, nothing more: Extract is for the rest.
final class ArchiveView: NSView, NSTableViewDataSource, NSTableViewDelegate {
    let table = NSTableView()
    private let scroll = QuietScrollView()
    private var rows: [ArchiveListing.Row] = []
    private var isCut = false

    init() {
        super.init(frame: .zero)
        table.style = .plain
        table.headerView = nil
        table.rowHeight = Theme.archiveRow
        table.intercellSpacing = .zero
        table.backgroundColor = Theme.page
        table.selectionHighlightStyle = .none
        table.addTableColumn(NSTableColumn(identifier: .init("entry")))
        table.dataSource = self
        table.delegate = self
        table.setAccessibilityLabel("Contents of the archive")
        scroll.documentView = table
        scroll.drawsBackground = true
        scroll.backgroundColor = Theme.page
        scroll.automaticallyAdjustsContentInsets = false
        scroll.contentInsets = NSEdgeInsets(top: 8, left: 0, bottom: 8, right: 0)
        scroll.translatesAutoresizingMaskIntoConstraints = false
        addSubview(scroll)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: topAnchor), scroll.bottomAnchor.constraint(equalTo: bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: leadingAnchor), scroll.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func show(_ listing: ArchiveListing, keepsPlace: Bool) {
        rows = listing.rows
        isCut = listing.isCut
        table.reloadData()
        if !keepsPlace { scroll.contentView.scroll(to: NSPoint(x: 0, y: -8)) }
    }

    func numberOfRows(in tableView: NSTableView) -> Int { rows.isEmpty ? 1 : rows.count + (isCut ? 1 : 0) }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let cell = tableView.makeView(withIdentifier: ArchiveCell.id, owner: nil) as? ArchiveCell ?? ArchiveCell()
        Repainting.returning(cell)
        if rows.indices.contains(row) { cell.show(rows[row]) } else { cell.say(rows.isEmpty ? "Nothing in here" : "And more") }
        return cell
    }
}

private final class ArchiveCell: NSTableCellView {
    static let id = NSUserInterfaceItemIdentifier("entry")
    private let icon = NSImageView()
    private let name = NSTextField(labelWithString: "")
    private let size = NSTextField(labelWithString: "")
    private var indent: NSLayoutConstraint!

    init() {
        super.init(frame: .zero)
        identifier = Self.id
        name.font = Theme.font(12.5)
        name.lineBreakMode = .byTruncatingMiddle
        name.setContentCompressionResistancePriority(.init(300), for: .horizontal)
        size.font = Theme.digits(11.5)
        size.textColor = Theme.secondary
        icon.setAccessibilityElement(false)
        for view in [icon, name, size] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
            view.centerYAnchor.constraint(equalTo: centerYAnchor).isActive = true
        }
        indent = icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14)
        NSLayoutConstraint.activate([
            indent, icon.widthAnchor.constraint(equalToConstant: 16), icon.heightAnchor.constraint(equalToConstant: 16),
            name.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 6),
            name.trailingAnchor.constraint(lessThanOrEqualTo: size.leadingAnchor, constant: -10),
            size.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func show(_ row: ArchiveListing.Row) {
        // Very deep ones stay in view.
        indent.constant = 14 + CGFloat(min(row.depth, 12)) * 16
        icon.isHidden = false
        icon.image = row.isFolder ? Pictures.folder : IconProvider.shared.icon(named: row.name)
        name.stringValue = row.name
        name.textColor = Theme.text
        size.stringValue = row.size.map { $0.formatted(.byteCount(style: .file)) } ?? ""
        name.setAccessibilityLabel(row.name + (row.isFolder ? ", folder" : ""))
    }

    func say(_ text: String) {
        indent.constant = 14
        icon.isHidden = true
        name.stringValue = text
        name.textColor = Theme.secondary
        size.stringValue = ""
        name.setAccessibilityLabel(text)
    }
}
