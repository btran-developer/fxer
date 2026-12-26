import AppKit
import FXCore
import SwiftUI

/// What people decide first, here and on the welcome screen.
struct HabitPickers: View {
    var showsAgent = false
    @State private var returnRenames = Settings.returnRenames
    @State private var editor = Launcher.shared.preferred(.editor)?.known.id ?? ""
    @State private var terminal = Launcher.shared.preferred(.terminal)?.known.id ?? ""

    var body: some View {
        Form {
            Picker("Return key", selection: $returnRenames) {
                Text("Opens the selected item").tag(false)
                Text("Renames it, as in Finder").tag(true)
            }
            .pickerStyle(.radioGroup)
            Text("F2 always renames, and ⌘O and ⌘↓ always open.").font(.callout).foregroundStyle(Theme.quiet)
            picker("Editor", .editor, "⇧⌘E", $editor).padding(.top, 6)
            picker("Terminal", .terminal, "⇧⌘T", $terminal)
            if showsAgent { AgentSettings() }
        }
        .onChange(of: returnRenames) { Settings.returnRenames = returnRenames }
        .onChange(of: editor) { Settings.editor = editor }
        .onChange(of: terminal) { Settings.terminal = terminal }
    }

    private func picker(_ title: String, _ role: KnownApp.Role, _ keys: String, _ choice: Binding<String>) -> some View {
        Picker("\(title)  \(keys)", selection: choice) {
            let apps = Launcher.shared.apps(role)
            if apps.isEmpty { Text("None found").tag("") }
            ForEach(apps, id: \.known.id) { Text($0.known.name).tag($0.known.id) }
        }
        .fixedSize()
    }
}

/// How much of the painted sky there is.
struct SceneryPicker: View {
    /// All that the words depend on. Read from `Settings` in `body`, they were those of the choice before: it changes only afterwards.
    @State private var scenery = Settings.scenery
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
            Text(scenery.words).font(.callout).foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true)
            if let obstacle = scenery.obstacle(mac) { Text(obstacle).font(.callout).fixedSize(horizontal: false, vertical: true) }
        }
        .onChange(of: scenery) { Settings.scenery = scenery }
        // The menu has it, too.
        .onReceive(NotificationCenter.default.publisher(for: Settings.sceneryDidChange)) { _ in if scenery != Settings.scenery { scenery = Settings.scenery } }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification)) { _ in mac = Settings.macDisplay() }
    }
}

private struct SettingsView: View {
    @State private var rememberedFolders = !Settings.habits.ranked().isEmpty

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SceneryPicker()
            Rectangle().fill(Color(nsColor: Theme.line)).frame(height: 1)
            HabitPickers(showsAgent: true)
            Rectangle().fill(Color(nsColor: Theme.line)).frame(height: 1)
            ViewerToggle()
            CommandInstaller()
            Rectangle().fill(Color(nsColor: Theme.line)).frame(height: 1)
            KeptList()
            Rectangle().fill(Color(nsColor: Theme.line)).frame(height: 1)
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text("Recent folders")
                    Spacer()
                    Button("Forget") { Settings.habits = .init(); rememberedFolders = false }.disabled(!rememberedFolders).tint(Color(nsColor: Theme.accentLine))
                }
                Text("⌘K lists the folders you use most. The list stays on this Mac.").font(.callout).foregroundStyle(Theme.quiet)
            }
        }
        .padding(24)
        .frame(width: 500)
        .tint(Color(nsColor: Theme.accent))
        .background(Color(nsColor: Theme.page))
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
