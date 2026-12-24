import AppKit
import SwiftUI

private struct SettingsView: View {
    @State private var returnRenames = Settings.returnRenames

    var body: some View {
        Form {
            Picker("Return key", selection: $returnRenames) {
                Text("Opens the selected item").tag(false)
                Text("Renames it, as in Finder").tag(true)
            }
            .pickerStyle(.radioGroup)
            Text("F2 always renames, and ⌘O and ⌘↓ always open.").font(.callout).foregroundStyle(.secondary)
        }
        .padding(24)
        .fixedSize()
        .onChange(of: returnRenames) { Settings.returnRenames = returnRenames }
    }
}

enum SettingsWindow {
    private static var window: NSWindow?

    static func show() {
        if window == nil {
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
