import AppKit
import FXCore

/// In full screen, AppKit takes the toolbar and the tabs into a window of their own, with nothing of ours behind them. This puts the sky there,
/// as one piece with the sky of the main window, however the two lie: over each other, or one above the other.
///
/// That window is only known by what of ours is in it, the folder's name. When there is none, all stays as AppKit draws it.
final class FullScreenSky {
    private let main: SkyView
    private weak var host: NSWindow?
    private(set) var strip: SkyView?
    private var observers: [any NSObjectProtocol] = []

    init(_ main: SkyView) { self.main = main }

    /// - Parameter found: the window with the toolbar, when it isn't the main one.
    func follow(_ found: NSWindow?) {
        guard found !== host || (found != nil) != (strip != nil) else { return update() }
        remove()
        guard let found, let back = found.contentView else { return }
        let made = SkyView(weather: main.weather)
        made.subject = main.window
        made.frame = back.bounds
        back.addSubview(made, positioned: .below, relativeTo: nil)
        (host, strip) = (found, made)
        // It grows when a tab is opened in full screen, without a word to the views in it.
        back.postsFrameChangedNotifications = true
        for (name, object) in [(NSView.frameDidChangeNotification, back), (NSWindow.didResizeNotification, found), (NSWindow.didMoveNotification, found)] as [(Notification.Name, AnyObject)] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: object, queue: nil) { [weak self] _ in MainActor.assumeIsolated { self?.update() } })
        }
        update()
    }

    private func remove() {
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        strip?.removeFromSuperview()
        host?.appearance = nil
        (host, strip) = (nil, nil)
        main.part = nil
    }

    /// Weather, size or tabs have changed.
    func update() {
        guard let strip, let host, let window = main.window else { return }
        if host.appearance?.name != window.appearance?.name { host.appearance = window.appearance }
        // Should the strip ever not reach an edge, the colour goes on.
        if host.backgroundColor != main.topColour { host.backgroundColor = main.topColour }
        if let back = strip.superview, strip.frame != back.bounds { strip.frame = back.bounds }
        strip.show(main.weather)
        func place(_ view: NSView) -> NSRect { view.window?.convertToScreen(view.convert(view.bounds, to: nil)) ?? .zero }
        let upper = place(strip), lower = place(main)
        guard !upper.isEmpty, !lower.isEmpty else { return }
        let whole = upper.union(lower)
        func part(_ frame: NSRect) -> SkyView.Part { .init(whole: whole.size, offset: CGPoint(x: frame.minX - whole.minX, y: whole.maxY - frame.maxY)) }
        (main.part, strip.part) = (part(lower), part(upper))
        strip.sidebarTextEnd = main.sidebarTextEnd + part(lower).offset.y - part(upper).offset.y
        strip.titleEnd = main.titleEnd + part(lower).offset.x - part(upper).offset.x
    }
}
