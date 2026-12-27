import AppKit
import FXCore

/// One calm row in the storage view: which folders macOS asks about are left out, and a button to count them, too.
final class StorageNotice: NSView {
    var onCount: (() -> Void)?
    let label = NSTextField(wrappingLabelWithString: ""), button = BarButton()
    /// The folders, by path.
    private(set) var folders: [String] = []

    init() {
        super.init(frame: .zero)
        label.font = Theme.font(12)
        label.isSelectable = false
        button.surface = .filled
        button.set("Count Them Too")
        button.onClick = { [weak self] in self?.onCount?() }
        for view in [label, button] as [NSView] { addSubview(view) }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    func show(_ folders: [String]) {
        self.folders = folders
        button.set(folders.count == 1 ? "Count It Too" : "Count Them Too")
        button.toolTip = "Count again with \(folders.count == 1 ? "it" : "them"). macOS may ask you to allow each."
    }

    /// As Finder has them.
    static func name(_ path: String) -> String {
        switch PathTools.name(of: path) {
        case "Mobile Documents": "iCloud Drive"
        case "CloudStorage": "other clouds"
        case let name: name
        }
    }

    /// With the two that most people know, wherever they are in the list.
    static func words(_ folders: [String], isShort: Bool) -> (first: String, second: String) {
        let known = ["Desktop", "Pictures", "Documents", "Downloads"], all = folders.map(name)
        let names = known.filter(all.contains) + all.filter { !known.contains($0) }
        let second = isShort ? "" : folders.count == 1 ? "It asks once and remembers the answer." : "It asks once for each and remembers the answer."
        if isShort { return (folders.count == 1 ? "\(names[0]) isn’t counted" : "\(folders.count) folders aren’t counted", second) }
        let which = switch names.count {
        case 0, 1: names.first ?? ""
        case 2: names.joined(separator: " and ")
        default: "\(names.count) folders, such as \(names[0]) and \(names[1])"
        }
        return ("macOS asks before FXer may count \(which).", second)
    }

    /// Lays itself out, and returns the height it takes.
    func fit(_ width: CGFloat, isLow: Bool) -> CGFloat {
        guard !folders.isEmpty, width > 0 else { return 0 }
        let wide = min(width, ceil(button.intrinsicContentSize.width)), room = max(0, width - wide - 14)
        func write(_ isShort: Bool) -> CGFloat {
            let (first, second) = Self.words(folders, isShort: isShort), style = NSMutableParagraphStyle()
            style.lineBreakMode = isShort ? .byTruncatingTail : .byWordWrapping
            let text = NSMutableAttributedString(string: first, attributes: [.font: label.font!, .foregroundColor: Theme.text, .paragraphStyle: style])
            if !second.isEmpty { text.append(NSAttributedString(string: " " + second, attributes: [.font: label.font!, .foregroundColor: Theme.secondary, .paragraphStyle: style])) }
            label.attributedStringValue = text
            label.maximumNumberOfLines = isShort ? 1 : 0
            return ceil(label.cell?.cellSize(forBounds: NSRect(x: 0, y: 0, width: room + 4, height: 1000)).height ?? 0)
        }
        var height = write(isLow)
        // At most three lines. The tooltip has the rest.
        if !isLow, height > 50 { height = write(true) }
        let whole = Self.words(folders, isShort: false)
        label.toolTip = whole.first + " " + whole.second
        label.setAccessibilityLabel(label.toolTip)
        let all = max(height, Theme.buttonHeight)
        label.frame = label.frame(forAlignmentRect: NSRect(x: 0, y: (all - height) / 2, width: room, height: height))
        button.frame = NSRect(x: width - wide, y: (all - Theme.buttonHeight) / 2, width: wide, height: Theme.buttonHeight)
        return all
    }
}
