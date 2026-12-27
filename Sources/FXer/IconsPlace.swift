import AppKit
import FXCore

/// The icon view's place in the window: it lies where the list is, and the two take turns. The list keeps the rows and the selection.
final class IconsPlace: NSObject {
    private let model: BrowserModel
    private let whole: Pane
    private let drops: DropHandler
    var onToggleQuiet: (() -> Void)?
    var onDrop: ((Request) -> Void)?
    /// The same rows as pictures, made when somebody first wants them.
    private(set) lazy var grid = makeGrid()
    private(set) var isShown = false

    init(_ model: BrowserModel, over whole: Pane, drops: DropHandler) {
        self.model = model
        self.whole = whole
        self.drops = drops
    }

    private func makeGrid() -> IconGrid {
        let made = IconGrid(for: whole.table)
        made.decoration = { [weak self] in self?.whole.decoration(for: $0) ?? .init() }
        made.quietText = { [weak self] in
            guard let self else { return ("", "", false) }
            return (whole.quietText(isShort: true), whole.quietNames, whole.isQuietExpanded)
        }
        made.onQuiet = { [weak self] in self?.onToggleQuiet?() }
        made.validate = { [weak self] info, row in
            guard let self, model.phase == .ready, model.changes == nil else { return [] }
            let folder = path(ofRow: row) ?? whole.path
            return drops.validate(info, onto: folder, springs: folder != whole.path)
        }
        made.accept = { [weak self] info, row in
            guard let self, model.phase == .ready, let request = drops.accept(info, onto: path(ofRow: row) ?? whole.path) else { return false }
            onDrop?(request)
            return true
        }
        NotificationCenter.default.addObserver(self, selector: #selector(iconSizeDidChange), name: Settings.iconSizeDidChange, object: nil)
        guard let view = whole.superview else { return made }
        let scroll = made.scroll
        scroll.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scroll, positioned: .above, relativeTo: whole)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: whole.topAnchor), scroll.bottomAnchor.constraint(equalTo: whole.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: whole.leadingAnchor), scroll.trailingAnchor.constraint(equalTo: whole.trailingAnchor),
        ])
        view.layoutSubtreeIfNeeded()
        return made
    }

    private func path(ofRow row: Int?) -> String? { row.flatMap { whole.rows.indices.contains($0) ? whole.rows[$0].item?.path : nil } }

    /// What was at the top stays there while the pictures grow.
    @objc private func iconSizeDidChange() {
        guard isShown else { return grid.resize() }
        let anchor = grid.scrollAnchor(in: whole.rows)
        grid.resize()
        grid.layoutSubtreeIfNeeded()
        grid.restore(anchor, in: whole.rows)
    }

    func show(_ shows: Bool) {
        guard shows != isShown else { return }
        // Asked for before it counts as shown, or making it would ask for itself.
        let grid = grid
        isShown = shows
        grid.scroll.isHidden = !shows
        whole.table.grid = shows ? grid : nil
        whole.isHidden = shows
        if shows {
            grid.resize()
            grid.reloadData()
            grid.follow(selection: whole.table.selectedRowIndexes)
            grid.setAccessibilityLabel("Files in \(PathTools.name(of: model.path))")
        } else {
            // It was hidden, and may be scrolled anywhere.
            let chosen = whole.table.selectedRowIndexes
            whole.table.reloadData()
            whole.table.selectRowIndexes(chosen, byExtendingSelection: false)
        }
        whole.window?.recalculateKeyViewLoop()
    }
}
