import AppKit
import FXCore

/// How a window is put together: the sky at the back, the places on it, and everything else on one sheet in front.
final class WindowScene: NSViewController {
    let sky = SkyView()
    private(set) lazy var fullScreen = FullScreenSky(sky)
    let sheet: SheetViewController
    let places: PlacesSplit
    private let shade = SheetShade()
    private let sidebar: SidebarViewController
    /// Beside the traffic lights and buttons, on the sky.
    let name = FolderHeader()
    private var appearanceWatch: NSKeyValueObservation?

    var splitView: NSSplitView { places.splitView }

    init(sidebar: SidebarViewController, sheet: SheetViewController) {
        self.sidebar = sidebar
        self.sheet = sheet
        places = PlacesSplit(sidebar: sidebar, sheet: sheet)
        super.init(nibName: nil, bundle: nil)
        addChild(places)
        sidebar.onLayout = { [weak self] in self?.makeWay() }
        name.onLayout = { [weak self] in self?.makeWay() }
        name.onMove = { [weak self] in
            self?.followToolbar()
            self?.view.window?.recalculateKeyViewLoop()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func loadView() {
        view = NSView(frame: NSRect(x: 0, y: 0, width: 980, height: 600))
        for child in [sky, places.view] {
            child.frame = view.bounds
            view.addSubview(child)
        }
        sky.autoresizingMask = [.width, .height]
        // Its right edge yields to the least widths in it, and not the window (500), so that the window can get narrower first, and `Sides`
        // then makes room. Above a divider that is dragged (490), which would otherwise push the preview out of the window.
        let end = places.view.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        end.priority = .init(495)
        places.view.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            places.view.leadingAnchor.constraint(equalTo: view.leadingAnchor), end,
            places.view.topAnchor.constraint(equalTo: view.topAnchor), places.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        // Behind the split view, which would cut its shadow off where the places begin.
        view.addSubview(shade, positioned: .below, relativeTo: places.view)
        sheet.onLayout = { [weak self] in self?.placeShade() }
        // Not the window's own appearance, which a storm changes.
        appearanceWatch = NSApp.observe(\.effectiveAppearance) { [weak self] _, _ in Task { @MainActor in self?.appearanceDidChange() } }
        NotificationCenter.default.addObserver(self, selector: #selector(sceneryDidChange), name: Settings.sceneryDidChange, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(sceneryDidChange), name: Settings.themeDidChange, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(sceneryDidChange), name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
    }

    override func viewDidLayout() {
        super.viewDidLayout()
        placeShade()
        makeWay()
        // Not during layout, which would go on with the old widths.
        if places.view.frame.width > view.bounds.width + 0.5 { RunLoop.main.perform(inModes: [.common]) { [weak self] in MainActor.assumeIsolated { self?.onOverflow?() } } }
    }

    /// What is in the window needs more width than it has.
    var onOverflow: (() -> Void)?

    private func placeShade() {
        let frame = view.convert(sheet.clip.bounds, from: sheet.clip)
        guard shade.frame != frame else { return }
        shade.frame = frame
    }

    /// Tells the sky where the text is, so that clouds stay clear of it.
    private func makeWay() {
        sky.sidebarTextEnd = places.isSidebarHidden ? 0 : sidebar.textEnd(in: sky)
        if name.window != nil { sky.titleEnd = name.convert(name.bounds, to: nil).maxX }
        fullScreen.update()
    }

    /// In full screen the toolbar goes to a window that AppKit makes, and comes back later. Tabs that are opened there have it from the start.
    func followToolbar() {
        guard let window = view.window else { return }
        let host = name.window === window ? nil : name.window
        fullScreen.follow(host)
        // It has a place of its own there, so the buttons have to find the edge of the sheet again: now, and once AppKit has laid it out.
        places.onResize?()
        RunLoop.main.perform(inModes: [.common]) { [weak self] in MainActor.assumeIsolated { self?.places.onResize?() } }
    }

    func show(_ weather: Weather) {
        guard weather != sky.weather else { return }
        sky.show(weather)
        updateAppearance()
        fullScreen.update()
    }

    private func appearanceDidChange() {
        sky.appearanceDidChange()
        fullScreen.strip?.appearanceDidChange()
        updateAppearance()
        fullScreen.update()
    }

    @objc private func sceneryDidChange() {
        updateAppearance()
        fullScreen.update()
    }

    /// In a storm by day the sky is dark, and what stands on it has to be light. The sheet stays as it is.
    func updateAppearance() {
        let isNight = SkyView.isNight, wanted = sky.isDark == isNight ? nil : NSAppearance(named: sky.isDark ? .darkAqua : .aqua)
        guard view.window?.appearance?.name != wanted?.name else { return }
        view.window?.appearance = wanted
        for view in [sheet.view, shade] { view.appearance = wanted == nil ? nil : NSAppearance(named: isNight ? .darkAqua : .aqua) }
    }
}

/// With `EdgeResizer`, which shows the pointers that resize.
class ResizingWindow: NSWindow {
    private(set) lazy var edges = EdgeResizer(self)

    override func sendEvent(_ event: NSEvent) {
        guard !edges.handle(event) else { return }
        super.sendEvent(event)
        edges.didSend(event)
    }
}

final class BrowserWindow: ResizingWindow {
    /// AppKit's Tab order goes through every view, its own passing ones too. When it takes one of those away, the way is
    /// cut there. So those that can take the keyboard are tied to each other directly; hidden ones are skipped as ever.
    override func recalculateKeyViewLoop() {
        super.recalculateKeyViewLoop()
        guard let start = contentView else { return }
        var stops: [NSView] = [], seen: Set<ObjectIdentifier> = []
        var next: NSView? = start
        while let view = next, seen.insert(ObjectIdentifier(view)).inserted {
            if view.acceptsFirstResponder { stops.append(view) }
            next = view.nextKeyView
        }
        // The project's name is in the toolbar, which AppKit leaves out. In full screen that is another window, where Tab can't go.
        if let name = (contentViewController as? WindowScene)?.name.button, name.window === self, !stops.contains(name) { stops.insert(name, at: 0) }
        guard stops.count > 1 else { return }
        for (view, following) in zip(stops, stops.dropFirst() + stops.prefix(1)) { view.nextKeyView = following }
    }
}

/// Lines between parts would cut through the sky.
private final class ClearSplitView: GripSplitView {
    override var dividerColor: NSColor { .clear }
}

/// On the sheet they are lines of its own colour.
private final class SheetSplitView: GripSplitView {
    override var dividerColor: NSColor { Theme.line }
}

/// The places and the sheet, side by side. Not a sidebar in AppKit's sense, whose glass would lie on the sky like a second window.
final class PlacesSplit: GripSplitViewController {
    private let side: NSSplitViewItem
    private let sheet: SheetViewController

    init(sidebar: NSViewController, sheet: SheetViewController) {
        self.sheet = sheet
        side = NSSplitViewItem(viewController: sidebar)
        super.init(ClearSplitView())
        side.minimumThickness = 184
        side.maximumThickness = 320
        side.canCollapse = true
        side.holdingPriority = .init(270)
        addSplitViewItem(side)
        let content = NSSplitViewItem(viewController: sheet)
        content.minimumThickness = 390
        addSplitViewItem(content)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    var isSidebarHidden: Bool { side.isCollapsed }

    /// AppKit's own only knows its own kind of sidebar.
    override func toggleSidebar(_ sender: Any?) {
        let isHidden = !(wanted ?? side.isCollapsed)
        onToggle?(isHidden)
        // Behind a locked screen a slide never ends, and until then `Sides` can't make room.
        // One that is on its way is only turned around by another, because its end sets what was asked for last.
        let isSeen = Motion.isOn && view.window.map { $0.isVisible && $0.occlusionState.contains(.visible) } == true
        guard isSeen || isSliding else { side.isCollapsed = isHidden; onSettle?(); return }
        wanted = isHidden
        slides += 1
        NSAnimationContext.runAnimationGroup { _ in side.animator().isCollapsed = isHidden } completionHandler: { [weak self] in
            MainActor.assumeIsolated { self?.didSlide() }
        }
    }

    private func didSlide() {
        slides -= 1
        // The end of an earlier slide must not undo what was asked for since.
        guard slides == 0, let last = wanted else { return }
        wanted = nil
        if side.isCollapsed != last { side.isCollapsed = last }
        onSettle?()
    }

    var isSliding: Bool { slides > 0 }
    /// Hidden, or on its way there.
    var isLeaving: Bool { wanted ?? side.isCollapsed }
    var sidebar: NSView { side.viewController.view }
    /// For want of room, or because there is room again. At once.
    func setSidebar(isHidden: Bool) { side.isCollapsed = isHidden }
    /// Somebody hides the sidebar, or shows it: before it moves, and once it is there.
    var onToggle: ((Bool) -> Void)?
    var onSettle: (() -> Void)?

    /// Where the sidebar goes while it slides.
    private var wanted: Bool?
    private var slides = 0

    /// Without AppKit's kind of sidebar it says that it can't, and the menu and the keys pass it by. AppKit's own button in the toolbar
    /// doesn't even ask, so the window has one of its own.
    nonisolated override func responds(to selector: Selector!) -> Bool { selector == #selector(NSSplitViewController.toggleSidebar(_:)) || super.responds(to: selector) }

    override func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {
        item.action == #selector(toggleSidebar(_:)) ? true : super.validateUserInterfaceItem(item)
    }

    override func splitViewDidResizeSubviews(_ notification: Notification) {
        super.splitViewDidResizeSubviews(notification)
        sheet.isAlone = side.isCollapsed
        if side.isCollapsed != wasHidden { wasHidden = side.isCollapsed; onHide?() }
        onResize?()
    }

    private var wasHidden = false
    /// For what stands above the divider, in the toolbar.
    var onResize: (() -> Void)?
    /// It went, or came back: by the button, a key or the divider.
    var onHide: (() -> Void)?
}

/// Holds the list and the preview beside it.
final class SheetViewController: NSViewController {
    let split = GripSplitViewController(SheetSplitView())
    fileprivate let clip = NSView()
    fileprivate var onLayout: (() -> Void)?
    private var leading: NSLayoutConstraint!

    /// Without the places, it keeps its distance from the left edge, too.
    var isAlone = false { didSet { if isAlone != oldValue { leading.constant = isAlone ? Theme.sheetMargin : 0 } } }

    init(_ items: [NSSplitViewItem]) {
        super.init(nibName: nil, bundle: nil)
        items.forEach(split.addSplitViewItem)
        addChild(split)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func loadView() {
        view = NSView(frame: NSRect(x: 0, y: 0, width: 780, height: 600))
        clip.wantsLayer = true
        clip.layer?.cornerRadius = Theme.sheetCorner
        clip.layer?.cornerCurve = .continuous
        clip.layer?.masksToBounds = true
        clip.addSubview(split.view)
        split.view.autoresizingMask = [.width, .height]
        split.view.frame = clip.bounds
        clip.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(clip)
        leading = clip.leadingAnchor.constraint(equalTo: view.leadingAnchor)
        NSLayoutConstraint.activate([
            leading, clip.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -Theme.sheetMargin),
            clip.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor), clip.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -Theme.sheetMargin),
        ])
    }

    override func viewDidLayout() {
        super.viewDidLayout()
        onLayout?()
    }
}

/// The sheet's colour and its soft shadow.
private final class SheetShade: NSView {
    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        layer?.cornerRadius = Theme.sheetCorner
        layer?.cornerCurve = .continuous
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() {
        layer?.backgroundColor = Theme.page.cgColor
        layer?.shadowColor = Theme.shadow.cgColor
        layer?.shadowOpacity = 1
        layer?.shadowRadius = 12
        layer?.shadowOffset = CGSize(width: 0, height: -3)
    }

    override func layout() {
        super.layout()
        layer?.masksToBounds = false
        layer?.shadowPath = CGPath(roundedRect: bounds, cornerWidth: Theme.sheetCorner, cornerHeight: Theme.sheetCorner, transform: nil)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }
}
