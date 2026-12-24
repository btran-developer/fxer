import FXCore
import SwiftUI

/// What a folder without rows says, and the one step that helps.
enum FolderState: Equatable {
    case loading, empty
    case onlyHidden(Int)
    case noMatches(String, canWiden: Bool)
    case failed(ListingError)
    case clean, noCommits, nothingRecent
}

struct FolderStateView: View {
    let state: FolderState
    let folderName: String
    let showHidden: () -> Void
    let goToNearest: () -> Void
    let retry: () -> Void
    let widen: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hasAppeared = false

    var body: some View {
        Group {
            switch state {
            case .loading:
                ProgressView("Reading \(folderName)…").controlSize(.small)
            case .empty:
                ContentUnavailableView("Nothing here yet", systemImage: Theme.Icon.empty,
                                       description: Text("New files show up here by themselves."))
            case .onlyHidden(let count):
                ContentUnavailableView {
                    Label("Only hidden items here", systemImage: Theme.Icon.hidden)
                } description: {
                    Text(count == 1 ? "1 hidden item" : "\(count) hidden items")
                } actions: {
                    Button("Show Hidden Files", action: showHidden)
                }
            case .noMatches(let text, let canWiden):
                ContentUnavailableView {
                    Label("No name contains “\(text)”", systemImage: Theme.Icon.filter)
                } description: {
                    Text(canWiden ? "Only this folder was searched." : "Subfolders were searched too.")
                } actions: {
                    if canWiden { Button("Search Subfolders", action: widen) }
                }
            case .clean:
                ContentUnavailableView {
                    Label("All clean", systemImage: Theme.Icon.allClean).symbolEffect(.bounce, value: hasAppeared)
                } description: {
                    Text("Nothing changed since your last commit. Good time for a coffee.")
                }
                .onAppear { if !reduceMotion { hasAppeared = true } }
            case .noCommits:
                ContentUnavailableView("Nothing to compare yet", systemImage: Theme.Icon.empty, description: Text("There are no commits, and no files either."))
            case .nothingRecent:
                ContentUnavailableView("Quiet in here", systemImage: Theme.Icon.quiet, description: Text("No file was modified in that time."))
            case .failed(let error): failure(error)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder private func failure(_ error: ListingError) -> some View {
        switch error {
        case .notFound:
            ContentUnavailableView {
                Label("This folder is gone", systemImage: Theme.Icon.missingFolder)
            } description: {
                Text("“\(folderName)” was moved, renamed or deleted.")
            } actions: {
                Button("Go to Nearest Folder", action: goToNearest)
            }
        case .noPermission(byPrivacySettings: true):
            ContentUnavailableView {
                Label("macOS is keeping this folder private", systemImage: Theme.Icon.locked)
            } description: {
                Text("To see “\(folderName)”, allow FXer in System Settings › Privacy & Security.")
            } actions: {
                Button("Open Privacy Settings") {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")!)
                }
                Button("Try Again", action: retry)
            }
        case .noPermission:
            ContentUnavailableView {
                Label("You can’t open this folder", systemImage: Theme.Icon.locked)
            } description: {
                Text("Your account has no permission to read “\(folderName)”.")
            } actions: {
                Button("Try Again", action: retry)
            }
        case .notAFolder:
            ContentUnavailableView("“\(folderName)” is not a folder", systemImage: Theme.Icon.document)
        case .other:
            ContentUnavailableView {
                Label("Couldn’t read this folder", systemImage: Theme.Icon.problem)
            } description: {
                Text(error.systemMessage)
            } actions: {
                Button("Try Again", action: retry)
            }
        }
    }
}
