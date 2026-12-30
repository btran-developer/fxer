import AppKit
import FXCore

/// `+12 −4`: how many lines a branch adds to a file and takes away. The two stand below each other from row to row.
final class LinesCell: NSTableCellView {
    static let id = NSUserInterfaceItemIdentifier("cell.lines"), columnID = NSUserInterfaceItemIdentifier("lines")
    private let added = NSTextField(labelWithString: ""), removed = NSTextField(labelWithString: "")
    private static let width: CGFloat = 104

    static func column() -> NSTableColumn {
        let made = NSTableColumn(identifier: columnID)
        made.title = "Lines"
        made.width = width
        made.minWidth = width
        made.maxWidth = width
        made.headerCell.alignment = .right
        made.isHidden = true
        return made
    }

    init() {
        super.init(frame: .zero)
        identifier = Self.id
        for label in [added, removed] {
            label.font = Theme.digits(12)
            label.alignment = .right
            label.translatesAutoresizingMaskIntoConstraints = false
            addSubview(label)
            label.centerYAnchor.constraint(equalTo: centerYAnchor).isActive = true
        }
        NSLayoutConstraint.activate([
            removed.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -2), removed.widthAnchor.constraint(equalToConstant: 48),
            added.trailingAnchor.constraint(equalTo: removed.leadingAnchor), added.leadingAnchor.constraint(equalTo: leadingAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func show(_ file: BranchFile?) {
        // Nothing instead of a nought: what is there is what changed.
        func text(_ count: Int?, _ sign: String) -> String { count.flatMap { $0 == 0 ? nil : sign + Self.short($0) } ?? "" }
        (added.stringValue, removed.stringValue) = (text(file?.added, "+"), text(file?.removed, "−"))
        toolTip = file.map { file in file.added.map { "\($0.formatted()) added, \((file.removed ?? 0).formatted()) removed" } ?? "Not a text file" }
        setAccessibilityLabel(toolTip)
        showColours()
    }

    /// `12.3k`, where a generated file would need more room than all others.
    private static func short(_ count: Int) -> String { count < 10_000 ? String(count) : count < 1_000_000 ? "\(count / 1_000)k" : "\(count / 1_000_000)M" }

    override var backgroundStyle: NSView.BackgroundStyle { didSet { showColours() } }

    private func showColours() {
        let isOnBlue = backgroundStyle == .emphasized
        added.textColor = isOnBlue ? Theme.onAccent : Theme.green
        removed.textColor = isOnBlue ? Theme.onAccent : Theme.red
    }
}
