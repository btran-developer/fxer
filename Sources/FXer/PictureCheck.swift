#if DEBUG || FXER_TOOLS
import AppKit
import FXCore

/// What a picture of the app has to wait for, because macOS brings it in its own time, and the checks of that.
enum PictureCheck {
    private static func all(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(all) }
    private static func kind(_ view: NSView) -> String { String(describing: type(of: view)) }

    /// macOS makes the symbols on glass white when it takes what is behind the glass for dark, and the glass with them. That goes by what the window server
    /// measures, a moment later, so it depends on the hour. A picture paints the glass itself, in the window's colours, and white symbols can't be seen on it.
    static func settleGlass(in frame: NSView) {
        // Those on it have an appearance of their own, which follows the glass.
        for view in toolbarGlass(in: frame) + all(frame).filter({ kind($0) == "NSToolbarItemViewer" && $0.appearance != nil }) { view.appearance = frame.effectiveAppearance }
        frame.layoutSubtreeIfNeeded()
    }

    /// Those below the buttons of the toolbar, which aren't always around them.
    static func toolbarGlass(in frame: NSView) -> [NSView] {
        let items = all(frame).filter { kind($0) == "NSToolbarItemViewer" }.map { $0.convert($0.bounds, to: nil) }
        return all(frame).filter { view in kind(view).hasSuffix("GlassEffectView") && items.contains { $0.intersects(view.convert(view.bounds, to: nil)) } }
    }
}

extension SelfTest {
    static func pictures(_ browser: BrowserWindowController) async {
        guard let frame = browser.window?.contentView?.superview else { return }
        let before = PictureCheck.toolbarGlass(in: frame).map { ($0, $0.appearance) }
        defer { for (glass, appearance) in before { glass.appearance = appearance } }
        await check("pictures: the glass of the toolbar is found") { before.count >= 3 }
        // What macOS does by itself when it takes the sky behind the toolbar for dark, or the other way round.
        let isDark = frame.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        for (glass, _) in before { glass.appearance = NSAppearance(named: isDark ? .aqua : .darkAqua) }
        try? await Task.sleep(for: .milliseconds(100))
        let picture = DevTools.flat(frame)
        func difference(_ button: NSView) -> CGFloat {
            let place = button.convert(button.bounds, to: frame), scale = CGFloat(picture.pixelsWide) / frame.bounds.width
            func light(_ x: CGFloat, _ y: CGFloat) -> CGFloat { picture.colorAt(x: Int(x * scale), y: Int((frame.bounds.height - y) * scale))?.usingColorSpace(.deviceRGB)?.brightnessComponent ?? 0 }
            let inside = stride(from: place.midX - 7, through: place.midX + 7, by: 0.5).flatMap { x in stride(from: place.midY - 7, through: place.midY + 7, by: 0.5).map { light(x, $0) } }
            return (inside.max() ?? 0) - (inside.min() ?? 0)
        }
        let buttons = ["sidebar", "up", "view.icons", "view.list", "view.columns", "view.storage"].compactMap { name in controls(browser.window!)[name].map { (name, difference($0)) } }
        let pale = buttons.filter { $0.1 < 0.15 }.map { "\($0.0) \($0.1)" }
        await check("pictures: the toolbar’s symbols can be seen, whatever macOS made of its glass\(pale.isEmpty ? "" : ", but not \(pale)")") { buttons.count == 6 && pale.isEmpty }
    }
}
#endif
