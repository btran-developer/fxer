import SwiftUI

/// In Settings: all of them, also those that are no longer where they were.
struct KeptList: View {
    @State private var folders = Looking.shared.folders
    /// By the folder, for those that are gone.
    @State private var goes = Self.gone()

    private static func gone() -> [String: Date] { Looking.shared.folders.reduce(into: [:]) { $0[$1.root] = $1.entry?.goes } }
    @State private var tracksAgents = Settings.tracksAgents

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Toggle("Track changes in a project when an agent starts there", isOn: $tracksAgents).onChange(of: tracksAgents) { Settings.tracksAgents = tracksAgents }
            Text("⌥⌘G then shows what it changed, to keep or discard.").font(.callout).foregroundStyle(Theme.quiet)
            Text("Tracked folders").padding(.top, 6)
            ForEach(folders, id: \.root) { folder in
                HStack {
                    VStack(alignment: .leading, spacing: 1) {
                        Text((folder.root as NSString).abbreviatingWithTildeInPath).lineLimit(1).truncationMode(.middle)
                        if let goes = goes[folder.root] {
                            Text("This folder is gone. FXer deletes its copies on \(goes.formatted(.dateTime.month(.wide).day())).").font(.callout).foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Spacer(minLength: 16)
                    Button("Stop…") { Task { await Looking.shared.stop(folder, in: SettingsWindow.window) } }.tint(Theme.paint(Theme.accentLine))
                }
            }
            Text(folders.isEmpty ? "None yet. To start with any folder, choose Track Changes Here in ⌘K." : "Copies of their files stay on this Mac, and only you can read them.")
                .font(.callout).foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true)
        }
        // The daily look may have been hours ago.
        .task { await Looking.shared.tidy() }
        .onReceive(NotificationCenter.default.publisher(for: Looking.didChange)) { _ in (folders, goes) = (Looking.shared.folders, Self.gone()) }
    }
}
