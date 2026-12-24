import AppKit
import FXCore

/// Asks for a path: where to go, or what to create.
final class PathSheet: NSObject, NSTextFieldDelegate {
    private let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 460, height: 120), styleMask: [.titled], backing: .buffered, defer: true)
    private let field = NSTextField()
    private let message = NSTextField(labelWithString: "")
    /// Returns what is wrong, or nil when done.
    private let onSubmit: (String) async -> String?

    init(title text: String, placeholder: String, button: String, onSubmit: @escaping (String) async -> String?) {
        self.onSubmit = onSubmit
        super.init()

        let title = NSTextField(labelWithString: text)
        title.font = .boldSystemFont(ofSize: 13)
        field.placeholderString = placeholder
        field.font = .monospacedSystemFont(ofSize: 13, weight: .regular)
        field.delegate = self
        field.setAccessibilityLabel("Path")
        message.textColor = .secondaryLabelColor
        message.font = .systemFont(ofSize: 11)
        message.lineBreakMode = .byTruncatingMiddle
        message.setContentCompressionResistancePriority(.init(1), for: .horizontal)
        let cancel = NSButton(title: "Cancel", target: self, action: #selector(close))
        cancel.keyEquivalent = "\u{1b}"
        let go = NSButton(title: button, target: self, action: #selector(submit))
        go.keyEquivalent = "\r"
        message.setContentHuggingPriority(.init(1), for: .horizontal)
        let buttons = NSStackView(views: [message, cancel, go])
        let stack = NSStackView(views: [title, field, buttons])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.edgeInsets = NSEdgeInsets(top: 18, left: 18, bottom: 16, right: 18)
        panel.contentView = stack
        for row in [field, buttons] { row.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -36).isActive = true }
        stack.widthAnchor.constraint(equalToConstant: 460).isActive = true
        panel.initialFirstResponder = field
    }

    func show(on window: NSWindow) { window.beginSheet(panel) }

    @objc private func close() { panel.sheetParent?.endSheet(panel) }

    func controlTextDidChange(_ notification: Notification) { message.stringValue = "" }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
        switch command {
        case #selector(NSResponder.insertNewline(_:)): submit()
        case #selector(NSResponder.cancelOperation(_:)): close()
        default: return false
        }
        return true
    }

    @objc private func submit() {
        let text = field.stringValue
        Task {
            if let problem = await onSubmit(text) {
                message.stringValue = problem
                if !problem.isEmpty { NSSound.beep() }
            } else {
                close()
            }
        }
    }
}
