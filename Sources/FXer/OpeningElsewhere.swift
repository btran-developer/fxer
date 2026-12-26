import AppKit
import FXCore

/// Handing files and folders to other apps: Finder, editors, terminals and coding agents. The window's part of it; see `Launcher` and `Agents` for the rest.
extension BrowserWindowController {
    @objc func showInFinder(_ sender: Any?) {
        guard !SystemSetup.showInFinder(subjects.map(\.path)) else { return }
        report("Finder did not answer.", detail: "Try again in a moment.")
    }

    @objc func openInEditor(_ sender: Any?) { if let app = Launcher.shared.preferred(.editor) { open(in: app) } }
    @objc func openInTerminal(_ sender: Any?) { if let app = Launcher.shared.preferred(.terminal) { open(in: app) } }

    @objc func openInApp(_ sender: NSMenuItem) {
        if let app = Launcher.shared.apps.first(where: { $0.known.id == sender.representedObject as? String }) { open(in: app) }
    }

    private func open(in app: Launcher.App) {
        var paths = subjects.map(\.path)
        if app.known.role == .terminal {
            // A terminal opens in a folder: the file's own, once each.
            var seen: Set<String> = []
            paths = subjects.map { $0.isFolder ? $0.path : PathTools.parent(of: $0.path) ?? "/" }.filter { seen.insert($0).inserted }
        }
        launch(paths.map { FileLocation(path: $0) }, in: app)
    }

    // MARK: Agents

    /// The selected folder, or the one on show.
    private var agentFolder: String { favourite ?? model.path }

    /// FXer hands the note over and leaves every agent's own files alone.
    @objc func copyAgentNote(_ sender: Any?) {
        FileClipboard.shared.put(text: AgentNote.text)
        list.pathBar.flash("Copied. Paste it into your agent’s own instructions", isGood: true)
    }

    @objc func copyScreenshotPath(_ sender: Any?) {
        let scripted = scriptedScreenshots
        Task {
            let (folder, latest) = await Task.detached {
                let folder = scripted ?? Screenshots.folder(setting: UserDefaults(suiteName: "com.apple.screencapture")?.string(forKey: "location"))
                return (folder, Result { try Screenshots.latest(in: folder) })
            }.value
            switch latest {
            case .success(let path?):
                FileClipboard.shared.put(text: path)
                list.pathBar.flash("Path of “\(PathTools.name(of: path))” copied")
            case .success(nil): list.pathBar.flash("No screenshot in \((folder as NSString).abbreviatingWithTildeInPath)")
            case .failure: list.pathBar.flash("FXer can’t read \((folder as NSString).abbreviatingWithTildeInPath)")
            }
        }
    }

    @objc func openAgent(_ sender: Any?) { if let agent = Agents.shared.preferred { start(agent, isChoice: !Agents.shared.choice.isMissing) } }

    @objc func openInAgent(_ sender: NSMenuItem) {
        if let agent = Agents.shared.found.first(where: { $0.agent.name == sender.representedObject as? String }) { start(agent, isChoice: true) }
    }

    /// What only stands in for a missing agent doesn't become the choice.
    private func start(_ agent: Agent.Installed, isChoice: Bool) {
        guard let app = Launcher.shared.preferred(.terminal), let window else { return }
        let folder = agentFolder, name = agent.agent.name
        Task {
            guard await Agents.shared.isWanted(agent.agent, in: window) else { return }
            if isChoice { Settings.agent = name }
            // First, because what it changes at once should be found, too.
            let isTracked = await trackForAgent(in: folder)
            switch await Launcher.shared.start(agent, in: folder, with: app) {
            case .started: list.pathBar.flash("\(name) started in \(app.known.name)" + (isTracked ? ". ⌥⌘G shows what it changes" : ""))
            case .failed(let problem): report("\(name) could not be started.", detail: problem)
            case .copyInstead:
                FileClipboard.shared.put(text: agent.line)
                list.pathBar.flash("Command copied. Paste it in \(app.known.name)")
                launch([FileLocation(path: folder)], in: app)
            }
        }
    }

    func launch(_ locations: [FileLocation], in app: Launcher.App) {
        Task {
            if let problem = await Launcher.shared.open(locations, in: app) { report("\(app.known.name) could not be opened.", detail: problem) }
        }
    }

    func openingObstacle(to action: Selector) -> String? {
        if action == #selector(openInEditor) { return Launcher.shared.preferred(.editor) == nil ? "No editor found" : nil }
        // Everything else runs in a terminal.
        guard Launcher.shared.preferred(.terminal) != nil else { return "No terminal found" }
        guard action == #selector(openAgent) || action == #selector(openInAgent) else { return nil }
        return Agents.shared.preferred == nil ? "No agent found: add yours in Settings" : favourite == nil && list.selectedItems.count > 1 ? "Select one folder" : nil
    }
}
