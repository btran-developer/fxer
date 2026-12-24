import AppKit
import FXCore

/// Colours for git and stacks, dark enough to read on white and light enough on black.
enum ProjectStyle {
    static func colour(_ light: UInt32, _ dark: UInt32) -> NSColor {
        func make(_ hex: UInt32) -> NSColor {
            NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
        }
        return NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? make(dark) : make(light) }
    }

    static let orange = colour(0xA85500, 0xF0A35E)
    static let green = colour(0x1E7A34, 0x6CCB7F)
    static let teal = colour(0x0B6E7F, 0x62C3D3)
    static let blue = colour(0x2459B8, 0x82AEF5)
    static let red = colour(0xBC2424, 0xF58787)
    static let purple = colour(0x7A3DB8, 0xC59CF2)
    static let pink = colour(0xA32C6B, 0xF08FBE)

    static func colour(of kind: ChangeKind) -> NSColor {
        switch kind {
        case .modified: orange
        case .added: green
        case .untracked: teal
        case .renamed: blue
        case .deleted, .conflicted: red
        case .unsure: .secondaryLabelColor
        }
    }

    static func colour(of family: Stack.Family) -> NSColor {
        switch family {
        case .swift, .java: orange
        case .rust, .ruby: red
        case .go, .docker: teal
        case .node: green
        case .python: blue
        case .dotnet: purple
        case .make, .just: .secondaryLabelColor
        }
    }
}

/// Which stacks the folders on screen are made with. Asked for one row at a time, answered in the background.
final class StackMarks {
    static let shared = StackMarks()

    private let queue = DispatchQueue(label: "dev.btran.fxer.stacks", qos: .utility, attributes: .concurrent)
    private var known: [String: (modified: Date, stacks: [Stack])] = [:]
    private var asked: Set<String> = []

    func stacks(of item: FileItem, whenReady: @escaping ([Stack]) -> Void) -> [Stack] {
        guard item.isFolder, Self.mayLook(into: item.path) else { return [] }
        if let known = known[item.path], known.modified == item.modified { return known.stacks }
        guard asked.insert(item.path).inserted else { return known[item.path]?.stacks ?? [] }
        let path = item.path
        Task {
            let found = await withCheckedContinuation { continuation in queue.async { continuation.resume(returning: Stack.detect(at: path)) } }
            asked.remove(path)
            if known.count > 5_000 { known = [:] }
            known[path] = (item.modified, found)
            if !found.isEmpty { whenReady(found) }
        }
        return known[path]?.stacks ?? []
    }

    func known(_ path: String) -> String? { known[path]?.stacks.lazy.compactMap(\.mark).first }

    /// Showing the home folder must not make macOS ask about Documents, nor a disk list wake up servers.
    private static func mayLook(into path: String) -> Bool {
        let home = NSHomeDirectory(), parent = PathTools.parent(of: path)
        if parent == home { return !["Desktop", "Documents", "Downloads", "Library", "Movies", "Music", "Pictures", "Public"].contains(PathTools.name(of: path)) }
        return parent != "/Volumes" && parent != "/" && !path.hasPrefix(home + "/Library/")
    }
}

/// `JS` in a small rounded box.
final class StackPill: NSView {
    private var text = "", colour = NSColor.secondaryLabelColor
    var isOnBlue = false { didSet { if isOnBlue != oldValue { needsDisplay = true } } }

    func show(_ text: String, _ colour: NSColor) {
        self.text = text
        self.colour = colour
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let colour = isOnBlue ? NSColor.alternateSelectedControlTextColor : colour
        colour.withAlphaComponent(isOnBlue ? 0.25 : 0.15).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 4, yRadius: 4).fill()
        let font = NSFont.systemFont(ofSize: 9.5, weight: .bold)
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: colour]
        // Centred by the height of its capitals, and not of the whole line.
        let width = text.size(withAttributes: attributes).width
        text.draw(with: NSRect(x: (bounds.width - width) / 2, y: (bounds.height - font.capHeight) / 2, width: width + 1, height: 20), options: [], attributes: attributes)
    }
}
