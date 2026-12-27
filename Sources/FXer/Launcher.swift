import AppKit
import FXCore

/// The editors and terminals on this Mac, and how to open things in them.
final class Launcher {
    struct App: Equatable, Sendable {
        let known: KnownApp
        let path: String
        let executable: String?
    }

    static let shared = Launcher()
    static let didChange = Notification.Name("Launcher.didChange")

    var apps: [App] = [] {
        didSet { if apps != oldValue { NotificationCenter.default.post(name: Self.didChange, object: nil) } }
    }

    /// The self-test looks at what would be started, and starts nothing.
    var scripted: ((LaunchPlan) -> Void)?
    /// Where the script for a terminal is written. It removes itself when the terminal runs it, which never happens in a test, so the self-test has a folder of its own.
    var temporary = NSTemporaryDirectory()

    /// Asks Launch Services, which knows apps wherever they are installed.
    func refresh() { Task { apps = await Self.find() } }

    @concurrent private static func find() async -> [App] {
        KnownApp.all.compactMap { known in
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: known.id) else { return nil }
            return App(known: known, path: url.path(percentEncoded: false).trimmingSuffix("/"),
                       executable: Bundle(url: url)?.executableURL?.path(percentEncoded: false))
        }
    }

    func apps(_ role: KnownApp.Role) -> [App] { apps.filter { $0.known.role == role } }

    /// The one chosen in Settings, or else the best one installed.
    func preferred(_ role: KnownApp.Role) -> App? {
        let used = choice(role).used?.id
        return apps(role).first { $0.known.id == used }
    }

    func choice(_ role: KnownApp.Role) -> Choice {
        let chosen = role == .editor ? Settings.editor : Settings.terminal
        func option(_ app: KnownApp) -> Choice.Option { .init(id: app.id, name: app.name) }
        return Choice(found: apps(role).map { option($0.known) }, chosen: KnownApp.all.first { $0.id == chosen }.map(option))
    }

    /// Returns what went wrong, if anything.
    func open(_ locations: [FileLocation], in app: App) async -> String? {
        let plan = app.known.plan(for: locations, app: app.path, mainExecutable: app.executable)
        if let scripted { scripted(plan); return nil }
        switch plan {
        case .open(let paths, _): return await open(paths, app.path)
        case .run(let executable, let arguments):
            if await Self.run(executable, arguments) { return nil }
            // The helper inside the app moved. The app itself still opens files.
            return await open(locations.map(\.path), app.path)
        }
    }

    enum RunResult: Equatable { case started, copyInstead, failed(String) }

    /// The shell of this user's own account, whatever the environment says.
    static let loginShell = getpwuid(getuid()).flatMap { $0.pointee.pw_shell.map { String(cString: $0) } }

    /// Only ever called for a command somebody picked.
    func run(_ command: RunCommand, in app: App) async -> RunResult {
        guard app.known.runPlan != .copyInstead, let shell = RunPlan.shell(Self.loginShell),
              let script = RunPlan.script(for: command, shell: shell) else { return .copyInstead }
        do {
            let path = try RunPlan.write(script, in: temporary)
            let plan: LaunchPlan = switch app.known.runPlan {
            case .run(let tool, let before): .run(executable: app.path + "/" + tool, arguments: before + [path])
            default: .open(paths: [path], app: app.path)
            }
            if let scripted { scripted(plan); return .started }
            switch plan {
            case .open(let paths, _): return await open(paths, app.path).map(RunResult.failed) ?? .started
            case .run(let executable, let arguments): return await Self.run(executable, arguments) ? .started : .copyInstead
            }
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    /// Only ever for an agent somebody picked.
    func start(_ agent: Agent.Installed, in folder: String, with app: App) async -> RunResult {
        do {
            switch try agent.start(in: folder, terminal: app.known, app: app.path, shell: Self.loginShell, tools: Bundle.main.resourcePath, temporary: temporary) {
            case .copy: return .copyInstead
            case .launch(let plan):
                if let scripted { scripted(plan); return .started }
                switch plan {
                case .open(let paths, _): return await open(paths, app.path).map(RunResult.failed) ?? .started
                case .run(let executable, let arguments): return await Self.run(executable, arguments) ? .started : .copyInstead
                }
            }
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    private func open(_ paths: [String], _ app: String) async -> String? {
        do {
            _ = try await NSWorkspace.shared.open(paths.map { URL(filePath: $0) }, withApplicationAt: URL(filePath: app), configuration: .init())
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    @concurrent private static func run(_ executable: String, _ arguments: [String]) async -> Bool {
        let process = Process()
        process.executableURL = URL(filePath: executable)
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        return (try? process.run()) != nil
    }
}

nonisolated private extension String {
    func trimmingSuffix(_ suffix: String) -> String { hasSuffix(suffix) && count > suffix.count ? String(dropLast(suffix.count)) : self }
}
