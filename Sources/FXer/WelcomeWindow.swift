import AppKit
import FXCore
import SwiftUI

/// One friendly screen, the first time. Everything on it works at once and is in Settings too, so closing it is fine.
private struct WelcomeView: View {
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 14) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 60, height: 60).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Hello! This is FXer.").font(.title2.weight(.semibold))
                    Text("Finder’s habits work here, and it knows your projects.").foregroundStyle(.secondary)
                }
            }
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 7) {
                tip("⌘K", "Go to anything, by its name", "⌘G", "See what changed in a project")
                tip("Space", "Preview, with code in colour", "⌘3", "Columns, and ⌘2 for a list")
            }
            .font(.callout)
            Divider()
            HabitPickers()
            Divider()
            CodeFolderOffer()
            ViewerToggle()
            CommandInstaller()
            HStack {
                Text("All of this is in Settings, too. ⌘? opens the manual.").font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button("Start", action: close).keyboardShortcut(.defaultAction).controlSize(.large)
            }
            .padding(.top, 4)
        }
        .padding([.horizontal, .bottom], 26).padding(.top, 6)
        .frame(width: 560)
        .onExitCommand(perform: close)
    }

    private func tip(_ keyA: String, _ a: String, _ keyB: String, _ b: String) -> some View {
        GridRow {
            key(keyA)
            Text(a)
            key(keyB)
            Text(b)
        }
    }

    private func key(_ text: String) -> some View {
        Text(text).font(.callout.weight(.medium)).padding(.horizontal, 7).padding(.vertical, 2)
            .background(.quaternary, in: .rect(cornerRadius: 5)).gridColumnAlignment(.trailing)
    }
}

/// Only there when a folder that looks like the one for code is found, and not in the sidebar yet.
private struct CodeFolderOffer: View {
    @State private var found: String?
    @State private var isAdded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let found {
                HStack {
                    Text("Your code seems to be in **\((found as NSString).abbreviatingWithTildeInPath)**")
                    Spacer(minLength: 16)
                    if isAdded { Text("In the sidebar").foregroundStyle(.secondary) } else { Button("Add to Sidebar") { Places.add([found]); isAdded = true } }
                }
            }
        }
        .task { found = await Places.findCodeFolder() }
    }
}

enum WelcomeWindow {
    private(set) static var window: NSWindow?

    static func show() {
        if window?.isVisible != true {
            let made = NSWindow(contentViewController: NSHostingController(rootView: WelcomeView { window?.close() }))
            made.title = "Welcome to FXer"
            made.styleMask = [.titled, .closable, .fullSizeContentView]
            made.titleVisibility = .hidden
            made.titlebarAppearsTransparent = true
            made.isMovableByWindowBackground = true
            made.isReleasedWhenClosed = false
            made.tabbingMode = .disallowed
            made.center()
            window = made
        }
        Settings.hasWelcomed = true
        window?.makeKeyAndOrderFront(nil)
    }
}
