import AppKit
import FXCore

/// Lets a window get as narrow as half a small screen, although the places and the preview beside the list are both on: one of them goes, and
/// comes back with the room. `RoomForSides` says which one. Settings don't change by that, only by what somebody does.
///
/// It goes by what the window really measures: `WindowScene` lets the split view be wider than the window for a moment, instead of holding
/// the window wide.
///
/// It also has the focused layout, where the code gets nearly all of the window, because that takes the same two away and brings them back.
final class Sides {
    private let scene: WindowScene, item: NSSplitViewItem, width: PreviewWidth
    private(set) var room = RoomForSides()
    private var isFitting = false
    /// How wide the window was when somebody opened the places, which may take a moment to slide in.
    private var widthBefore: CGFloat = 0
    /// One is about to go, and may have the keyboard.
    var onLeave: ((NSView) -> Void)?
    /// One came or went.
    var onChange: (() -> Void)?

    /// - Parameter preview: the item of the preview beside the list.
    init(_ scene: WindowScene, preview item: NSSplitViewItem, width: PreviewWidth) {
        (self.scene, self.item, self.width) = (scene, item, width)
        scene.onOverflow = { [weak self] in self?.fit() }
        scene.places.onToggle = { [weak self] isHidden in self?.willToggle(isHidden) }
        scene.places.onSettle = { [weak self] in self?.didToggle() }
    }

    private var shown: Set<RoomForSides.Side> {
        var shown: Set<RoomForSides.Side> = []
        if !scene.places.isSidebarHidden { shown.insert(.places) }
        if !item.isCollapsed { shown.insert(.preview) }
        return shown
    }
    private var total: CGFloat { scene.view.bounds.width }
    private var taken: CGFloat { scene.places.view.frame.width }
    private var isTooNarrow: Bool { taken > total + 0.5 }

    /// The window has another size, or something in it needs more room than before.
    func fit() {
        // While the places slide, nothing has its width yet. They tell when they are there.
        guard !isFitting, !scene.places.isSliding, scene.view.window != nil else { return }
        // There is always room for the list and the code. The sidebar may still have been pulled out by its edge.
        if isFocused {
            if isTooNarrow, !scene.places.isSidebarHidden { set(.places, isShown: false) }
            return
        }
        isFitting = true
        defer { isFitting = false }
        settle()
        var hasChanged = false
        // Two can go or come back, and a guess can be wrong once.
        for _ in 0..<4 {
            if isTooNarrow {
                guard let side = room.tooNarrow(for: shown, need: taken) else { break }
                set(side, isShown: false)
            } else if let side = room.comesBack(in: total) { set(side, isShown: true) } else { break }
            hasChanged = true
            settle()
        }
        if hasChanged { onChange?() }
    }

    /// One pass isn't always enough: after one came back, the split view can keep a width that was only needed on the way, and both would go.
    private func settle() {
        guard let window = scene.view.window else { return }
        window.layoutIfNeeded()
        guard isTooNarrow else { return }
        for view in [scene.view, scene.places.view] { view.needsLayout = true }
        window.layoutIfNeeded()
    }

    private func set(_ side: RoomForSides.Side, isShown: Bool) {
        if !isShown { onLeave?(side == .places ? scene.places.sidebar : item.viewController.view) }
        switch side {
        case .places: scene.places.setSidebar(isHidden: !isShown)
        case .preview:
            item.isCollapsed = !isShown
            if isShown { width.appear() }
        }
    }

    // MARK: The focused layout

    private struct Before { let shown: Set<RoomForSides.Side>, room: RoomForSides }
    /// How it was, to bring back exactly that. Nil outside of the focused layout.
    private var before: Before?
    var isFocused: Bool { before != nil }
    /// Somebody asks for the sidebar, which has no place there.
    var onWantsPlaces: (() -> Void)?

    /// - Parameter prepare: makes the list narrow, or gives it back what it had, before anything is measured.
    func focus(_ wanted: Bool, _ prepare: () -> Void) {
        guard wanted != isFocused, let list = scene.sheet.split.splitViewItems.first else { return }
        let hadPreview = !item.isCollapsed
        // One that is still sliding counts as where it goes.
        let asked = scene.places.isLeaving ? shown.subtracting([.places]) : shown.union([.places])
        isFitting = true
        if wanted {
            before = Before(shown: asked, room: room)
            prepare()
            width.focus(true, list: list)
            if !scene.places.isSidebarHidden { set(.places, isShown: false) }
            if item.isCollapsed { item.isCollapsed = false }
        } else if let before {
            self.before = nil
            prepare()
            width.focus(false, list: list)
            room = before.room
            for side in [RoomForSides.Side.places, .preview] where before.shown.contains(side) != shown.contains(side) { set(side, isShown: before.shown.contains(side)) }
        }
        settle()
        width.appear()
        isFitting = false
        // The window may have another size by now.
        fit()
        if hadPreview == item.isCollapsed { onChange?() }
    }

    // MARK: Somebody opens or closes one

    /// - Returns: whether it is wanted from now on.
    func togglePreview() -> Bool {
        let isWanted = item.isCollapsed
        if isWanted {
            room.open(.preview)
            set(.preview, isShown: true)
            makeRoom(for: .preview)
        } else {
            set(.preview, isShown: false)
            room.close(.preview).forEach { set($0, isShown: true) }
        }
        fit()
        return isWanted
    }

    private func willToggle(_ isHidden: Bool) {
        guard !isHidden else { return }
        if isFocused { onWantsPlaces?() }
        widthBefore = total
        room.open(.places)
        // Before they slide in, so that nothing is pushed out of the window on the way.
        guard !item.isCollapsed, total < room.both, let side = room.tooNarrow(for: [.places, .preview], need: room.both) else { return }
        set(side, isShown: false)
        onChange?()
    }

    private func didToggle() {
        // It was still on its way when the focused layout began.
        if isFocused { return scene.places.setSidebar(isHidden: true) }
        if scene.places.isSidebarHidden {
            let back = room.close(.places)
            back.forEach { set($0, isShown: true) }
            if !back.isEmpty { onChange?() }
        } else if abs(total - widthBefore) < 0.5 { makeRoom(for: .places) }
        // Tiled or dragged to another width meanwhile, the window keeps that, and the places give way.
        fit()
    }

    /// In the very narrowest window not even one fits, and a command that does nothing would look broken. So the window grows as far as it takes.
    private func makeRoom(for side: RoomForSides.Side) {
        guard let window = scene.view.window, !window.styleMask.contains(.fullScreen) else { return }
        settle()
        if isTooNarrow, shown.count == 2, let other = room.tooNarrow(for: shown, need: taken) {
            set(other, isShown: false)
            settle()
        }
        guard isTooNarrow, shown == [side] else { return }
        var frame = window.frame
        frame.size.width += (taken - total).rounded(.up)
        if let screen = window.screen?.visibleFrame, frame.maxX > screen.maxX { frame.origin.x = max(screen.minX, screen.maxX - frame.width) }
        window.setFrame(frame, display: true)
    }
}
