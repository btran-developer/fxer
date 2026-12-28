import AppKit
import FXCore

/// How wide the preview beside the list is: its share of the window, which somebody chooses by dragging its edge. That holds for every
/// window and tab, also later ones, and for the preview beside the columns.
final class PreviewWidth {
    private let split: NSSplitView, item: NSSplitViewItem
    private var total: CGFloat = 0
    private var observers: [any NSObjectProtocol] = []

    init(_ item: NSSplitViewItem, in split: NSSplitView) {
        (self.item, self.split) = (item, split)
        (split as? GripSplitView)?.onDrag = { [weak self] in self?.choose() }
        (split as? GripSplitView)?.onFit = { Settings.previewShare = nil }
        observers = [
            NotificationCenter.default.addObserver(forName: NSSplitView.didResizeSubviewsNotification, object: split, queue: nil) { [weak self] _ in
                // While somebody drags the window's edge, the text would be broken into lines anew at every step.
                MainActor.assumeIsolated { if let self, self.split.window?.inLiveResize != true { self.follow() } }
            },
            NotificationCenter.default.addObserver(forName: NSWindow.didEndLiveResizeNotification, object: nil, queue: nil) { [weak self] note in
                let window = (note.object as? NSWindow).map(ObjectIdentifier.init)
                MainActor.assumeIsolated { if let self, let own = self.split.window, window == ObjectIdentifier(own) { self.follow() } }
            },
            NotificationCenter.default.addObserver(forName: Settings.previewShareDidChange, object: nil, queue: nil) { [weak self] _ in
                MainActor.assumeIsolated { self?.set() }
            },
        ]
    }

    private func choose() {
        // Dragged shut is no width.
        guard !item.isCollapsed else { return }
        Settings.previewShare = PreviewShare.share(of: item.viewController.view.frame.width, in: split.bounds.width)
    }

    private func follow() {
        guard !item.isCollapsed, split.bounds.width != total else { return }
        total = split.bounds.width
        // Not during AppKit's own layout, which would go on with the old width.
        RunLoop.main.perform(inModes: [.common]) { [weak self] in MainActor.assumeIsolated { self?.set() } }
    }

    /// It has just been turned on.
    func appear() {
        split.layoutSubtreeIfNeeded()
        total = split.bounds.width
        set()
    }

    private func set() {
        guard !item.isCollapsed, split.bounds.width > 0 else { return }
        let wanted = PreviewShare.besideList(Settings.previewShare, in: split.bounds.width)
        // The one that was dragged is there already.
        guard abs(item.viewController.view.frame.width - wanted) > 0.5 else { return }
        split.setPosition(split.bounds.width - split.dividerThickness - wanted, ofDividerAt: 0)
    }
}
