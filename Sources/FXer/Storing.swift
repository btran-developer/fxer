import AppKit
import FXCore

/// The storage view, as the window's actions see it. Counting is `StoragePlace`, and how it looks `StorageView`.
extension BrowserWindowController {
    @objc func showAsStorage(_ sender: Any?) { setStyle(.storage) }

    /// Its keys and clicks lead to the same actions as those of the list.
    func connectStorage() {
        list.onStorage = { [weak self] view in
            view.onOpen = { [weak self] in self?.openSelection(nil) }
            // Not `trashSelection`, which would ask for the keyboard: whoever clicks this button looks at these rows.
            view.onTrash = { [weak self] in self?.run(.trash($0)) }
            view.places.onQuickLook = { [weak self] in self?.togglePreview(nil) }
            view.places.menu = self.map(MainMenu.context(for:))
            view.onEscape = { [weak self] in
                if self?.previewPanel.isVisible == true { self?.previewPanel.close(); return true }
                defer { FileClipboard.shared.endCut() }
                return FileClipboard.shared.isCut
            }
        }
    }

    /// Something is to be seen among its neighbours. Here it could be one of the smaller ones, which have no row.
    func leaveStorage() { if list.showsStorage { setStyle(Settings.style) } }

    /// Why an action can't run while the storage view shows. Whatever would act on the list behind it has no place here.
    func storageObstacle(to action: Selector) -> String? {
        guard list.showsStorage else { return nil }
        return switch action {
        case #selector(newFolder), #selector(newItemByPath), #selector(paste(_:)), #selector(pasteMoving), #selector(showFilter): "Show the folder as a list first (⌘2)"
        // Their results would have no row here.
        case #selector(renameSelection), #selector(duplicateSelection), #selector(compressSelection), #selector(extractSelection): list.selectedItems.isEmpty ? "Nothing selected" : "Show it in its folder first (⌘↩)"
        case #selector(sortByColumn): "The largest come first here"
        default: nil
        }
    }
}
