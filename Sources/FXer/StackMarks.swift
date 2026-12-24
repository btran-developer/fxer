import AppKit
import FXCore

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
    private var text = "", colour = Theme.secondary
    var isOnBlue = false { didSet { if isOnBlue != oldValue { needsDisplay = true } } }

    func show(_ text: String, _ colour: NSColor) {
        self.text = text
        self.colour = colour
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let colour = isOnBlue ? Theme.onAccent : colour
        colour.withAlphaComponent(isOnBlue ? 0.25 : 0.15).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: Theme.pillCorner, yRadius: Theme.pillCorner).fill()
        let font = Theme.font(9.5, .bold)
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: colour]
        // Centred by the height of its capitals, and not of the whole line.
        let width = text.size(withAttributes: attributes).width
        text.draw(with: NSRect(x: (bounds.width - width) / 2, y: (bounds.height - font.capHeight) / 2, width: width + 1, height: 20), options: [], attributes: attributes)
    }
}
