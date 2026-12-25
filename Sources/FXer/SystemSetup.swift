import AppKit
import FXCore
import SwiftUI

/// The two things FXer can set up outside itself. Both only when asked, and both can be taken back.
enum SystemSetup {
    /// A copy to try beside the FXer in daily use, whose choices outside itself it leaves alone. See scripts/identity.sh.
    static let isTrial = Bundle.main.object(forInfoDictionaryKey: "FXerIsTrial") as? Bool == true

    /// Where FXer keeps its own notes, such as what can be undone.
    static var support: String { NSHomeDirectory() + "/Library/Application Support/" + supportFolder }

    /// One for each identity. `scripts/fxer` finds it in the same way.
    static var supportFolder: String {
        let name = Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? "FXer Debug"
        return Bundle.main.bundleIdentifier?.hasSuffix(".debug") == true ? name + " Debug" : name
    }

    static let viewer: FileViewerSetting = {
        let own = Bundle.main.bundleIdentifier ?? "dev.btran.fxer"
        guard Settings.isEphemeral else { return FileViewerSetting(own: own, notes: .standard) }
        // Test runs have preferences of their own and never touch those of the Mac.
        let place = NSTemporaryDirectory() + "fxer-test-" + UUID().uuidString
        return FileViewerSetting(own: own, notes: UserDefaults(suiteName: place + "-notes")!, domain: place)
    }()

    static let command = ShellCommand(script: (Bundle.main.resourcePath ?? "") + "/" + ShellCommand.name)

    static let usualFolders = [".local/bin", "bin", ".bin"].map { NSHomeDirectory() + "/" + $0 } + ["/usr/local/bin", "/opt/homebrew/bin"]

    /// Until 0.5.0 the command was `fx`, like some other tools. Only a link to this very app is ever offered to change.
    static func offerNewCommand(in window: NSWindow?) async {
        guard !isTrial, !Settings.keepsOldCommand, let window, window.attachedSheet == nil else { return }
        let command = command, folders = usualFolders
        guard let old = await Task.detached(operation: { command.oldLink(in: folders) }).value else { return }
        let alert = NSAlert()
        alert.messageText = "The terminal command is now called “fxer”."
        alert.informativeText = "Other tools are called “fx”, too. FXer can replace its own link at \((old as NSString).abbreviatingWithTildeInPath) with one called “fxer”. Nothing else changes."
        alert.addButton(withTitle: "Use “fxer”")
        alert.addButton(withTitle: "Keep “fx”")
        guard await alert.beginSheetModal(for: window) == .alertFirstButtonReturn else { Settings.keepsOldCommand = true; return }
        guard let problem = command.replaceOld(old) else { return }
        let failed = NSAlert()
        failed.messageText = "The command could not be renamed."
        failed.informativeText = problem
        await failed.beginSheetModal(for: window)
    }

    static let trialNote = "Off in this trial copy, which leaves your everyday FXer’s choice alone."

    static func searchPath() async -> [String]? {
        guard let shell = Launcher.loginShell else { return nil }
        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async { continuation.resume(returning: ShellCommand.searchPath(shell: shell)) }
        }
    }

    /// At launch: macOS updates and other apps can set it back, and then it should not look as if FXer had broken.
    static func checkViewer(in window: NSWindow?) {
        guard !isTrial, viewer.wasReset, let window else { return }
        let alert = NSAlert()
        alert.messageText = "“Show in Finder” no longer leads to FXer."
        alert.informativeText = "macOS or another app has changed it. You can always change it in Settings."
        alert.addButton(withTitle: "Leave It")
        alert.addButton(withTitle: "Use FXer Again")
        alert.beginSheetModal(for: window) { answer in
            if answer == .alertSecondButtonReturn { viewer.turnOn() } else { viewer.forget() }
        }
    }

    /// Finder itself, whatever is set for "Show in Finder": its own service cannot lead back here.
    static func showInFinder(_ paths: [String]) -> Bool {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        board.clearContents()
        board.writeObjects(paths.map { URL(filePath: $0) as NSURL })
        if NSPerformService("Finder/Reveal", board) { return true }
        // Without its service, at least the folder.
        guard let folder = paths.first.flatMap(PathTools.parent(of:)) else { return false }
        NSWorkspace.shared.open([URL(filePath: folder)], withApplicationAt: URL(filePath: "/System/Library/CoreServices/Finder.app"), configuration: NSWorkspace.OpenConfiguration(), completionHandler: nil)
        return true
    }
}

/// "Show in Finder" from other apps leads to FXer, on or off, always as it really is.
struct ViewerToggle: View {
    @State private var isOn = SystemSetup.viewer.isOn
    @State private var failed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Toggle("“Show in Finder” in other apps opens FXer", isOn: Binding(get: { isOn }, set: { wanted in
                if wanted { failed = !SystemSetup.viewer.turnOn() } else { SystemSetup.viewer.turnOff(); failed = false }
                isOn = SystemSetup.viewer.isOn
            }))
            .disabled(SystemSetup.isTrial && !Settings.isEphemeral)
            Text(SystemSetup.isTrial ? SystemSetup.trialNote : failed ? "macOS did not accept the change." : "Some apps ignore this, and some notice it only after you log out and in again.")
                .font(.callout).foregroundStyle(Theme.quiet)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in isOn = SystemSetup.viewer.isOn }
    }
}

/// The `fxer` command: says where it would go, and only then puts it there.
struct CommandInstaller: View {
    private enum Step: Equatable { case unknown, looking, known(ShellCommand.State), noAnswer, problem(String) }
    @State private var step = Step.unknown
    @State private var hasCopied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text("Command **fxer** for the terminal")
                Spacer(minLength: 16)
                switch step {
                case .looking: ProgressView().controlSize(.small)
                case .known(.ready(let link)):
                    Button("Cancel") { step = .unknown }.tint(Color(nsColor: Theme.accentLine))
                    Button("Add Link") { finish(SystemSetup.command.install(at: link)) }.buttonStyle(.borderedProminent)
                case .known(.installed(let link)):
                    // Whoever has the command can tell agents about it.
                    Button(hasCopied ? "Copied" : "Copy Note for Agents") { FileClipboard.shared.put(text: AgentNote.text); hasCopied = true }.tint(Color(nsColor: Theme.accentLine))
                    Button("Remove") { finish(SystemSetup.command.uninstall(link)) }.tint(Color(nsColor: Theme.accentLine))
                default: Button("Set Up…") { look() }.disabled(SystemSetup.isTrial).tint(Color(nsColor: Theme.accentLine))
                }
            }
            Text(text).font(.callout).foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
        }
        .onAppear {
            if SystemSetup.isTrial { return }
            // Without asking the shell: only whether it is there.
            if case .installed(let link) = SystemSetup.command.state(path: SystemSetup.usualFolders) { step = .known(.installed(link)) }
        }
    }

    private var text: String {
        switch step {
        case .unknown where SystemSetup.isTrial: SystemSetup.trialNote
        case .unknown: "fxer opens the current folder here, and fxer some/file shows that file."
        case .looking: "Asking your shell where it looks for commands…"
        case .known(.ready(let link)): "This adds one link, at \(tilde(link)), and changes nothing else."
        case .known(.installed(let link)): "It is at \(tilde(link)). Open a new terminal window if it isn’t found yet. The note tells AI agents how to use it: paste it into AGENTS.md or CLAUDE.md."
        case .known(.taken(let other)): "There already is another fxer, at \(tilde(other)). It was left alone."
        case .known(.noFolder): "No folder of yours is on the shell’s PATH. Make ~/.local/bin, add it to PATH in your shell’s settings, and try again."
        case .noAnswer: "Your shell did not say where it looks for commands. Nothing was changed."
        case .problem(let text): text
        }
    }

    private func tilde(_ path: String) -> String { (path as NSString).abbreviatingWithTildeInPath }

    private func look() {
        step = .looking
        Task {
            guard let path = await SystemSetup.searchPath() else { return step = .noAnswer }
            step = .known(SystemSetup.command.state(path: path))
        }
    }

    private func finish(_ problem: String?) {
        if let problem { step = .problem(problem) } else { look() }
    }
}
