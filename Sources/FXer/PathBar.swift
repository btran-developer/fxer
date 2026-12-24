import AppKit
import FXCore
import UniformTypeIdentifiers

/// Always at the bottom: where you are, every step clickable, and how many items there are.
final class PathBar: NSView {
    var onPick: ((String) -> Void)?

    private static let folderIcon = NSWorkspace.shared.icon(for: .folder)
    private static let diskIcon = NSWorkspace.shared.icon(forFile: "/")

    private let control = NSPathControl()
    private let status = NSTextField(labelWithString: "")
    private var paths: [String] = []
    private var messageTask: Task<Void, Never>?
    private var countText = ""

    init() {
        super.init(frame: .zero)
        control.pathStyle = .standard
        control.isEditable = false
        control.controlSize = .small
        control.font = .systemFont(ofSize: 11)
        control.backgroundColor = .clear
        control.focusRingType = .none
        control.target = self
        control.action = #selector(pick)
        control.setAccessibilityLabel("Path")
        control.setContentHuggingPriority(.init(1), for: .horizontal)
        control.setContentCompressionResistancePriority(.init(1), for: .horizontal)
        status.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        status.textColor = .secondaryLabelColor
        status.setContentHuggingPriority(.required, for: .horizontal)

        let line = NSBox()
        line.boxType = .separator
        for view in [control, status, line] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 30),
            line.topAnchor.constraint(equalTo: topAnchor),
            line.leadingAnchor.constraint(equalTo: leadingAnchor),
            line.trailingAnchor.constraint(equalTo: trailingAnchor),
            control.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            control.centerYAnchor.constraint(equalTo: centerYAnchor),
            control.trailingAnchor.constraint(equalTo: status.leadingAnchor, constant: -12),
            status.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            status.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func show(path: String) {
        let crumbs = PathTools.crumbs(for: path)
        paths = crumbs.map(\.path)
        control.pathItems = crumbs.map { crumb in
            let item = NSPathControlItem()
            item.title = crumb.name
            item.image = crumb.path == "/" ? Self.diskIcon : Self.folderIcon
            return item
        }
    }

    func show(counts text: String) {
        countText = text
        if messageTask == nil { status.stringValue = text }
    }

    /// A short confirmation in place of the counts, also spoken by VoiceOver.
    func flash(_ message: String) {
        status.stringValue = message
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested,
                             userInfo: [.announcement: message, .priority: NSAccessibilityPriorityLevel.medium.rawValue])
        messageTask?.cancel()
        messageTask = Task {
            try? await Task.sleep(for: .seconds(1.8))
            guard !Task.isCancelled else { return }
            messageTask = nil
            status.stringValue = countText
        }
    }

    @objc private func pick() {
        guard let clicked = control.clickedPathItem,
              let index = control.pathItems.firstIndex(of: clicked), index < paths.count else { return }
        onPick?(paths[index])
    }
}
