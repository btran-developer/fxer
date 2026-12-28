import AppKit
import FXCore
import SwiftUI

/// A window as high as what is in it, and no higher than the screen: then it scrolls. For whatever grows by a line now and then, and nobody can make smaller by hand.
final class FittedWindow: NSWindow {
    /// Where windows can be on the screen of this one. Checks pretend another.
    static var room: (NSWindow) -> NSRect = { ($0.screen ?? .main)?.visibleFrame ?? $0.frame }

    let scroll = QuietScrollView()
    private var most: NSLayoutConstraint?
    private var focus: NSKeyValueObservation?

    convenience init(showing content: some View) {
        self.init(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: true)
        titlebarAppearsTransparent = true
        backgroundColor = Theme.page
        isReleasedWhenClosed = false
        tabbingMode = .disallowed
        fill(NSHostingView(rootView: content))
        fit()
        center()
        place()
    }

    private func fill(_ page: NSHostingView<some View>) {
        page.sizingOptions = [.intrinsicContentSize]
        let width = page.fittingSize.width
        scroll.drawsBackground = false
        scroll.horizontalScrollElasticity = .none
        scroll.verticalScrollElasticity = .none
        scroll.documentView = page
        page.translatesAutoresizingMaskIntoConstraints = false
        page.setContentHuggingPriority(.required, for: .vertical)
        page.setContentCompressionResistancePriority(.required, for: .vertical)
        // Stronger than the window's wish to stay as it is, so that it follows when a line of words comes or goes.
        let whole = scroll.heightAnchor.constraint(equalTo: page.heightAnchor), most = scroll.heightAnchor.constraint(lessThanOrEqualToConstant: 10_000)
        whole.priority = .init(600)
        self.most = most
        NSLayoutConstraint.activate([
            scroll.widthAnchor.constraint(equalToConstant: width), whole, most,
            page.topAnchor.constraint(equalTo: scroll.contentView.topAnchor), page.leadingAnchor.constraint(equalTo: scroll.contentView.leadingAnchor),
            page.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor),
        ])
        let controller = Controller()
        controller.view = scroll
        contentViewController = controller
        // Wherever the keyboard goes, by Tab or otherwise, can be seen.
        focus = observe(\.firstResponder) { [weak page] window, _ in
            MainActor.assumeIsolated {
                guard let page, let used = window.firstResponder as? NSView, used !== page, used.isDescendant(of: page) else { return }
                window.reveal(used)
            }
        }
    }

    /// Asked again each time the window is shown, because the display can be another one by then.
    func fit() {
        most?.constant = WindowFit.height(of: .greatestFiniteMagnitude, below: frame.height - contentLayoutRect.height, in: Self.room(self).height)
        layoutIfNeeded()
    }

    func move(topLeft point: NSPoint) {
        setFrameTopLeftPoint(point)
        fit()
        place()
    }

    /// Clear of the fade at the edge.
    func reveal(_ view: NSView) { view.scrollToVisible(view.bounds.insetBy(dx: 0, dy: -Theme.fade)) }

    fileprivate func place() {
        let place = WindowFit.place(frame, in: Self.room(self))
        if place != frame { setFrameOrigin(place.origin) }
    }

    /// Whatever has the keyboard is asked first. What it doesn't want scrolls, as there may be nothing here that takes the keyboard.
    override func keyDown(with event: NSEvent) {
        let clip = scroll.contentView, end = (scroll.documentView?.frame.height ?? 0) - clip.bounds.height, page = clip.bounds.height - 2 * Theme.fade, now = clip.bounds.minY
        let isUp = event.modifierFlags.contains(.shift)
        let wanted: CGFloat? = switch event.specialKey {
        case .downArrow: now + 40
        case .upArrow: now - 40
        case .pageDown: now + page
        case .pageUp: now - page
        case .home: 0
        case .end: end
        default: event.charactersIgnoringModifiers == " " ? now + (isUp ? -page : page) : nil
        }
        guard end > 0, let wanted, event.modifierFlags.isDisjoint(with: [.command, .control, .option]) else { return super.keyDown(with: event) }
        clip.scroll(to: NSPoint(x: 0, y: min(max(0, wanted), end)))
        scroll.reflectScrolledClipView(clip)
    }

    /// Tells when the content has made the window higher.
    private final class Controller: NSViewController {
        private var lastHeight: CGFloat = 0

        override func viewDidLayout() {
            super.viewDidLayout()
            guard let window = view.window as? FittedWindow, window.frame.height != lastHeight else { return }
            lastHeight = window.frame.height
            window.place()
        }
    }
}
