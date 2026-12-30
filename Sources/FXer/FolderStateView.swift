import FXCore
import SwiftUI

/// What a folder without rows says, and the one step that helps.
enum FolderState: Equatable {
    case loading, empty
    case onlyHidden(Int)
    case noMatches(String, canWiden: Bool)
    case failed(ListingError)
    case clean, noCommits, nothingRecent
    /// macOS shows what is in there only to apps that may read everything.
    case privateTrash, emptyTrash
    /// Review Changes: before it was turned on here, and after.
    case notKept(String), copying(String, Int, Int), allSeen, keptUnreadable, noAnswers
    /// A branch that changes nothing, or can't be compared.
    case branch(BranchLook.Found.Message)
    /// The storage view: nothing takes any room, or FXer never looks in here.
    case noStorage, notCounted(String)
}

/// A picture, a title and a line, and what can be done about it.
private struct Message<Actions: View>: View {
    let title: String
    var icon = ""
    var picture: NSImage?
    var colour = Theme.accentLine
    var text = ""
    @ViewBuilder let actions: Actions

    init(_ title: String, icon: String = "", picture: NSImage? = nil, colour: NSColor = Theme.accentLine, text: String = "", @ViewBuilder actions: () -> Actions = { EmptyView() }) {
        self.title = title
        self.icon = icon
        self.picture = picture
        self.colour = colour
        self.text = text
        self.actions = actions()
    }

    /// In a low window the picture goes first, because the words and the buttons are what helps.
    var body: some View {
        ViewThatFits(in: .vertical) {
            words(hasPicture: true, isWhole: true)
            words(hasPicture: false, isWhole: true)
            words(hasPicture: false, isWhole: false)
        }
        .multilineTextAlignment(.center)
        .tint(Theme.paint(Theme.accentLine))
    }

    private func words(hasPicture: Bool, isWhole: Bool) -> some View {
        VStack(spacing: 0) {
            if hasPicture {
                Group {
                    if let picture { Image(nsImage: picture) } else { Image(systemName: icon).font(Font(Theme.font(34))).foregroundStyle(Theme.paint(colour)) }
                }
                .accessibilityHidden(true)
                .padding(.bottom, 12)
            }
            Text(title).font(Font(Theme.title(19))).foregroundStyle(Theme.paint(Theme.text)).lineLimit(2).truncationMode(.middle).fixedSize(horizontal: false, vertical: isWhole).accessibilityAddTraits(.isHeader).help(title)
            if !text.isEmpty { Text(text).foregroundStyle(Theme.paint(Theme.secondary)).fixedSize(horizontal: false, vertical: isWhole).padding(.top, 3).help(text) }
            VStack(spacing: 8) { actions }.padding(.top, 14)
        }
        .padding(hasPicture ? 24 : 12)
    }
}

struct FolderStateView: View {
    let state: FolderState
    let folderName: String
    let showHidden: () -> Void
    let goToNearest: () -> Void
    let retry: () -> Void
    let widen: () -> Void
    var emptyTrash: () -> Void = {}
    var keep: () -> Void = {}
    var chooseBranch: () -> Void = {}
    var fetchAgain: () -> Void = {}
    var stopFetching: () -> Void = {}
    var chooseTarget: () -> Void = {}
    var stopKeeping: () -> Void = {}

    var body: some View {
        Group {
            switch state {
            case .loading:
                ProgressView("Reading \(folderName)…").controlSize(.small)
            case .empty:
                Message("Clear skies", picture: Pictures.clearSkies, text: "New files show up here by themselves.")
            case .onlyHidden(let count):
                Message("Only hidden items here", icon: Theme.Icon.hidden, text: count == 1 ? "1 hidden item" : "\(count) hidden items") {
                    Button("Show Hidden Files", action: showHidden)
                }
            case .noMatches(let text, let canWiden):
                Message("No name contains “\(text)”", icon: Theme.Icon.filter, text: canWiden ? "Only this folder was searched." : "Subfolders were searched too.") {
                    if canWiden { Button("Search Subfolders", action: widen) }
                }
            case .clean:
                Message("All clean", icon: Theme.Icon.clear, colour: Theme.warm, text: "Nothing changed since your last commit. Good time for a coffee.")
            case .noCommits:
                Message("Nothing to compare yet", icon: Theme.Icon.empty, text: "There are no commits, and no files either.")
            case .nothingRecent:
                Message("Quiet in here", icon: Theme.Icon.quiet, text: "No file was modified in that time.")
            case .notKept(let name):
                Message("Track changes in “\(name)”?", icon: Theme.Icon.looked, text: "From then on, this list shows every file that an agent or you changed, to keep or discard.\nFXer keeps copies of the files on this Mac, which take almost no space until the files change.") {
                    Button("Track Changes Here", action: keep).buttonStyle(.borderedProminent).tint(Theme.paint(Theme.accent))
                }
            case .copying(let name, let done, let total):
                VStack(spacing: 12) {
                    ProgressView(value: total > 0 ? Double(done) / Double(total) : nil) { Text("Copying the files of “\(name)”…") }.frame(maxWidth: 260)
                    Button("Stop", action: stopKeeping)
                }
            case .allSeen:
                Message("Nothing to review", icon: Theme.Icon.clear, colour: Theme.warm, text: "FXer tracks this folder. Whatever changes from now on is listed here, also while FXer is closed.")
            case .noAnswers:
                Message("No comments to check", icon: Theme.Icon.askedComment, text: "Comment on what your agent did, then tell it to go through them, or copy them for it.\nThen this list shows what became of each one, and what else changed.")
            case .keptUnreadable:
                Message("FXer can’t compare this folder", icon: Theme.Icon.problem, text: "The folder or FXer’s copies can’t be read. If it stays like this, stop and start again.") {
                    Button("Stop Tracking…", action: stopKeeping)
                }
            case .branch(let message):
                Message(message.title, icon: Theme.Icon.merge, text: message.text) {
                    if let command = message.command { CommandToTry(command: command) }
                    switch message.help {
                    case .branch: Button("Choose Another Branch…", action: chooseBranch)
                    case .target: Button("Choose Target Branch…", action: chooseTarget)
                    case .again: Button("Try Again", action: retry)
                    case .stop: Button("Stop", action: stopFetching)
                    case .fetchAgain:
                        Button("Fetch Again", action: fetchAgain)
                        Button("Choose Another Branch…", action: chooseBranch)
                    case .nothing: Button("Choose Another Branch…", action: chooseBranch)
                    }
                }
            case .noStorage:
                Message("Nothing in here takes up space", picture: Pictures.clearSkies)
            case .notCounted(let why):
                Message("FXer doesn’t look in here", icon: Theme.Icon.locked, text: why)
            case .emptyTrash:
                Message("The Trash is empty", picture: Pictures.clearSkies)
            case .privateTrash:
                Message("The Trash opens in Finder", icon: Theme.Icon.trash, text: "macOS shows what is in it only to apps with Full Disk Access, which FXer does without.\nWhat you drop on Trash still goes there, and Undo brings it back.") {
                    Button("Open Trash in Finder") { TrashPlace.openInFinder() }
                    Button("Empty Trash…", action: emptyTrash)
                }
            case .failed(let error): failure(error)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder private func failure(_ error: ListingError) -> some View {
        switch error {
        case .notFound:
            Message("This folder is gone", icon: Theme.Icon.missingFolder, text: "“\(folderName)” was moved, renamed or deleted.") {
                Button("Go to Nearest Folder", action: goToNearest)
            }
        case .noPermission(byPrivacySettings: true):
            Message("macOS is keeping this folder private", icon: Theme.Icon.locked, text: "To see “\(folderName)”, allow FXer in System Settings › Privacy & Security.") {
                Button("Open Privacy Settings") {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")!)
                }
                Button("Try Again", action: retry)
            }
        case .noPermission:
            Message("You can’t open this folder", icon: Theme.Icon.locked, text: "Your account has no permission to read “\(folderName)”.") {
                Button("Try Again", action: retry)
            }
        case .notAFolder:
            Message("“\(folderName)” is not a folder", icon: Theme.Icon.document)
        case .other:
            Message("Couldn’t read this folder", icon: Theme.Icon.problem, text: error.systemMessage) {
                Button("Try Again", action: retry)
            }
        }
    }
}

/// A command for a terminal, to take along with one click.
private struct CommandToTry: View {
    let command: String
    @State private var isCopied = false

    var body: some View {
        HStack(spacing: 10) {
            Text(command).font(Font(Theme.code(12))).foregroundStyle(Theme.paint(Theme.text)).textSelection(.enabled).lineLimit(1).truncationMode(.middle).help(command)
            Button(isCopied ? "Copied" : "Copy") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(command, forType: .string)
                isCopied = true
            }
            .controlSize(.small)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(Theme.paint(Theme.code), in: RoundedRectangle(cornerRadius: Theme.buttonCorner))
        .padding(.bottom, 4)
    }
}
