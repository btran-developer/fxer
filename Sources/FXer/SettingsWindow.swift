import AppKit
import FXCore
import SwiftUI

/// What people decide first, here and on the welcome screen.
struct HabitPickers: View {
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
            Text("F2 always renames, and ⌘O and ⌘↓ always open.").font(.callout).foregroundStyle(.secondary)
            picker("Editor", .editor, "⇧⌘E", $editor).padding(.top, 6)
            picker("Terminal", .terminal, "⇧⌘T", $terminal)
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

private struct SettingsView: View {
    @State private var rememberedFolders = !Settings.habits.ranked().isEmpty

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HabitPickers()
            Divider()
            ViewerToggle()
            CommandInstaller()
            Divider()
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text("Recent folders")
                    Spacer()
                    Button("Forget") { Settings.habits = .init(); rememberedFolders = false }.disabled(!rememberedFolders)
                }
                Text("⌘K lists the folders you use most. The list stays on this Mac.").font(.callout).foregroundStyle(.secondary)
            }
        }
        .padding(24)
        .frame(width: 500)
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
            made.isReleasedWhenClosed = false
            made.tabbingMode = .disallowed
            made.center()
            window = made
        }
        window?.makeKeyAndOrderFront(nil)
    }
}
