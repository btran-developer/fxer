import AppKit
import FXCore

/// One line of the list. Not all of them are files.
enum ListRow {
    case item(FileItem)
    /// The generated folders, folded into one.
    case quiet
    case heading(String, count: Int)

    var item: FileItem? { if case .item(let item) = self { item } else { nil } }

    /// Tells rows apart when the list changes.
    var key: String {
        switch self {
        case .item(let item): item.key
        case .quiet: "/quiet"
        case .heading(let title, _): "/heading/" + title
        }
    }
}

/// A title above a group of changes.
final class HeadingCell: NSTableCellView {
    static let id = NSUserInterfaceItemIdentifier("heading")
    private let label = NSTextField(labelWithString: "")

    init() {
        super.init(frame: .zero)
        identifier = Self.id
        label.lineBreakMode = .byTruncatingMiddle
        label.setContentCompressionResistancePriority(.init(200), for: .horizontal)
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4), label.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -4),
            label.centerYAnchor.constraint(equalTo: centerYAnchor, constant: 2),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func show(_ title: String, count: Int) {
        let text = NSMutableAttributedString(string: title, attributes: [.font: Theme.font(11, .semibold), .foregroundColor: Theme.secondary])
        text.append(NSAttributedString(string: "  \(count.formatted())", attributes: [.font: Theme.digits(11), .foregroundColor: Theme.secondary]))
        // What a label is told about cutting doesn't hold for text with attributes.
        let cut = NSMutableParagraphStyle()
        cut.lineBreakMode = .byTruncatingMiddle
        text.addAttribute(.paragraphStyle, value: cut, range: NSRange(location: 0, length: text.length))
        label.attributedStringValue = text
        toolTip = title
    }
}

/// “3 generated folders · 1.8 GB”, at the end of the list.
final class QuietCell: NSTableCellView {
    static let id = NSUserInterfaceItemIdentifier("quiet")
    var onToggle: (() -> Void)?
    var onTrash: (() -> Void)?
    private let arrow = NSButton()
    let label = NSTextField(labelWithString: "")
    private var trashPlace: [NSLayoutConstraint] = []
    private let trash = NSButton(title: "Move to Trash…", target: nil, action: nil)

    init() {
        super.init(frame: .zero)
        identifier = Self.id
        arrow.isBordered = false
        arrow.target = self
        arrow.action = #selector(toggle)
        arrow.contentTintColor = Theme.secondary
        label.font = Theme.font(12.5)
        label.textColor = Theme.secondary
        label.lineBreakMode = .byTruncatingTail
        label.setContentCompressionResistancePriority(.init(300), for: .horizontal)
        trash.isBordered = false
        trash.font = Theme.font(11.5)
        trash.contentTintColor = Theme.blue
        trash.target = self
        trash.action = #selector(moveToTrash)
        trash.toolTip = "They can be made again by building or installing"
        for view in [arrow, label, trash] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            // Under the icons and the names of the rows above.
            arrow.centerXAnchor.constraint(equalTo: leadingAnchor, constant: 11),
            arrow.widthAnchor.constraint(equalToConstant: 18),
            arrow.centerYAnchor.constraint(equalTo: centerYAnchor),
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 27),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
            label.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -4),
            // Not at the far end, which can be out of sight when the columns are wider than the window.
            trash.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        trashPlace = [trash.leadingAnchor.constraint(equalTo: label.trailingAnchor, constant: 14), trash.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -6)]
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func show(_ text: String, names: String, isExpanded: Bool, isNarrow: Bool) {
        label.stringValue = text
        // Beside the folders it is about, and out of the way otherwise.
        trash.isHidden = !isExpanded || isNarrow
        trashPlace.forEach { $0.isActive = !trash.isHidden }
        toolTip = names
        arrow.image = NSImage(systemSymbolName: isExpanded ? Theme.Icon.unfolded : Theme.Icon.next, accessibilityDescription: isExpanded ? "Fold" : "Unfold")?
            .withSymbolConfiguration(.init(pointSize: 9.5, weight: .semibold))
        label.setAccessibilityLabel("\(text), \(isExpanded ? "unfolded" : "folded"): \(names)")
    }

    override var backgroundStyle: NSView.BackgroundStyle {
        didSet {
            let isChosen = backgroundStyle == .emphasized
            label.textColor = isChosen ? Theme.onAccent : Theme.secondary
            arrow.contentTintColor = label.textColor
            trash.contentTintColor = isChosen ? Theme.onAccent : Theme.blue
        }
    }

    @objc private func toggle() { onToggle?() }
    @objc private func moveToTrash() { onTrash?() }
}

/// How much room generated folders take. Measured quietly, and remembered for a while.
final class QuietSizes {
    static let shared = QuietSizes()
    static let didChange = Notification.Name("QuietSizes.didChange")

    private struct Size { var bytes: Int64, isFinal: Bool, measured: ContinuousClock.Instant }
    private var sizes: [String: Size] = [:]
    private var running: [String: Flag] = [:]
    private let queue = DispatchQueue(label: "dev.btran.fxer.sizes", qos: .utility)

    func size(of path: String) -> (bytes: Int64, isFinal: Bool)? { sizes[path].map { ($0.bytes, $0.isFinal) } }

    /// Measures these, and stops measuring any others.
    func measure(_ paths: [String]) {
        for (path, stop) in running where !paths.contains(path) { stop.set(); running[path] = nil }
        for path in paths where running[path] == nil {
            if let known = sizes[path], known.isFinal, ContinuousClock.now - known.measured < .seconds(60) { continue }
            let stop = Flag()
            running[path] = stop
            let old = sizes[path]?.isFinal == true
            queue.async {
                let total = FolderSize.measure(path, isCancelled: { stop.isSet }) { sum in
                    // A sum so far must not replace a whole one from before.
                    if !old { Task { @MainActor in if !stop.isSet { Self.shared.set(path, sum, isFinal: false) } } }
                }
                Task { @MainActor in
                    if let total, !stop.isSet { Self.shared.running[path] = nil; Self.shared.set(path, total, isFinal: true) }
                }
            }
        }
    }

    private func set(_ path: String, _ bytes: Int64, isFinal: Bool) {
        if sizes.count > 500 { sizes = [:] }
        sizes[path] = Size(bytes: bytes, isFinal: isFinal, measured: .now)
        NotificationCenter.default.post(name: Self.didChange, object: nil)
    }
}
