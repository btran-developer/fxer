import AppKit
import FXCore

/// How wide the preview beside the list is: a share of the window, until somebody drags its edge. From then on it is what they chose.
///
/// It used to be set only when the preview was turned on, so a window that grew afterwards, as in full screen, kept a narrow one.
final class PreviewWidth {
    private let split: NSSplitView, item: NSSplitViewItem
    private(set) var isChosen = false
    private var total: CGFloat = 0
    private var observers: [any NSObjectProtocol] = []

    static func share(of total: CGFloat) -> CGFloat { min(max(300, total * 0.38), 720) }

    init(_ item: NSSplitViewItem, in split: NSSplitView) {
        (self.item, self.split) = (item, split)
        (split as? GripSplitView)?.onDrag = { [weak self] in self?.isChosen = true }
        observers = [
            NotificationCenter.default.addObserver(forName: NSSplitView.didResizeSubviewsNotification, object: split, queue: nil) { [weak self] _ in
                // While somebody drags the window's edge, the text would be broken into lines anew at every step.
                MainActor.assumeIsolated { if let self, self.split.window?.inLiveResize != true { self.follow() } }
            },
            NotificationCenter.default.addObserver(forName: NSWindow.didEndLiveResizeNotification, object: nil, queue: nil) { [weak self] note in
                let window = (note.object as? NSWindow).map(ObjectIdentifier.init)
                MainActor.assumeIsolated { if let self, let own = self.split.window, window == ObjectIdentifier(own) { self.follow() } }
            },
        ]
    }

    private func follow() {
        guard !isChosen, !item.isCollapsed, split.bounds.width != total else { return }
        total = split.bounds.width
        // Not during AppKit's own layout, which would go on with the old width.
        RunLoop.main.perform(inModes: [.common]) { [weak self] in MainActor.assumeIsolated { if self?.isChosen == false { self?.set() } } }
    }

    /// It has just been turned on.
    func appear() {
        split.layoutSubtreeIfNeeded()
        total = split.bounds.width
        set()
    }

    private func set() {
        guard !item.isCollapsed, split.bounds.width > 0 else { return }
        let wanted = Self.share(of: split.bounds.width)
        split.setPosition(split.bounds.width - wanted, ofDividerAt: 0)
    }
}
