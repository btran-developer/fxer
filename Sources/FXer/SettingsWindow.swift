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

enum SettingsWindow {
    private(set) static var window: NSWindow?

    static func show() {
        // Made anew each time, to show the apps installed now.
        if window?.isVisible != true {
            let made = NSWindow(contentViewController: NSHostingController(rootView: SettingsView()))
            made.title = "Settings"
            made.styleMask = [.titled, .closable]
            made.titlebarAppearsTransparent = true
            made.backgroundColor = Theme.page
            made.isReleasedWhenClosed = false
            made.tabbingMode = .disallowed
            made.center()
            window = made
        }
        window?.makeKeyAndOrderFront(nil)
    }
}
