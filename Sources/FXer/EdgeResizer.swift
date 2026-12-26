import AppKit
import FXCore
import SwiftUI

/// Resizing by the window's edges. AppKit's own zone reaches some three points into the window, and at the rounded corners of macOS 26
/// it is mostly outside of what can be seen. This one is wider and all inside, with the pointer that says so.
/// Beyond the window's edge everything stays AppKit's.
///
/// It also shows the arrows of every divider inside the window, by one rule: where a click would reach the divider, and nowhere else.
/// The divider itself does the dragging.
///
/// Its tracking area covers the window, so it is also the one that hears when the pointer comes from text, a link or the border of a
/// column's title onto something without a pointer of its own. Then nobody else brings the arrow back.
final class EdgeResizer: NSResponder {
    private unowned let window: NSWindow
    private var drag: (edges: WindowEdges, frame: NSRect, pointer: NSPoint)?
    private(set) var edges: WindowEdges = []
    /// Whether the pointer is on a divider inside the window.
    private(set) var isOnDivider = false
    /// The button went down on a divider, so the arrows stay wherever the pointer goes.
    private var holdsDivider = false
    /// For a window whose edges stay AppKit's.
    var takesEdges = true
    var surroundings = Surroundings()

    /// What only the screen knows. The checks bring their own, because their windows are never shown.
    struct Surroundings {
        var pointer: () -> NSPoint = { NSEvent.mouseLocation }
        var isPressed: () -> Bool = { NSEvent.pressedMouseButtons & 1 == 1 }
        var isInUse: (NSWindow) -> Bool = { NSApp.isActive && $0.isVisible }
        /// FXer's window that a click there would reach. None when that is another app's.
        var window: (NSPoint) -> NSWindow? = { NSApp.window(withWindowNumber: NSWindow.windowNumber(at: $0, belowWindowWithWindowNumber: 0)) }
        /// The pointer that macOS shows, whatever FXer takes it for.
        var shown: () -> Look? = { NSCursor.currentSystem.map { Look($0) } }
        var renew: (NSWindow) -> Void = { $0.resetCursorRects() }
    }

    /// Enough to tell the arrows from every other pointer.
    struct Look: Hashable {
        let width, height, x, y: CGFloat
        init(_ pointer: NSCursor) { (width, height, x, y) = (pointer.image.size.width, pointer.image.size.height, pointer.hotSpot.x, pointer.hotSpot.y) }
    }

    init(_ window: NSWindow) {
        self.window = window
        super.init()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// Once the window has its content.
    func attach() {
        // The pointer changes over windows in the back too, as long as FXer is in front.
        window.contentView?.addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .cursorUpdate, .activeInActiveApp, .inVisibleRect], owner: self))
    }

    /// Before the window sees it. True when there is nothing left to do.
    func handle(_ event: NSEvent) -> Bool {
        switch event.type {
        case .leftMouseDown:
            switch zone(at: event.locationInWindow) {
            case .edges(let edges):
                begin(edges, event)
                return true
            case .divider:
                show(.divider)
                holdsDivider = true
                return false
            case nil: return false
            }
        case .leftMouseDragged:
            // Dragging can bring the divider's own view a new pointer.
            if holdsDivider { show(.divider) }
            guard drag != nil else { return false }
            move(event)
            return true
        case .leftMouseUp:
            guard drag != nil else { return false }
            end(event)
            return true
        case .cursorUpdate:
            // The view below would put its own pointer back.
            guard let found = drag.map({ .edges($0.edges) }) ?? (holdsDivider ? .divider : zone(at: event.locationInWindow)) else { return false }
            show(found)
            return true
        default: return false
        }
    }

    /// After the window has seen it. A split view returns from the press only when the button is up; a column's divider at once.
    func didSend(_ event: NSEvent) {
        guard event.type == .leftMouseUp || event.type == .leftMouseDown && !surroundings.isPressed() else { return }
        if holdsDivider {
            holdsDivider = false
            settle(at: surroundings.pointer())
        } else if !isShowingPointer {
            // The border of a column's title was dragged, and the pointer is over the rows by now.
            clearLeftover(at: surroundings.pointer(), movedOnly: false)
        }
    }

    private enum Zone: Equatable {
        case edges(WindowEdges), divider
    }

    private func zone(at point: NSPoint) -> Zone? {
        let edges = edges(at: point)
        if !edges.isEmpty { return .edges(edges) }
        return isDivider(at: point) ? .divider : nil
    }

    /// AppKit's own piece of the sidebar's divider in a toolbar, which the manual still has. It takes clicks there, too. Other windows have a `PlacesGap`.
    private static let toolbarSeparator: AnyClass? = NSClassFromString("NSSeparatorToolbarItemView")

    /// Whether a click at a point in the window would reach a divider.
    func isDivider(at point: NSPoint) -> Bool {
        guard window.attachedSheet == nil, let frame = window.contentView?.superview, let hit = frame.hitTest(frame.convert(point, from: nil)) else { return false }
        return hit is any Dividing || Self.toolbarSeparator.map { hit.isKind(of: $0) } ?? false
    }

    /// Of a point in the window. None where macOS or a control comes first.
    func edges(at point: NSPoint) -> WindowEdges {
        guard takesEdges, canResize else { return [] }
        let found = WindowEdges.at(point, in: window.frame.size, side: Theme.edgeGrip, corner: Theme.cornerGrip)
        guard !found.isEmpty, let frame = window.contentView?.superview else { return [] }
        switch frame.hitTest(frame.convert(point, from: nil)) {
        // A scroll bar keeps all but what AppKit takes from it anyway.
        case is NSScroller: return WindowEdges.at(point, in: window.frame.size, side: Theme.edgeGripOverScroller, corner: Theme.edgeGripOverScroller)
        case is NSButton, is NSSegmentedControl, is NSTextField: return []
        default: return found
        }
    }

    private var canResize: Bool { window.styleMask.contains(.resizable) && !window.styleMask.contains(.fullScreen) && window.attachedSheet == nil }

    // MARK: Pointer

    override func mouseEntered(with event: NSEvent) { hover(event) }
    override func mouseMoved(with event: NSEvent) { hover(event) }
    override func cursorUpdate(with event: NSEvent) { hover(event) }
    override func mouseExited(with event: NSEvent) { settle(at: surroundings.pointer()) }

    /// The sky and the title bar move the window, and macOS may start that before the app hears of the click.
    private var isShowingPointer = false {
        didSet {
            guard isShowingPointer != oldValue else { return }
            window.isMovable = !isShowingPointer
            isShowingPointer ? watch() : watching?.cancel()
        }
    }

    /// macOS keeps the arrows of the app in front wherever the pointer goes, and does not always say that it has left: not when it jumps,
    /// when another window or app comes in front, or when this one closes. So look, as long as they show.
    private var watching: Task<Void, Never>?
    private func watch() {
        watching?.cancel()
        watching = Task { [weak self] in
            while true {
                try? await Task.sleep(for: Theme.pointerCheck)
                guard !Task.isCancelled else { return }
                guard let self else { return NSCursor.arrow.set() }
                if drag == nil { settle(at: surroundings.pointer()) }
            }
        }
    }

    private func hover(_ event: NSEvent) {
        // The pointer only moves without its button once the drag is over, even if nobody said so.
        if drag != nil, event.type == .mouseMoved { drag = nil }
        guard drag == nil else { return }
        if holdsDivider {
            guard !surroundings.isPressed() else { return }
            holdsDivider = false
        }
        let place = window.convertPoint(toScreen: event.locationInWindow)
        if let found = zone(at: event.locationInWindow) {
            // A palette or a second window may lie over the divider.
            if found == .divider, !isOnDivider, surroundings.window(place) !== window { return isShowingPointer ? letGo(at: place) : () }
            return show(found)
        }
        if isShowingPointer { return settle(at: place) }
        // AppKit's own arrows, when the pointer jumped from its zone past ours.
        if event.type != .mouseMoved, Self.arrows.contains(where: { $0 === NSCursor.current }) { return restore(at: place) }
        if event.type != .mouseEntered { clearLeftover(at: place, movedOnly: event.type == .mouseMoved) }
    }

    /// The arrow again, where the pointer still is the one of what it came from. Costs next to nothing as long as it is the arrow.
    /// When it only moved, just over rows, tiles and what is said instead of them, which have another one only where a name is edited.
    private func clearLeftover(at place: NSPoint, movedOnly: Bool) {
        guard NSCursor.current !== NSCursor.arrow, !surroundings.isPressed(), let frame = window.contentView?.superview else { return }
        let point = window.convertPoint(fromScreen: place)
        guard let hit = frame.hitTest(frame.convert(point, from: nil)), !hasOwnPointer(hit, at: point), !movedOnly || isInRows(hit),
              surroundings.window(place) === window else { return }
        restore(at: place)
        confirm()
    }

    /// A row or tile, or a name or picture in one. A name being edited is text, and `hasOwnPointer` knows that.
    private func isInRows(_ view: NSView) -> Bool { sequence(first: view, next: \.superview).contains { $0 is NSTableView || $0 is NSCollectionView || $0 is NSHostingView<FolderStateView> } }

    /// Whether AppKit shows another pointer than the arrow there, by a cursor rectangle that nobody can ask for.
    private func hasOwnPointer(_ view: NSView, at point: NSPoint) -> Bool {
        let place = view.convert(point, from: nil)
        switch view {
        case is NSText: return true
        case let field as NSSearchField: return field.searchTextBounds.contains(place)
        case let field as NSTextField: return field.isEditable || field.isSelectable
        case let titles as NSTableHeaderView:
            guard let table = titles.tableView else { return false }
            return (0..<table.numberOfColumns).contains { !table.tableColumns[$0].isHidden && abs(titles.headerRect(ofColumn: $0).maxX - place.x) <= Theme.titleBorderReach }
        default: return ((view as? NSClipView) ?? view.enclosingScrollView?.contentView)?.documentCursor.map { $0 !== NSCursor.arrow } ?? false
        }
    }

    /// Arrows only where a drag would resize: in our zone, and in AppKit's just outside the edge.
    private func settle(at place: NSPoint) {
        guard drag == nil, isShowingPointer else { return }
        if holdsDivider {
            guard !surroundings.isPressed() else { return }
            holdsDivider = false
        }
        let point = window.convertPoint(fromScreen: place)
        if surroundings.isInUse(window) {
            let bounds = NSRect(origin: .zero, size: window.frame.size), outer = Theme.edgeGripOutside
            guard bounds.contains(point) else {
                if !isOnDivider, canResize, bounds.insetBy(dx: -outer, dy: -outer).contains(point) { return }
                return letGo(at: place)
            }
            if surroundings.window(place) === window, let found = zone(at: point) {
                if found != (isOnDivider ? .divider : .edges(edges)) { show(found) }
                return
            }
        }
        letGo(at: place)
    }

    private func letGo(at place: NSPoint) {
        edges = []
        isOnDivider = false
        isShowingPointer = false
        restore(at: place)
        confirm()
    }

    /// After a drag, macOS can go on showing the arrows while `NSCursor.current` says they are gone. Setting the arrow once more, or another
    /// pointer first, does nothing then. Having the window apply its cursor rectangles anew does. Only when the arrows are really still there:
    /// done each time, it brings them back at the upper corners. Text, links and dividers have pointers of their own and are left alone.
    private var confirming: Task<Void, Never>?
    private func confirm() {
        confirming?.cancel()
        confirming = Task { [weak self] in
            for _ in 0..<Theme.pointerChecksAfter {
                try? await Task.sleep(for: Theme.pointerCheck)
                guard !Task.isCancelled, let self, !isShowingPointer, surroundings.isInUse(window), NSCursor.current === NSCursor.arrow else { return }
                guard let shown = surroundings.shown(), (Self.arrows + [.resizeLeftRight]).contains(where: { Look($0) == shown }) else { continue }
                surroundings.renew(window)
            }
        }
    }

    /// The arrow, or what the view there wants, which was not told while the pointer was in the zone.
    /// Never with `invalidateCursorRects`: macOS then shows the resize arrows again, while `NSCursor.current` says they are gone.
    private func restore(at place: NSPoint) {
        NSCursor.arrow.set()
        guard let below = surroundings.window(place), let frame = below.contentView?.superview else { return }
        let point = below.convertPoint(fromScreen: place)
        // Text throws an exception at any other kind of event, and that takes a running task down with it.
        guard let event = NSEvent.enterExitEvent(with: .cursorUpdate, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                 windowNumber: below.windowNumber, context: nil, eventNumber: 0, trackingNumber: 0, userData: nil) else { return }
        frame.hitTest(frame.convert(point, from: nil))?.cursorUpdate(with: event)
    }

    private func show(_ found: Zone) {
        switch found {
        case .edges(let found): (edges, isOnDivider) = (found, false)
        case .divider: (edges, isOnDivider) = ([], true)
        }
        isShowingPointer = true
        (isOnDivider ? .resizeLeftRight : pointer(for: edges)).set()
    }

    /// Every pointer that resizes a window. AppKit hands out the same objects each time.
    static let arrows: [NSCursor] = [.left, .right, .top, .bottom, .topLeft, .topRight, .bottomLeft, .bottomRight].flatMap { (position: NSCursor.FrameResizePosition) in
        [.frameResize(position: position, directions: .all), .frameResize(position: position, directions: .outward), .frameResize(position: position, directions: .inward)]
    }

    private func pointer(for edges: WindowEdges) -> NSCursor {
        let position: NSCursor.FrameResizePosition = switch edges {
        case .left: .left
        case .right: .right
        case .top: .top
        case .bottom: .bottom
        case [.top, .left]: .topLeft
        case [.top, .right]: .topRight
        case [.bottom, .left]: .bottomLeft
        default: .bottomRight
        }
        // At its smallest there is only one way to go.
        let size = window.frame.size, least = window.minSize
        let isSmallest = (edges.isDisjoint(with: [.left, .right]) || size.width <= least.width) && (edges.isDisjoint(with: [.top, .bottom]) || size.height <= least.height)
        return .frameResize(position: position, directions: isSmallest ? .outward : .all)
    }

    // MARK: Dragging

    /// On the screen, at the time of the event: the window itself moves while its left side is dragged.
    private func place(of event: NSEvent) -> NSPoint {
        // A window that was never shown has no number, and its events no place on the screen.
        guard window.windowNumber > 0, let place = event.cgEvent?.location, let main = NSScreen.screens.first else { return window.convertPoint(toScreen: event.locationInWindow) }
        return NSPoint(x: place.x, y: main.frame.maxY - place.y)
    }

    private func begin(_ edges: WindowEdges, _ event: NSEvent) {
        if window.isVisible, !window.isKeyWindow { window is NSPanel ? window.orderFront(nil) : window.makeKeyAndOrderFront(nil) }
        show(.edges(edges))
        if event.clickCount == 2, let area = window.screen?.visibleFrame {
            window.setFrame(edges.stretch(window.frame, to: area), display: true)
            return settle(at: place(of: event))
        }
        drag = (edges, window.frame, place(of: event))
    }

    private func move(_ event: NSEvent) {
        guard let drag else { return }
        let now = place(of: event)
        let screen = NSScreen.screens.first { $0.frame.contains(now) } ?? window.screen
        let frame = drag.edges.resize(drag.frame, by: CGVector(dx: now.x - drag.pointer.x, dy: now.y - drag.pointer.y), min: window.minSize, max: window.maxSize,
                                      ceiling: screen?.visibleFrame.maxY ?? .greatestFiniteMagnitude, fromCentre: event.modifierFlags.contains(.option))
        if frame != window.frame { window.setFrame(frame, display: true) }
        show(.edges(drag.edges))
    }

    private func end(_ event: NSEvent) {
        let place = place(of: event)
        move(event)
        drag = nil
        settle(at: place)
    }
}
