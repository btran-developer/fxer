import AppKit
import FXCore
import SwiftUI

/// One friendly screen, the first time. Everything on it works at once and is in Settings too, so closing it is fine.
private struct WelcomeView: View {
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 14) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 84, height: 84).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Hello! This is FXer.").font(Font(Theme.title(26))).foregroundStyle(Color(nsColor: Theme.onSky))
                    Text("Finder’s habits work here, and it knows your projects.").foregroundStyle(Color(nsColor: Theme.onSkySecondary))
                }
            }
            card
        }
        .frame(width: 560)
        .padding(.top, 26).padding(.bottom, 44)
        .frame(width: 860)
        .background(SkyBackground())
        .tint(Color(nsColor: Theme.accent))
        .onExitCommand(perform: close)
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 16) {
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 7) {
                tip("⌘K", "Go to anything, by its name", "⌘G", "See what changed in a project")
                tip("Space", "Preview, with code in colour", "⌘3", "Columns, and ⌘2 for a list")
            }
            .font(.callout)
            Rectangle().fill(Color(nsColor: Theme.line)).frame(height: 1)
            HabitPickers()
            Rectangle().fill(Color(nsColor: Theme.line)).frame(height: 1)
            CodeFolderOffer()
            ViewerToggle()
            CommandInstaller()
            HStack {
                Text("All of this is in Settings, too. ⌥⌘/ opens the manual.").font(.callout).foregroundStyle(Theme.quiet)
                Spacer()
                Button("Start", action: close).keyboardShortcut(.defaultAction).controlSize(.large)
            }
            .padding(.top, 2)
        }
        .padding(26)
        .background {
            RoundedRectangle(cornerRadius: Theme.sheetCorner, style: .continuous).fill(Color(nsColor: Theme.page))
                .shadow(color: Color(nsColor: Theme.shadow), radius: 16, y: 6)
        }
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
            .background(Color(nsColor: Theme.wash), in: .rect(cornerRadius: 5)).gridColumnAlignment(.trailing)
    }
}

private struct SkyBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> SkyView { SkyView(weather: .rain, isAfterRain: true) }
    func updateNSView(_ view: SkyView, context: Context) { if context.environment.colorScheme != context.coordinator.scheme { context.coordinator.scheme = context.environment.colorScheme; view.appearanceDidChange() } }
    func makeCoordinator() -> Shown { Shown() }
    final class Shown { var scheme: ColorScheme? }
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
                    if isAdded { Text("In the sidebar").foregroundStyle(Theme.quiet) } else { Button("Add to Sidebar") { Places.add([found]); isAdded = true }.tint(Color(nsColor: Theme.accentLine)) }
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
            let content = NSHostingController(rootView: WelcomeView { window?.close() })
            // The sky goes all the way up.
            content.safeAreaRegions = []
            let made = NSWindow(contentViewController: content)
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
