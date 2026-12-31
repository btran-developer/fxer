import AppKit
import FXCore

/// How wide the preview beside the list is: its share of the window, which somebody chooses by dragging its edge. That holds for every
/// window and tab, also later ones, and for the preview beside the columns.
final class PreviewWidth {
    private let split: NSSplitView, item: NSSplitViewItem
    private var total: CGFloat = 0
    private var isSetting = false
    /// In the focused layout the list has a width of its own, and the preview the rest. That is nobody's choice of a share.
    private var isFocused = false
    /// Dragged there, and kept for this tab only.
    private var focusedList: CGFloat?
    private var observers: [any NSObjectProtocol] = []

    init(_ item: NSSplitViewItem, in split: NSSplitView) {
        (self.item, self.split) = (item, split)
        (split as? GripSplitView)?.onDrag = { [weak self] in self?.choose() }
        (split as? GripSplitView)?.onFit = { [weak self] in self?.fit() }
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
        if isFocused { return focusedList = split.arrangedSubviews[0].frame.width }
        Settings.previewShare = PreviewShare.share(of: item.viewController.view.frame.width, in: split.bounds.width)
    }

    private func fit() {
        guard isFocused else { return Settings.previewShare = nil }
        focusedList = nil
        set()
    }

    /// - Parameter list: the item of the list beside it.
    func focus(_ wanted: Bool, list: NSSplitViewItem) {
        isFocused = wanted
        list.minimumThickness = wanted ? PreviewShare.focusedLists.lowerBound : PreviewShare.leastForList
        list.maximumThickness = wanted ? PreviewShare.focusedLists.upperBound : NSSplitViewItem.unspecifiedDimension
        // Whichever holds on to its width more keeps it while the window changes: there the list, and otherwise the preview.
        list.holdingPriority = wanted ? .init(item.holdingPriority.rawValue + 5) : .defaultLow
    }

    private func follow() {
        guard !isSetting, !item.isCollapsed, split.bounds.width != total else { return }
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
        if isFocused {
            let wanted = PreviewShare.focusedList(focusedList, in: split.bounds.width)
            if abs(split.arrangedSubviews[0].frame.width - wanted) > 0.5 { split.setPosition(wanted, ofDividerAt: 0) }
            return
        }
        let wanted = PreviewShare.besideList(Settings.previewShare, in: split.bounds.width)
        // The one that was dragged is there already.
        guard abs(item.viewController.view.frame.width - wanted) > 0.5 else { return }
        // Bars above the list can need more room than the list. Then this makes the split view wider for a moment, until macOS takes that back.
        // Taken for another width of the window, it would be tried again for ever.
        isSetting = true
        defer { isSetting = false }
        split.setPosition(split.bounds.width - split.dividerThickness - wanted, ofDividerAt: 0)
    }
}
