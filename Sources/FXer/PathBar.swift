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
    private var crumbs: [PathTools.Crumb] = []
    /// What each part on show leads to.
    private var paths: [String] = []
    private var shownCount = 0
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
        status.setContentCompressionResistancePriority(.required, for: .horizontal)
        control.clipsToBounds = true
        status.wantsLayer = true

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
        crumbs = PathTools.crumbs(for: path)
        shownCount = 0
        fit()
    }

    override func layout() {
        super.layout()
        fit()
    }

    /// The control shortens names down to their icons, and then runs over its edge. Before that, leave out the first folders.
    private func fit() {
        guard !crumbs.isEmpty else { return }
        let icon: CGFloat = 32, last = (crumbs.last!.name as NSString).size(withAttributes: [.font: control.font!]).width
        let room = control.bounds.width - min(last, 160) - 12
        let count = control.bounds.width == 0 ? crumbs.count : min(crumbs.count, max(1, Int(room / icon)))
        guard count != shownCount else { return }
        shownCount = count
        let shown = crumbs.suffix(count)
        let items = shown.map { crumb in
            let item = NSPathControlItem()
            item.title = crumb.name
            item.image = crumb.path == "/" ? Self.diskIcon : Self.folderIcon
            return item
        }
        paths = shown.map(\.path)
        if count < crumbs.count, count > 1 {
            // The first part on show stands for those before it, and leads to the nearest of them.
            items[0].title = "…"
            items[0].image = nil
        }
        control.pathItems = items
    }

    func show(counts text: String) {
        countText = text
        if messageTask == nil { status.stringValue = text }
    }

    /// A short confirmation in place of the counts, also spoken by VoiceOver.
    func flash(_ message: String) {
        Motion.fadeText(of: status)
        status.stringValue = message
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested,
                             userInfo: [.announcement: message, .priority: NSAccessibilityPriorityLevel.medium.rawValue])
        messageTask?.cancel()
        messageTask = Task {
            try? await Task.sleep(for: .seconds(1.8))
            guard !Task.isCancelled else { return }
            messageTask = nil
            Motion.fadeText(of: status)
            status.stringValue = countText
        }
    }

    @objc private func pick() {
        guard let clicked = control.clickedPathItem,
              let index = control.pathItems.firstIndex(of: clicked), index < paths.count else { return }
        onPick?(paths[index])
    }
}
