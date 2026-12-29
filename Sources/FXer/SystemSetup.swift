import AppKit
import FXCore
import SwiftUI

/// What FXer can set up outside itself. Only when asked, and all of it can be taken back.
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

    /// Test runs have a home of their own for it.
    static let skill = AgentSkill(home: Settings.isEphemeral ? NSTemporaryDirectory() + "fxer-home-" + UUID().uuidString : NSHomeDirectory())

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

/// `fxer` for the terminal and for AI agents: one link where the shell looks, and a skill where agents look. Never in a project.
nonisolated enum AgentConnection {
    struct State: Equatable, Sendable {
        var command: ShellCommand.State
        var skill: AgentSkill.State
        var problem: String?

        var isComplete: Bool { if case .installed = command, case .installed = skill { true } else { false } }
        var hasAny: Bool {
            if case .installed = command { return true }
            return switch skill { case .installed, .incomplete: true; case .missing, .taken: false }
        }
    }

    /// Blocking. Without asking the shell: only whether they are there.
    static func look(_ command: ShellCommand, _ skill: AgentSkill, _ agents: [Agent], usual: [String]) -> State {
        State(command: command.state(path: usual), skill: skill.state(for: agents))
    }

    /// Blocking. Whatever can't be done is said, and keeps nothing else from being done.
    /// - Parameter path: where the shell looks for commands, or nil when it didn't say.
    static func connect(_ command: ShellCommand, _ skill: AgentSkill, _ agents: [Agent], path: [String]?, usual: [String]) -> State {
        var problems: [String] = []
        switch path.map(command.state(path:)) {
        case .ready(let link)?: if let problem = command.install(at: link) { problems.append("The command could not be added: \(problem)") }
        case .taken(let other)?: problems.append("Another fxer is at \(PathFormats.tilde(other)), and was left alone.")
        case .noFolder?: problems.append("The command could not be added, because no folder of yours is on the shell’s PATH. Agents that you start with ⌃⌘A find it anyway.")
        case .installed?: break
        case nil: problems.append("The command could not be added, because your shell did not say where it looks for commands. Agents that you start with ⌃⌘A find it anyway.")
        }
        if let problem = skill.install(for: agents) { problems.append(problem) }
        return State(command: command.state(path: path ?? usual), skill: skill.state(for: agents), problem: problems.isEmpty ? nil : problems.joined(separator: " "))
    }

    /// Blocking.
    static func disconnect(_ command: ShellCommand, _ skill: AgentSkill, _ agents: [Agent], usual: [String]) -> State {
        var problems: [String] = []
        if case .installed(let link) = command.state(path: usual), let problem = command.uninstall(link) { problems.append(problem) }
        if let problem = skill.uninstall() { problems.append(problem) }
        var state = look(command, skill, agents, usual: usual)
        state.problem = problems.isEmpty ? nil : problems.joined(separator: " ")
        return state
    }
}

/// One click for both, and one to take both away.
struct AgentConnector: View {
    @State private var state: AgentConnection.State?
    @State private var isWorking = false

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text("Connect AI agents and the terminal")
                Spacer(minLength: 16)
                if isWorking { ProgressView().controlSize(.small) }
                if state?.hasAny == true { Button("Remove") { change(connects: false) }.tint(Theme.paint(Theme.accentLine)) }
                if state?.isComplete != true { Button("Connect") { change(connects: true) }.buttonStyle(.borderedProminent) }
            }
            .disabled(SystemSetup.isTrial || isWorking || state == nil)
            Text(text).font(.callout).foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
            if let problem = state?.problem { Text(problem).font(.callout).fixedSize(horizontal: false, vertical: true).textSelection(.enabled) }
        }
        .task { if !SystemSetup.isTrial { await look() } }
        .onReceive(NotificationCenter.default.publisher(for: Agents.didChange)) { _ in if !SystemSetup.isTrial, !isWorking, state?.problem == nil { Task { await look() } } }
    }

    private var text: String {
        if SystemSetup.isTrial { return SystemSetup.trialNote }
        let offer = "Agents can then see what you selected in FXer, read your comments, show you files and answer questions about FXer. This adds the command fxer, and a skill for your agents in your home folder. Nothing goes into your projects."
        if case .incomplete = state?.skill { return "Click Connect once more. FXer has news for your agents, such as how to look something up in the manual, or you have an agent that doesn’t know FXer yet." }
        guard let state, state.isComplete, case .installed(let link) = state.command, case .installed(let skills) = state.skill else { return offer }
        return "Connected. Start your agents anew, and say “look at what I selected in FXer” or “go through my FXer comments”, or ask how something in FXer works. The command is at \(PathFormats.tilde(link)), the skill in \(skills.map { PathFormats.tilde($0) }.joined(separator: " and "))."
    }

    private func look() async {
        let (command, skill, usual, agents) = (SystemSetup.command, SystemSetup.skill, SystemSetup.usualFolders, Agents.shared.found.map(\.agent))
        state = await Task.detached { AgentConnection.look(command, skill, agents, usual: usual) }.value
    }

    private func change(connects: Bool) {
        let (command, skill, usual, agents) = (SystemSetup.command, SystemSetup.skill, SystemSetup.usualFolders, Agents.shared.found.map(\.agent))
        isWorking = true
        Task {
            let path = connects ? await SystemSetup.searchPath() : nil
            state = await Task.detached {
                connects ? AgentConnection.connect(command, skill, agents, path: path, usual: usual) : AgentConnection.disconnect(command, skill, agents, usual: usual)
            }.value
            isWorking = false
        }
    }
}
