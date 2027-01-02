import AppKit

/// Above a file that is not all there, so that nobody takes the end of what is shown for the end of the file.
final class CutNotice: NSView {
    static let height: CGFloat = 42
    var onOpen: (() -> Void)?
    let label = NSTextField(wrappingLabelWithString: "")
    let button = NSButton(title: "Open", target: nil, action: nil)

    init() {
        super.init(frame: .zero)
        clipsToBounds = true
        label.font = Theme.font(12, .semibold)
        label.textColor = Theme.orange
        label.maximumNumberOfLines = 2
        label.isSelectable = false
        // Below the 260 with which the preview keeps its width, or long words hold it wide.
        label.setContentCompressionResistancePriority(.init(200), for: .horizontal)
        button.controlSize = .small
        button.target = self
        button.action = #selector(open)
        let icon = NSImageView(image: NSImage(systemSymbolName: Theme.Icon.cut, accessibilityDescription: nil)!)
        icon.contentTintColor = Theme.orange
        icon.setAccessibilityElement(false)
        icon.setContentHuggingPriority(.required, for: .horizontal)
        for view in [icon, label, button] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
            view.centerYAnchor.constraint(equalTo: topAnchor, constant: Self.height / 2).isActive = true
        }
        let end = button.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12)
        end.priority = .init(999)
        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14), label.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 8),
            button.leadingAnchor.constraint(greaterThanOrEqualTo: label.trailingAnchor, constant: 10), end,
        ])
        isHidden = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func show(_ text: String?) {
        isHidden = text == nil
        guard let text else { return }
        label.stringValue = text
        let editor = Launcher.shared.preferred(.editor)
        button.isHidden = editor == nil
        button.title = "Open in \(editor?.known.name ?? "Editor")"
    }

    override func draw(_ dirtyRect: NSRect) {
        Theme.notice.setFill()
        bounds.fill()
    }

    @objc private func open() { onOpen?() }
}
