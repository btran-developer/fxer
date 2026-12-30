import AppKit
import FXCore

/// Keeps the columns of the list inside it. When there is no room for all, the kind goes first, then the size, then the date,
/// and they come back with the room. Nothing is ever cut off at the edge.
final class ListColumns {
    private let table: NSTableView
    /// Those that have no place in what is shown, however wide it is.
    var unwanted: Set<ItemOrder.Column> = [] { didSet { if unwanted != oldValue { fit() } } }
    /// How many lines changed, which only a branch knows of every file at once.
    var hasLines = false { didSet { if hasLines != oldValue { fit() } } }
    /// The names have all of the width, also when there is more of it than before. Without a header nobody could make them wider.
    var isFilled = false {
        didSet {
            guard isFilled != oldValue, let name = column(.name) else { return }
            // The least is for somebody who drags the header.
            if isFilled { least = name.minWidth; name.minWidth = 60 } else { name.minWidth = least }
            fit()
        }
    }
    private var least: CGFloat = 0
    private var isFitting = false
    private var observer: (any NSObjectProtocol)?

    init(_ table: NSTableView, in scroll: NSScrollView) {
        self.table = table
        scroll.contentView.postsFrameChangedNotifications = true
        observer = NotificationCenter.default.addObserver(forName: NSView.frameDidChangeNotification, object: scroll.contentView, queue: nil) { [weak self] _ in
            MainActor.assumeIsolated { self?.fit() }
        }
    }

    private func column(_ column: ItemOrder.Column) -> NSTableColumn? { table.tableColumn(withIdentifier: .init(column.rawValue)) }

    private func fit() {
        // At both ends of a row there is some room that belongs to no column.
        guard !isFitting, let name = column(.name), let total = table.enclosingScrollView.map({ $0.contentSize.width - 20 }), total > (isFilled ? 60 : ListFit.name) else { return }
        isFitting = true
        defer { isFitting = false }
        let gap = table.intercellSpacing.width
        let lines = table.tableColumn(withIdentifier: LinesCell.columnID)
        if let lines, lines.isHidden == hasLines { lines.isHidden = !hasLines }
        let taken = hasLines ? (lines?.width ?? 0) + gap : 0
        let others = ListFit.order.filter { !unwanted.contains($0) }.compactMap { id in column(id).map { (id, $0.width + gap) } }
        let shown = ListFit.shown(others, in: total - gap - taken)
        var isChanged = false
        for id in ListFit.order { if let column = column(id), column.isHidden == shown.contains(id) { column.isHidden.toggle(); isChanged = true } }
        let left = total - gap - taken - others.filter { shown.contains($0.0) }.map(\.1).reduce(0, +)
        // Somebody may have made the names narrower. That stays as long as the same columns are there.
        if isChanged || isFilled || name.width > left { name.width = max(left, name.minWidth) }
    }
}
