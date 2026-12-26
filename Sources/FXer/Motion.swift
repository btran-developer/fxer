import AppKit

/// Short movements that show where things went. Everything is in its final place at once, and only the drawing catches up,
/// so nothing ever waits for them.
enum Motion {
    /// For pictures: AppKit's animations don't run in a window that nobody can see, as on a locked Mac.
    static var isStill = false
    static var isOn: Bool { !isStill && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    /// Rows glide from where they were to where they are after `change`, and new ones fade in.
    static func glide(_ table: NSTableView, key: (Int) -> String?, _ change: () -> Void) {
        guard isOn, table.window?.isVisible == true, let clip = table.enclosingScrollView?.contentView else { return change() }
        func places() -> [(row: Int, key: String, y: CGFloat)] {
            let shown = table.rows(in: clip.bounds)
            guard shown.length > 0 else { return [] }
            return (shown.location..<(shown.location + shown.length)).compactMap { row in
                key(row).map { (row, $0, table.rect(ofRow: row).minY - clip.bounds.minY) }
            }
        }
        let before = Dictionary(places().map { ($0.key, $0.y) }, uniquingKeysWith: { first, _ in first })
        change()
        guard !before.isEmpty else { return }
        table.layoutSubtreeIfNeeded()
        for place in places() {
            guard let view = table.rowView(atRow: place.row, makeIfNecessary: true) else { continue }
            // New rows would only get their layer when they are drawn.
            view.wantsLayer = true
            guard let layer = view.layer else { continue }
            if let old = before[place.key] {
                if abs(old - place.y) < 0.5 { continue }
                let move = CABasicAnimation(keyPath: "position")
                move.fromValue = NSValue(point: NSPoint(x: 0, y: old - place.y))
                move.toValue = NSValue(point: .zero)
                move.isAdditive = true
                add(move, to: layer, "glide")
            } else {
                let fade = CABasicAnimation(keyPath: "opacity")
                fade.fromValue = 0
                fade.toValue = 1
                add(fade, to: layer, "fade")
            }
        }
    }

    private static func add(_ animation: CABasicAnimation, to layer: CALayer, _ name: String) {
        animation.duration = Theme.glide
        animation.timingFunction = CAMediaTimingFunction(name: .easeOut)
        layer.add(animation, forKey: name)
    }

    /// A small nod, for good news.
    static func pop(_ view: NSView) {
        guard isOn, let layer = view.layer else { return }
        let grow = CAKeyframeAnimation(keyPath: "transform")
        let middle = CGPoint(x: view.bounds.midX - layer.anchorPoint.x * view.bounds.width, y: view.bounds.midY - layer.anchorPoint.y * view.bounds.height)
        grow.values = [1, 1.14, 1].map { (size: CGFloat) in
            NSValue(caTransform3D: CATransform3DTranslate(CATransform3DScale(CATransform3DMakeTranslation(middle.x, middle.y, 0), size, size, 1), -middle.x, -middle.y, 0))
        }
        grow.duration = Theme.pop
        grow.timingFunctions = [CAMediaTimingFunction(name: .easeOut), CAMediaTimingFunction(name: .easeInEaseOut)]
        layer.add(grow, forKey: "pop")
    }

    /// For text that takes the place of other text.
    static func fadeText(of view: NSView) {
        guard isOn, let layer = view.layer else { return }
        let fade = CATransition()
        fade.type = .fade
        fade.duration = Theme.textFade
        layer.add(fade, forKey: "text")
    }
}
