import AppKit
import FXCore

/// Does more for another theme than to draw again: something in it was made with the old colours.
protocol Repaintable: NSView { func repaint() }

/// Another theme shows at once, in every window and tab, also in those that are behind others or closed for now.
///
/// The colours are the same objects as before and only give another answer (see `Theme.colour`), so whatever is drawn has to be drawn again,
/// as when the Mac turns dark. AppKit does that by itself for light and dark, and not for this. SwiftUI follows by itself.
enum Repainting {
    /// Until then, looking after rows that are used again costs nothing.
    private static var hasChanged = false
    /// Drawn since the last change.
    private static let fresh = NSHashTable<NSView>.weakObjects()

    static func change(to theme: WindowTheme) {
        Theme.use(theme)
        hasChanged = true
        fresh.removeAllObjects()
        for image in [Pictures.folder, Pictures.chosenFolder] { image.recache() }
        for window in NSApp.windows {
            if let colour = window.backgroundColor, Theme.isThemed(colour) {
                // The same one again would be no change. Black is never drawn, and unlike no colour it leaves the window opaque.
                window.backgroundColor = .black
                window.backgroundColor = colour
            }
            if let content = window.contentView { paint(content.superview ?? content) }
        }
    }

    /// For what tables and tabs keep and show again later, because `change` can't find it while it is in no window.
    static func returning(_ view: NSView) {
        guard hasChanged, !fresh.contains(view) else { return }
        paint(view)
    }

    private static func paint(_ view: NSView) {
        fresh.add(view)
        renew(view)
        (view as? any Repaintable)?.repaint()
        view.needsDisplay = true
        view.subviews.forEach(paint)
    }

    /// AppKit's own views may have worked out their colours when they got them.
    private static func renew(_ view: NSView) {
        func again<T: NSView>(_ view: T, _ path: ReferenceWritableKeyPath<T, NSColor?>) {
            guard let colour = view[keyPath: path], Theme.isThemed(colour) else { return }
            view[keyPath: path] = nil
            view[keyPath: path] = colour
        }
        func again<T: NSView>(_ view: T, _ path: ReferenceWritableKeyPath<T, NSColor>) {
            let colour = view[keyPath: path]
            guard Theme.isThemed(colour) else { return }
            view[keyPath: path] = .black
            view[keyPath: path] = colour
        }
        switch view {
        case let view as NSImageView:
            again(view, \.contentTintColor)
            if let image = view.image, image === Pictures.folder || image === Pictures.chosenFolder { view.image = nil; view.image = image }
        case let view as NSButton:
            again(view, \.contentTintColor)
            again(view, \.bezelColor)
        case let view as NSSegmentedControl: again(view, \.selectedSegmentBezelColor)
        case let view as NSSlider: again(view, \.trackFillColor)
        case let view as NSTableView: again(view, \.backgroundColor)
        case let view as NSCollectionView:
            let colours: [NSColor] = view.backgroundColors
            if colours.contains(where: Theme.isThemed) { view.backgroundColors = [.black]; view.backgroundColors = colours }
        case let view as NSScrollView: again(view, \.backgroundColor)
        case let view as NSTextView:
            again(view, \.backgroundColor)
            if let layout = view.textLayoutManager { layout.invalidateRenderingAttributes(for: layout.documentRange) }
            else if let layout = view.layoutManager { layout.invalidateDisplay(forCharacterRange: NSRange(location: 0, length: layout.textStorage?.length ?? 0)) }
        default: break
        }
    }
}
