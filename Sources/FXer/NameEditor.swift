import AppKit

/// Where a file is being renamed: a row of the list, or a tile among the icons.
protocol Renaming: AnyObject {
    func edit(selecting length: Int, done: @escaping (String?) -> Void)
    func endEditing(_ name: String?)
    func isOnName(_ point: NSPoint) -> Bool
}

/// The text field that takes the place of a name while it is typed anew.
final class NameEditor: NSObject, NSTextFieldDelegate {
    let field: NSTextField
    private var onDone: ((String?) -> Void)?

    /// `done` gets the new name once, or nil when cancelled. The caller puts `field` in its place, then calls `begin`.
    init(_ name: String, font: NSFont?, done: @escaping (String?) -> Void) {
        field = NSTextField(string: name)
        onDone = done
        super.init()
        field.font = font
        field.cell?.isScrollable = true
        field.cell?.wraps = false
        field.delegate = self
        field.setAccessibilityLabel("New name")
    }

    func begin(selecting length: Int) {
        field.window?.makeFirstResponder(field)
        field.currentEditor()?.selectedRange = NSRange(location: 0, length: length)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
        switch command {
        case #selector(NSResponder.insertNewline(_:)), #selector(NSResponder.insertTab(_:)): end(textView.string)
        case #selector(NSResponder.cancelOperation(_:)): end(nil)
        default: return false
        }
        return true
    }

    /// Clicking elsewhere keeps what was typed, as in Finder.
    func controlTextDidEndEditing(_ notification: Notification) { end(field.stringValue) }

    func end(_ name: String?) {
        // Cleared first: removing the field reports the end of editing once more.
        guard let done = onDone else { return }
        onDone = nil
        let hadFocus = field.currentEditor() != nil, window = field.window
        let list = sequence(first: field.superview, next: { $0?.superview }).first { $0 is NSTableView || $0 is NSCollectionView } ?? nil
        field.removeFromSuperview()
        if hadFocus, let list { window?.makeFirstResponder(list) }
        done(name)
    }
}
