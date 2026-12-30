import AppKit
import FXCore

/// The preview, over the window, beside the list, or with nearly all of the window in the focused layout. The window's part of it.
extension BrowserWindowController {
    @objc func togglePreview(_ sender: Any?) {
        if previewPanel.isVisible { return previewPanel.close() }
        if list.toggleQuietIfSelected() { return }
        guard let window, !list.selectedItems.isEmpty else { return }
        previewPanel.show(over: window)
        updatePreviews()
    }

    @objc func toggleSidePreview(_ sender: Any?) {
        if sides.isFocused {
            // Whoever hides it there wants the code gone, whether it showed before or not.
            endFocus()
            if sidePreviewItem.isCollapsed { return }
        }
        Settings.showsPreview = sides.togglePreview()
        previewDidChange()
    }

    func previewDidChange() {
        if sidePreviewItem.isCollapsed { sidePreview.stop() }
        updatePreviews()
        window?.recalculateKeyViewLoop()
    }

    /// The one in front.
    var commentingPreview: PreviewView { previewPanel.isVisible ? previewPanel.preview : sidePreviewItem.isCollapsed ? list.columnPreview : sidePreview }

    func updatePreviews() {
        let selected = list.selectedItems
        for (view, isShown) in [(previewPanel.preview, previewPanel.isVisible), (sidePreview, !sidePreviewItem.isCollapsed)] where isShown {
            view.show(selected.first, in: model.project?.root, count: selected.count, reviewed: model.lookedRoot, away: model.away)
        }
    }

    /// FXer changed files just now, also by Undo. Every list looks again, and shows its difference anew.
    func filesDidChange() {
        for view in [previewPanel.preview, sidePreview, list.columnPreview] { view.filesDidChange() }
        list.allModels.forEach { $0.refresh() }
    }

    // MARK: The focused layout

    @objc func toggleFocus(_ sender: Any?) {
        guard model.changes != nil else { return }
        setFocus(!sides.isFocused)
        window?.makeFirstResponder(list.keyboardView)
    }

    func endFocus() { setFocus(false) }

    private func setFocus(_ wanted: Bool) {
        guard wanted != sides.isFocused else { return }
        let offset = list.scrolled, key = list.selectedItems.first?.key
        // The code, or a page made of Markdown: whichever is on show.
        let texts = [(sidePreview.code.text, sidePreview.code.place), (sidePreview.prose, sidePreview.prose.place)]
        sides.focus(wanted) { list.isNarrow = wanted }
        window?.layoutIfNeeded()
        for case (let text, let place?) in texts {
            // Another width breaks the lines elsewhere, so the way back is only exact with what was noted on the way there.
            let noted = wanted ? nil : focusPlace.flatMap { $0.key == key && $0.after == place ? $0.before : nil }
            text.go(to: noted ?? place)
            if wanted, let after = text.place { focusPlace = (key, place, after) }
        }
        if !wanted { focusPlace = nil }
        list.restore(scrolled: offset)
        sidePreview.focus.show(model.changes == nil ? nil : wanted)
        window?.recalculateKeyViewLoop()
    }

    /// Only a list of changes has this layout, whichever way somebody leaves the list.
    func changesDidChange() {
        if model.changes == nil { endFocus() }
        sidePreview.focus.show(model.changes == nil ? nil : sides.isFocused)
    }

    /// Escape, one step at a time. With the keyboard in the code, too, which has no use for it.
    func leaveFocus() -> Bool {
        guard sides.isFocused, list.filterBar.isHidden else { return false }
        toggleFocus(nil)
        return true
    }

    override func cancelOperation(_ sender: Any?) { if !leaveFocus() { NSSound.beep() } }
}
