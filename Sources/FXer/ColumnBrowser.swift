import AppKit
import FXCore

/// What the columns need from the place they are in. They know nothing else of it.
protocol ColumnsHost: AnyObject {
    /// Where the work happens.
    var active: Pane { get set }
    /// The files have the keyboard, in whichever column.
    var hasFocus: Bool { get }
    /// A file is already shown beside the list.
    var isFilePreviewed: Bool { get }
    /// Makes the tables lead to the same actions as those of the list.
    func setUp(_ pane: Pane)
    func makeRows(_ pane: Pane) -> [ListRow]
    /// The columns take the place of whatever showed the rows.
    func makeRoomForColumns()
    func endRenaming()
    func clearMessage()
}

/// The columns: which folders are side by side, what is beside the one in use, and the way between them. How wide each is, `ColumnsView` decides.
final class ColumnBrowser {
    let view = ColumnsView()
    let preview = PreviewView(isColumn: true)
    private let model: BrowserModel
    private weak var host: (any ColumnsHost)?
    /// Where the columns began when a list last took their place.
    private var firstColumn: String?
    private var nextTask: Task<Void, Never>?

    init(_ model: BrowserModel, in host: any ColumnsHost) {
        self.model = model
        self.host = host
    }

    var panes: [Pane] { view.panes }

    private func newColumn(at path: String) -> Pane {
        let pane = Pane(BrowserModel(path: path), isColumn: true)
        host?.setUp(pane)
        runAlone(pane)
        return pane
    }

    private func runAlone(_ pane: Pane) { pane.runAlone { [weak self] in self?.columnDidChange($0) } }

    /// Finds the column for the folder now open, or makes one, with those before it where they are known.
    func arrange() {
        guard let host else { return }
        let path = model.path, hadFocus = host.hasFocus
        var list = panes
        nextTask?.cancel()
        list.forEach { $0.stepsRight = 0 }
        host.clearMessage()
        if list.isEmpty, let start = firstColumn, path.hasPrefix(start == "/" ? "/" : start + "/") { list = [newColumn(at: start)] }
        firstColumn = nil
        if !list.contains(where: { $0.path == path }) {
            if let last = list.lastIndex(where: { path.hasPrefix($0.path == "/" ? "/" : $0.path + "/") }) {
                // Deeper: everything on the way there.
                list[(last + 1)...].forEach { $0.stop(sparing: model) }
                list = Array(list[...last])
                var parts = path.dropFirst(list[last].path.count).split(separator: "/").map(String.init)
                while !parts.isEmpty {
                    let before = list[list.count - 1], name = parts.removeFirst()
                    // The step on the way to the open folder, also once the rows are there.
                    before.leadsTo = name
                    before.restore(selection: [name])
                    list.append(newColumn(at: (before.path == "/" ? "" : before.path) + "/" + name))
                }
            } else if let first = list.first, PathTools.parent(of: first.path) == path {
                list.insert(newColumn(at: path), at: 0)
            } else {
                list.forEach { $0.stop(sparing: model) }
                list = [newColumn(at: path)]
            }
        }
        let index = list.firstIndex { $0.path == path }!
        // One more may stay, the folder just left. What followed that no longer belongs to the selection.
        if list.count > index + 2 { list[(index + 2)...].forEach { $0.stop(sparing: model) }; list = Array(list[...(index + 1)]) }
        let next = list[index], old = host.active
        host.active = next
        next.isAhead = !next.rows.isEmpty
        next.activate(with: model)
        if old !== next, old.isColumn, list.contains(where: { $0 === old }) { runAlone(old) }
        if next.isAhead {
            let wanted = model.history.current.view.selection
            if next.quiet.contains(where: { wanted.contains($0.key) }), !next.isQuietExpanded {
                next.isQuietExpanded = true
                next.rows += next.quiet.map(ListRow.item)
                next.table.reloadData()
            }
            next.restore(selection: wanted)
        }
        host.makeRoomForColumns()
        // The preview keeps its place, and follows in a moment.
        view.show(list, active: next, preview: host.isFilePreviewed ? nil : view.preview, needsPreview: false)
        view.window?.recalculateKeyViewLoop()
        if hadFocus { view.window?.makeFirstResponder(next.table) }
    }

    /// Something else shows the rows now. Where the columns began is remembered.
    func leave() {
        nextTask?.cancel()
        if let first = panes.first { firstColumn = first.path }
        panes.forEach { $0.stop(sparing: model) }
        view.show([], active: nil, preview: nil, needsPreview: false)
        preview.stop()
    }

    /// The tab is closing.
    func stop() {
        nextTask?.cancel()
        panes.forEach { $0.stop(sparing: model) }
        preview.stop()
    }

    /// A column beside the one in use has news.
    private func columnDidChange(_ pane: Pane) {
        guard let host, panes.contains(where: { $0 === pane }), pane !== host.active else { return }
        let selection = pane.selectedKeys.isEmpty ? Set([pane.leadsTo].compactMap(\.self)) : pane.selectedKeys
        if pane.model.quiet.contains(where: { selection.contains($0.key) }) { pane.isQuietExpanded = true }
        let isFirst = pane.rows.isEmpty, top = pane.scroll.contentView.bounds.origin
        let new = host.makeRows(pane)
        if new.map(\.key) != pane.rows.map(\.key) || new.compactMap(\.item) != pane.rows.compactMap(\.item) {
            pane.show(new, selecting: selection)
            view.arrange()
            if isFirst, !pane.table.selectedRowIndexes.isEmpty { pane.scrollToSelection() } else if !isFirst { pane.scroll.contentView.scroll(to: top) }
        } else {
            pane.refresh()
        }
        pane.sayWhy()
    }

    // MARK: From one to the next

    /// After a click or Tab in another column.
    func enter(_ pane: Pane) {
        guard let host, pane !== host.active, pane.isColumn, !view.isArranging, panes.contains(where: { $0 === pane }) else { return }
        host.endRenaming()
        model.open(pane.path, selecting: pane.selectedKeys)
    }

    /// Right and left arrow. False when there is no column to go from.
    func step(right: Bool) -> Bool {
        guard let active = host?.active, active.isColumn else { return false }
        // A folder that is still being read has nothing selected yet, and a key that came early must not be lost:
        // the next one would then act a folder higher up than it was meant.
        let isEarly = active.stepsRight > 0 || active.selectsFirst && model.phase == .loading && active.rows.isEmpty
        switch (right, isEarly) {
        case (true, true): active.stepsRight += 1
        case (true, false): goRight()
        case (false, _) where active.stepsRight > 0:
            active.stepsRight -= 1
            if active.stepsRight == 0, model.phase == .ready, active.table.selectedRow < 0 { active.selectFirst() }
        case (false, _): model.goUp()
        }
        return true
    }

    /// Into the selected folder, to its first item.
    func goRight() {
        guard let host, let folder = host.active.selectedItems.first, host.active.selectedItems.count == 1, folder.isFolder else { return }
        let ready = panes.first { $0.path == folder.path }
        if let first = ready?.rows.first(where: { $0.item != nil }), ready?.selectedKeys.isEmpty == true {
            model.open(folder.path, selecting: [first.key])
        } else if let ready, !ready.rows.isEmpty {
            model.open(folder.path, selecting: ready.selectedKeys)
        } else {
            model.open(folder.path)
            host.active.selectsFirst = true
        }
    }

    /// Takes the steps that were asked for while the folder was being read.
    func catchUp(_ pane: Pane) {
        var steps = pane.stepsRight
        pane.stepsRight = 0
        // Whoever has selected something meanwhile wants to stay.
        guard let host, steps > 0, pane === host.active, model.phase == .ready, pane.table.selectedRow < 0 else { return }
        pane.selectFirst()
        while steps > 0 {
            let before = host.active
            goRight()
            steps -= 1
            guard host.active !== before else { return } // At a file, or at the end.
            if host.active.selectsFirst { return host.active.stepsRight = steps }
        }
    }

    // MARK: Beside the column in use

    /// What is in the selected folder, or a preview of the selected file.
    func showNext() {
        nextTask?.cancel()
        // Holding an arrow key down passes many folders, and needs none of them.
        nextTask = Task {
            try? await Task.sleep(for: .milliseconds(60))
            guard !Task.isCancelled, host?.active.isColumn == true else { return }
            showNextNow()
        }
    }

    func showNextNow() {
        guard let host, let index = panes.firstIndex(where: { $0 === host.active }) else { return }
        let active = host.active, selected = active.selectedItems
        let before = Array(panes[...index]), after = panes[(index + 1)...]
        let item = selected.count == 1 ? selected[0] : nil
        let folder = item.flatMap { $0.isFolder ? $0.path : nil }
        let preview: NSView? = host.isFilePreviewed ? nil : self.preview, isFile = item != nil && folder == nil
        if preview == nil { self.preview.stop() } else { self.preview.show(item, in: model.project?.root, count: selected.count, reviewed: model.lookedRoot, away: model.away) }
        if let folder, let next = after.first, next.path == folder {
            after.dropFirst().forEach { $0.stop(sparing: model) }
            view.show(before + [next], active: active, preview: preview, needsPreview: false)
        } else {
            after.forEach { $0.stop(sparing: model) }
            view.show(before + (folder.map { [newColumn(at: $0)] } ?? []), active: active, preview: preview, needsPreview: isFile)
        }
        view.window?.recalculateKeyViewLoop()
    }
}
