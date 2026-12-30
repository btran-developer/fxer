import AppKit
import FXCore

/// The lists of changes as words beside each other, above the narrow list. The chosen one has a line under it. Names without room are in a menu at the end, and never turn into symbols.
/// For the keyboard it is one place: Tab goes there, the arrow keys go from list to list.
final class ChangesTabs: NSView {
    struct Item: Equatable { var name: String, count: Int?, help: String }
    var onPick: ((Int) -> Void)?
    private(set) var items: [Item] = []
    private(set) var chosen = 0
    /// One for each list, also for those in the menu.
    private(set) var tabs: [TabButton] = []
    let more = TabButton()
    private(set) var fit = TabFit(shown: [], menu: .none)
    /// Above and below the words all of the bar takes a click, and so does half of the gap at each side.
    static let gap: CGFloat = 12
    /// A menu that is open waits for a person.
    var present: (NSMenu, NSView) -> Void = { menu, view in menu.popUp(positioning: nil, at: NSPoint(x: 0, y: view.bounds.maxY + 2), in: view) }

    init() {
        super.init(frame: .zero)
        more.set("More", isChosen: false, hasMenu: true)
        more.isNamed = false
        more.onClick = { [weak self] in self?.openMenu() }
        more.onStep = { [weak self] in self?.step($0) }
        more.toolTip = "The other lists"
        more.isHidden = true
        addSubview(more)
        setAccessibilityElement(true)
        setAccessibilityRole(.tabGroup)
        setAccessibilityLabel("Which changes")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    func show(_ new: [Item], chosen index: Int) {
        guard new != items || index != chosen else { return }
        (items, chosen) = (new, index)
        while tabs.count < items.count {
            let tab = TabButton(), index = tabs.count
            tab.onClick = { [weak self] in self?.clicked(index) }
            tab.onStep = { [weak self] in self?.step($0) }
            tabs.append(tab)
            // Before “More”, for VoiceOver.
            addSubview(tab, positioned: .below, relativeTo: more)
        }
        while tabs.count > items.count { tabs.removeLast().removeFromSuperview() }
        place()
        window?.recalculateKeyViewLoop()
    }

    override func setFrameSize(_ size: NSSize) {
        super.setFrameSize(size)
        place()
    }

    private func place() {
        guard bounds.width > 0, !items.isEmpty else { return }
        let hadKeyboard = (window?.firstResponder as? TabButton).map { $0.superview === self } ?? false
        for (index, tab) in tabs.enumerated() { tab.set(items[index].name, isChosen: index == chosen, hasMenu: false) }
        let half = Self.gap / 2
        fit = TabFit(tabs.map(\.full), chosen: chosen, more: more.full, gap: Self.gap, in: bounds.width - Self.gap)
        var x: CGFloat = 0
        for (index, tab) in tabs.enumerated() {
            tab.isHidden = !fit.shown.contains(index)
            tab.toolTip = items[index].help
            if fit.menu == .name, index == chosen { tab.set(items[index].name, isChosen: true, hasMenu: true) }
            guard !tab.isHidden else { continue }
            tab.frame = NSRect(x: x, y: 0, width: min(tab.full, max(0, bounds.width - Self.gap)) + 2 * half, height: bounds.height)
            x = tab.frame.maxX
        }
        more.isHidden = fit.menu != .more
        more.frame = NSRect(x: x, y: 0, width: more.full + 2 * half, height: bounds.height)
        for tab in tabs { tab.isStop = tab.isChosen }
        more.isStop = true
        // The one that had it can be another one now, or in the menu.
        if hadKeyboard, let now = window?.firstResponder, now !== more || more.isHidden, let stop, now !== stop { window?.makeFirstResponder(stop) }
    }

    /// Where Tab arrives.
    var stop: TabButton? { tabs.indices.contains(chosen) ? tabs[chosen] : nil }

    private func clicked(_ index: Int) {
        if index == chosen, fit.menu == .name { openMenu() } else if index != chosen { onPick?(index) }
    }

    /// Through all lists, also those in the menu: a chosen one is always on show.
    private func step(_ by: Int) {
        let next = chosen + by
        if items.indices.contains(next) { onPick?(next) }
    }

    private func openMenu() {
        let menu = makeMenu()
        if let view = fit.menu == .more ? more : stop { present(menu, view) }
    }

    /// What isn’t on show, or all when there is room for one name only.
    func makeMenu() -> NSMenu {
        let menu = NSMenu(), listed = items.indices.filter { fit.menu == .name || !fit.shown.contains($0) }
        menu.autoenablesItems = false
        let end = NSMenuItem.countEnd(for: listed.map { items[$0].name })
        for index in listed {
            let item = NSMenuItem(title: items[index].name, action: #selector(picked), keyEquivalent: "")
            item.target = self
            item.tag = index
            item.state = index == chosen ? .on : .off
            item.toolTip = items[index].help
            if let count = items[index].count { item.show(count: count.formatted(), endingAt: end) }
            menu.addItem(item)
        }
        return menu
    }

    @objc private func picked(_ sender: NSMenuItem) { if sender.tag != chosen { onPick?(sender.tag) } }
}

/// One word, or a name with an arrow that opens the menu.
final class TabButton: NSButton {
    var onClick: (() -> Void)?
    /// The arrow keys: one to the left or to the right.
    var onStep: ((Int) -> Void)?
    /// Whether it is a list, and not the way to the others.
    var isNamed = true
    /// Tab goes to one of them only.
    var isStop = false
    private(set) var isChosen = false, hasMenu = false
    /// The width of its words and its arrow.
    private(set) var full: CGFloat = 0
    private var isHovered = false { didSet { if isHovered != oldValue { needsDisplay = true } } }

    init() {
        super.init(frame: .zero)
        isBordered = false
        setButtonType(.momentaryChange)
        target = self
        action = #selector(clicked)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func set(_ text: String, isChosen chosen: Bool, hasMenu menu: Bool) {
        guard text != title || chosen != isChosen || menu != hasMenu else { return }
        (title, isChosen, hasMenu) = (text, chosen, menu)
        full = (words(text).size().width + (menu ? Self.arrow : 0)).rounded(.up)
        setAccessibilityLabel(text)
        needsDisplay = true
    }

    private static let arrow: CGFloat = 12

    /// Easier to see for whoever asks macOS for that.
    private var isStrong: Bool { Settings.macDisplay().increasesContrast }
    private func words(_ text: String) -> NSAttributedString {
        NSAttributedString(string: text, attributes: [.font: Theme.font(11.5, isChosen ? .semibold : .medium), .foregroundColor: isChosen || isHovered || isHighlighted || isStrong ? Theme.text : Theme.secondary])
    }

    override var isFlipped: Bool { true }
    override var isHighlighted: Bool { didSet { needsDisplay = true } }

    /// Where the words are, which can be less than all of them in the very narrowest list.
    private var inside: NSRect { bounds.insetBy(dx: ChangesTabs.gap / 2, dy: 0) }
    /// As it is drawn. A long name loses its middle, and keeps its arrow.
    private(set) var shownText = ""

    override func draw(_ dirtyRect: NSRect) {
        let room = inside.width - (hasMenu ? Self.arrow : 0)
        var most = title.count
        while most > 3, words(shorter(most)).size().width.rounded(.down) > room { most -= 1 }
        shownText = shorter(most)
        let text = words(shownText), size = text.size()
        text.draw(at: NSPoint(x: inside.minX, y: ((bounds.height - size.height) / 2).rounded()))
        if hasMenu, let image = NSImage(systemSymbolName: Theme.Icon.menu, accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: 8, weight: .bold).applying(.init(paletteColors: [isStrong ? Theme.text : Theme.secondary]))) {
            image.draw(in: NSRect(x: (inside.minX + size.width + 4).rounded(), y: ((bounds.height - image.size.height) / 2).rounded() + 1, width: image.size.width, height: image.size.height), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        }
        guard isChosen else { return }
        Theme.accentLine.setFill()
        let high: CGFloat = isStrong ? 3 : 2
        NSRect(x: inside.minX, y: bounds.maxY - high, width: inside.width, height: high).fill()
    }

    private func shorter(_ most: Int) -> String { most < title.count ? PathFormats.shortened(title, to: most) : title }

    // MARK: Keyboard and VoiceOver

    override var canBecomeKeyView: Bool { isStop && super.canBecomeKeyView }
    override var focusRingMaskBounds: NSRect { bounds.insetBy(dx: 2, dy: 7) }
    override func drawFocusRingMask() { NSBezierPath(roundedRect: focusRingMaskBounds, xRadius: Theme.buttonCorner, yRadius: Theme.buttonCorner).fill() }

    override func keyDown(with event: NSEvent) {
        guard event.modifierFlags.isDisjoint(with: [.command, .option, .control, .shift]) else { return super.keyDown(with: event) }
        switch event.specialKey {
        case .leftArrow: onStep?(-1)
        case .rightArrow: onStep?(1)
        case .downArrow where hasMenu: onClick?()
        default: super.keyDown(with: event)
        }
    }

    // macOS has tabs as radio buttons of a special kind. One that opens a menu is a pop-up button, which says the name as its value.
    override func accessibilityRole() -> NSAccessibility.Role? { hasMenu ? .popUpButton : .radioButton }
    override func accessibilitySubrole() -> NSAccessibility.Subrole? { hasMenu ? nil : .tabButtonSubrole }
    override func accessibilityRoleDescription() -> String? { hasMenu ? NSAccessibility.Role.popUpButton.description(with: nil) : NSAccessibility.Role.radioButton.description(with: .tabButtonSubrole) }
    override func accessibilityValue() -> Any? { hasMenu ? (isNamed ? title : nil) : NSNumber(value: isChosen) }
    override func isAccessibilitySelected() -> Bool { isChosen }
    override func accessibilityPerformShowMenu() -> Bool {
        guard hasMenu else { return false }
        onClick?()
        return true
    }

    override func mouseEntered(with event: NSEvent) { isHovered = true }
    override func mouseExited(with event: NSEvent) { isHovered = false }
    @objc private func clicked() { onClick?() }
}
