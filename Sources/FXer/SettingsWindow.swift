import AppKit
import FXCore
import SwiftUI

/// What people decide first, here and on the welcome screen.
struct HabitPickers: View {
    var showsAgent = false
    @State private var returnRenames = Settings.returnRenames
    @State private var editor = Launcher.shared.choice(.editor)
    @State private var terminal = Launcher.shared.choice(.terminal)

    var body: some View {
        Form {
            Picker("Return key", selection: $returnRenames) {
                Text("Opens the selected item").tag(false)
                Text("Renames it, as in Finder").tag(true)
            }
            .pickerStyle(.radioGroup)
            Text("F2 always renames, and ⌘O and ⌘↓ always open.").font(.callout).foregroundStyle(Theme.quiet)
            ChoicePicker(title: "Editor  ⇧⌘E", choice: editor) { Settings.editor = $0; look() }.padding(.top, 6)
            ChoicePicker(title: "Terminal  ⇧⌘T", choice: terminal) { Settings.terminal = $0; look() }
            if showsAgent { AgentSettings() }
        }
        .onChange(of: returnRenames) { Settings.returnRenames = returnRenames }
        .onReceive(NotificationCenter.default.publisher(for: Launcher.didChange)) { _ in look() }
    }

    private func look() { (editor, terminal) = (Launcher.shared.choice(.editor), Launcher.shared.choice(.terminal)) }
}

/// Saves only what somebody picks here, and says when something else is used.
struct ChoicePicker: View {
    let title: String
    let choice: Choice
    var isLooking = false
    let pick: (String) -> Void

    var body: some View {
        Picker(title, selection: Binding(get: { choice.picked }, set: { if !$0.isEmpty { pick($0) } })) {
            if choice.options.isEmpty { Text("None found").tag("") }
            ForEach(choice.options) { Text($0.name).tag($0.id) }
        }
        .fixedSize()
        if !isLooking, let words = choice.words { Text(words).font(.callout).fixedSize(horizontal: false, vertical: true) }
    }
}

/// How much of the painted sky there is.
struct SceneryPicker: View {
    /// All that the words depend on. Read from `Settings` in `body`, they were those of the choice before: it changes only afterwards.
    @State private var scenery = Settings.scenery
    @State private var theme = Settings.theme
    @State private var mac = Settings.macDisplay()

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Picker("Scenery", selection: $scenery) {
                Text("Full").tag(Scenery.full)
                Text("Soft").tag(Scenery.soft)
                Text("Off").tag(Scenery.off)
            }
            .pickerStyle(.segmented)
            .fixedSize()
            Text(scenery.words(in: theme)).font(.callout).foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true)
            if let obstacle = scenery.obstacle(mac) { Text(obstacle).font(.callout).fixedSize(horizontal: false, vertical: true) }
        }
        .onChange(of: scenery) { Settings.scenery = scenery }
        // The menu has it, too.
        .onReceive(NotificationCenter.default.publisher(for: Settings.sceneryDidChange)) { _ in if scenery != Settings.scenery { scenery = Settings.scenery } }
        .onReceive(NotificationCenter.default.publisher(for: Settings.themeDidChange)) { _ in theme = Settings.theme }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification)) { _ in mac = Settings.macDisplay() }
    }
}

struct RecentFolders: View {
    @State private var rememberedFolders = !Settings.habits.ranked().isEmpty

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text("Recent folders")
                Spacer()
                Button("Forget") { Settings.habits = .init(); rememberedFolders = false }.disabled(!rememberedFolders).tint(Theme.paint(Theme.accentLine))
            }
            Text("⌘K lists the folders you use most. The list stays on this Mac.").font(.callout).foregroundStyle(Theme.quiet)
        }
        .onReceive(NotificationCenter.default.publisher(for: Settings.habitsDidChange)) { _ in rememberedFolders = !Settings.habits.ranked().isEmpty }
    }
}

private struct SettingsView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ThemePicker()
            SceneryPicker()
            Rectangle().fill(Theme.paint(Theme.line)).frame(height: 1)
            HabitPickers(showsAgent: true)
            Rectangle().fill(Theme.paint(Theme.line)).frame(height: 1)
            ViewerToggle()
            AgentConnector()
            Rectangle().fill(Theme.paint(Theme.line)).frame(height: 1)
            KeptList()
            Rectangle().fill(Theme.paint(Theme.line)).frame(height: 1)
            RecentFolders()
            Rectangle().fill(Theme.paint(Theme.line)).frame(height: 1)
            UpdateToggle()
        }
        .padding(24)
        .frame(width: 500)
        .tint(Theme.paint(Theme.accent))
        .background(Theme.paint(Theme.page))
    }
}

/// As high as the settings are, and no higher than the screen: then they scroll. Each new setting made the window higher, until the last one was below a small display.
final class SettingsController: NSViewController {
    let scroll = QuietScrollView()
    private let page = NSHostingView(rootView: SettingsView())
    private lazy var most = scroll.heightAnchor.constraint(lessThanOrEqualToConstant: 10_000)
    private var focus: NSKeyValueObservation?
    private var lastHeight: CGFloat = 0

    override func loadView() {
        scroll.drawsBackground = false
        scroll.horizontalScrollElasticity = .none
        scroll.verticalScrollElasticity = .none
        scroll.documentView = page
        page.sizingOptions = [.intrinsicContentSize]
        page.translatesAutoresizingMaskIntoConstraints = false
        page.setContentHuggingPriority(.required, for: .vertical)
        page.setContentCompressionResistancePriority(.required, for: .vertical)
        // Stronger than the window's wish to stay as it is, so that it follows when a line of words comes or goes.
        let whole = scroll.heightAnchor.constraint(equalTo: page.heightAnchor)
        whole.priority = .init(600)
        NSLayoutConstraint.activate([
            scroll.widthAnchor.constraint(equalToConstant: 500), whole, most,
            page.topAnchor.constraint(equalTo: scroll.contentView.topAnchor), page.leadingAnchor.constraint(equalTo: scroll.contentView.leadingAnchor),
            page.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor),
        ])
        view = scroll
    }

    /// Asked again each time Settings are shown, because the display can be another one by then.
    func fit() {
        guard let window = view.window else { return }
        let bar = window.frame.height - window.contentLayoutRect.height
        most.constant = WindowFit.height(of: .greatestFiniteMagnitude, below: bar, in: SettingsWindow.room(window).height)
        window.layoutIfNeeded()
        follow(window)
    }

    /// Wherever the keyboard goes, by Tab or otherwise, can be seen.
    private func follow(_ window: NSWindow) {
        guard focus == nil else { return }
        focus = window.observe(\.firstResponder) { [weak self] window, _ in
            MainActor.assumeIsolated {
                guard let self, let used = window.firstResponder as? NSView, used !== self.page, used.isDescendant(of: self.page) else { return }
                self.reveal(used)
            }
        }
    }

    /// Clear of the fade at the edge.
    func reveal(_ view: NSView) { view.scrollToVisible(view.bounds.insetBy(dx: 0, dy: -Theme.fade)) }

    override func viewDidLayout() {
        super.viewDidLayout()
        guard let window = view.window, window.frame.height != lastHeight else { return }
        lastHeight = window.frame.height
        let place = WindowFit.place(window.frame, in: SettingsWindow.room(window))
        if place != window.frame { window.setFrameOrigin(place.origin) }
    }
}

enum SettingsWindow {
    private(set) static var window: NSWindow?
    /// Where windows can be on the screen of this one. Checks pretend another.
    static var room: (NSWindow) -> NSRect = { ($0.screen ?? .main)?.visibleFrame ?? $0.frame }

    static func make() -> NSWindow {
        let made = NSWindow(contentViewController: SettingsController())
        made.title = "Settings"
        made.styleMask = [.titled, .closable]
        made.titlebarAppearsTransparent = true
        made.backgroundColor = Theme.page
        made.isReleasedWhenClosed = false
        made.tabbingMode = .disallowed
        (made.contentViewController as? SettingsController)?.fit()
        made.center()
        made.setFrameOrigin(WindowFit.place(made.frame, in: room(made)).origin)
        return made
    }

    static func show() {
        // Made anew each time, to show the apps installed now.
        if window?.isVisible != true { window = make() } else { (window?.contentViewController as? SettingsController)?.fit() }
        window?.makeKeyAndOrderFront(nil)
    }
}
