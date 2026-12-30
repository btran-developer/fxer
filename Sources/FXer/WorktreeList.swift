import AppKit
import FXCore

/// Every worktree of a project, the ones used last first, to search by typing.
final class WorktreeList: SearchPanel {
    var onPick: ((Worktree) -> Void)?

    private var all: [Worktree] = [], used: [String: Date] = [:], labels: [String: String] = [:]
    /// What the text leaves.
    private(set) var rows: [Worktree] = []
    private(set) var counts = WorktreeCounts()

    init() { super.init("Worktrees", placeholder: "Branch or folder of a worktree", hints: "↩ Go There    esc Close") }

    func show(_ trees: [Worktree], used: [String: Date], over window: NSWindow) {
        fill(trees, used: used)
        show(over: window)
    }

    /// Without the window, which a test doesn't show.
    func fill(_ trees: [Worktree], used: [String: Date]) {
        counts.stop()
        counts = WorktreeCounts()
        counts.onCount = { [weak self] path, _ in self?.redraw(path) }
        all = WorktreeChoice.byUse(trees, used: used)
        self.used = used
        labels = WorktreeChoice.labels(all, most: 48)
        field.stringValue = ""
        search()
    }

    override func close() {
        counts.stop()
        super.close()
    }

    /// Every word somewhere in the branch or the place, in any order.
    override func search() {
        let words = field.stringValue.split(separator: " ")
        rows = all.filter { tree in
            let text = tree.checkedOut + " " + tree.path
            return words.allSatisfy { text.range(of: $0, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
        }
        status.stringValue = rows.count == all.count ? "\(all.count.formatted()) worktrees, the ones used last first" : rows.isEmpty ? "No worktree is called that" : "\(rows.count.formatted()) of \(all.count.formatted()) worktrees"
        // Return goes somewhere else, so the one somebody is in isn't the first choice.
        reload(selecting: rows.firstIndex { !$0.isCurrent } ?? rows.indices.first)
    }

    override func rowsShown(_ shown: Range<Int>) { counts.want(shown.map { rows[$0].path }) }

    private func redraw(_ path: String) {
        guard let row = rows.firstIndex(where: { $0.path == path }), let cell = table.view(atColumn: 0, row: row, makeIfNecessary: false) as? PaletteCell else { return }
        write(rows[row], on: cell)
    }

    override func choose(_ row: Int) {
        let tree = rows[row]
        close()
        onPick?(tree)
    }

    // MARK: Rows

    override var rowCount: Int { rows.count }

    override func view(ofRow row: Int) -> NSView? {
        let cell = cell
        write(rows[row], on: cell)
        return cell
    }

    private func write(_ tree: Worktree, on cell: PaletteCell) {
        let when = used[tree.path].map { $0.formatted(.relative(presentation: .named)) }
        cell.show(labels[tree.path] ?? tree.name, detail: SmallFile.displayable(tree.location), trailing: [counts.known[tree.path] ?? "…", when].compactMap(\.self).joined(separator: "  ·  "),
                  isTicked: tree.isCurrent, help: tree.explained(used[tree.path]))
    }
}
