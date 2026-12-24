import AppKit
import FXCore

/// Cmd-Shift-G: type or paste any path.
final class GoToPathSheet: NSObject, NSTextFieldDelegate {
    enum Destination: Sendable {
        case folder(String)
        case item(folder: String, name: String)
    }

    private let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 460, height: 120), styleMask: [.titled], backing: .buffered, defer: true)
    private let field = NSTextField()
    private let message = NSTextField(labelWithString: "")
    private let folder: String
    private let onGo: (Destination) -> Void

    init(folder: String, onGo: @escaping (Destination) -> Void) {
        self.folder = folder
        self.onGo = onGo
        super.init()

        let title = NSTextField(labelWithString: "Go to Folder")
        title.font = .boldSystemFont(ofSize: 13)
        field.placeholderString = "~/dev, ../other or a pasted path"
        field.font = .monospacedSystemFont(ofSize: 13, weight: .regular)
        field.delegate = self
        field.setAccessibilityLabel("Path")
        message.textColor = .secondaryLabelColor
        message.font = .systemFont(ofSize: 11)
        message.lineBreakMode = .byTruncatingMiddle
        message.setContentCompressionResistancePriority(.init(1), for: .horizontal)
        let cancel = NSButton(title: "Cancel", target: self, action: #selector(close))
        cancel.keyEquivalent = "\u{1b}"
        let go = NSButton(title: "Go", target: self, action: #selector(submit))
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
        guard let path = PathTools.parse(field.stringValue, relativeTo: folder) else { return }
        Task {
            guard let destination = await Self.find(path) else {
                message.stringValue = "Nothing at \(path)"
                NSSound.beep()
                return
            }
            close()
            onGo(destination)
        }
    }

    @concurrent private static func find(_ path: String) async -> Destination? {
        if PathTools.isFolder(path) { return .folder(path) }
        var info = stat()
        guard lstat(path, &info) == 0, let parent = PathTools.parent(of: path) else { return nil }
        return .item(folder: parent, name: PathTools.name(of: path))
    }
}
