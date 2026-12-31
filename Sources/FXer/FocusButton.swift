import AppKit

/// At the end of the preview's heading, beside a list of changes: gives the code nearly all of the window, and takes that back.
final class FocusButton: NSButton {
    var onClick: (() -> Void)?

    init() {
        super.init(frame: .zero)
        setButtonType(.pushOnPushOff)
        bezelStyle = .accessoryBarAction
        controlSize = .small
        imagePosition = .imageOnly
        setAccessibilityLabel("Focused Layout")
        target = self
        action = #selector(clicked)
        show(nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// - Parameter isFocused: nil where there is no such layout.
    func show(_ isFocused: Bool?) {
        isHidden = isFocused == nil
        let isOn = isFocused == true
        image = NSImage(systemSymbolName: isOn ? Theme.Icon.unfocus : Theme.Icon.focus, accessibilityDescription: "Focused Layout")
        state = isOn ? .on : .off
        bezelColor = isOn ? Theme.accent : nil
        // Lit, macOS draws the symbol white by itself, and black when it is given a colour.
        contentTintColor = isOn ? nil : Theme.accentLine
        toolTip = isOn ? "Leave the Focused Layout (⌘E or esc)" : "Focused Layout: nearly all of the window for the code (⌘E)"
    }

    @objc private func clicked() { onClick?() }
}
