import AppKit
import FXCore

/// The coding agents on this Mac, and starting one in a folder.
final class Agents {
    static let shared = Agents()
    static let didChange = Notification.Name("Agents.didChange")

    var found: [Agent.Installed] = [] { didSet { if found != oldValue { NotificationCenter.default.post(name: Self.didChange, object: nil) } } }
    /// While it looks, one that isn't there yet is not missing.
    private(set) var isLooking = false { didSet { if isLooking != oldValue { NotificationCenter.default.post(name: Self.didChange, object: nil) } } }
    private var hasAskedShell = false

    /// The one used last, or else the first there is.
    var preferred: Agent.Installed? { found.first { $0.agent.name == choice.used?.id } }

    var choice: Choice {
        func option(_ name: String) -> Choice.Option { .init(id: name, name: name) }
        return Choice(found: found.map { option($0.agent.name) }, chosen: Settings.agent.map(option))
    }

    /// Looks in the usual folders at once, and nothing is started for that. Only when somebody wants an agent is
    /// their shell asked where else it looks for commands.
    func refresh(askingShell: Bool = false) {
        guard !Settings.isEphemeral, !isLooking else { return }
        isLooking = true
        let agents = Settings.ownAgents + Agent.known, shell = Launcher.loginShell, known = Settings.loginPath ?? [], asks = askingShell && !hasAskedShell
        if asks { hasAskedShell = true }
        Task {
            func look(_ path: [String]) async -> [Agent.Installed] {
                await withCheckedContinuation { continuation in DispatchQueue.global(qos: .utility).async { continuation.resume(returning: Agent.installed(agents, path: path)) } }
            }
            found = await look(known)
            if asks, let path = await withCheckedContinuation({ continuation in
                DispatchQueue.global(qos: .userInitiated).async { continuation.resume(returning: LoginPath.read(shell: shell)) }
            }) {
                Settings.loginPath = path
                if path != known { found = await look(path) }
            }
            isLooking = false
        }
    }

    /// Nil when it can be added, or why not. `line` is what one would type in a terminal.
    func add(name: String, line: String) -> String? {
        guard let words = Agent.words(line), let command = words.first ?? (line.isEmpty ? "" : nil) else { return "A quotation mark is still open." }
        let arguments = Array(words.dropFirst()), name = name.trimmingCharacters(in: .whitespaces)
        if let problem = Agent.problem(name: name, command: command, arguments: arguments) { return problem }
        if (Settings.ownAgents + Agent.known).contains(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) { return "There is one of that name already." }
        guard let made = Agent.own(name: name, command: command, arguments: arguments) else { return "That can’t be added." }
        Settings.ownAgents.append(made)
        hasAskedShell = false
        refresh(askingShell: true)
        return nil
    }

    func remove(_ agent: Agent) {
        Settings.ownAgents.removeAll { $0 == agent }
        found.removeAll { $0.agent == agent }
        // Taken away on purpose, so it won't be back.
        if Settings.agent == agent.name { Settings.agent = nil }
    }

    /// Some agents act without asking. That is said once, before the first time.
    func isWanted(_ agent: Agent, in window: NSWindow) async -> Bool {
        guard let note = agent.note, !Settings.knownAgentNotes.contains(agent.name) else { return true }
        let alert = Self.alert(for: agent, note: note)
        guard await alert.beginSheetModal(for: window) == .alertFirstButtonReturn else { return false }
        Settings.knownAgentNotes.append(agent.name)
        return true
    }

    static func alert(for agent: Agent, note: String) -> NSAlert {
        let alert = NSAlert()
        alert.messageText = "Start \(agent.name) here?"
        alert.informativeText = note + " It can change files and run commands in this folder. FXer says this only once."
        alert.addButton(withTitle: "Start \(agent.name)")
        alert.addButton(withTitle: "Cancel")
        return alert
    }
}
