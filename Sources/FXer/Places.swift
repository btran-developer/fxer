import AppKit
import FXCore

/// The favourites in the sidebar: the person's own list, kept as paths.
enum Places {
    typealias Place = (name: String, symbol: String, path: String)
    static let didChange = Notification.Name("Places.didChange")

    static let standard: [Place] = {
        let home = NSHomeDirectory()
        return [
            ("Home", Theme.Icon.home, home),
            ("Desktop", Theme.Icon.desktop, home + "/Desktop"),
            ("Documents", Theme.Icon.document, home + "/Documents"),
            ("Downloads", Theme.Icon.downloads, home + "/Downloads"),
            ("Applications", Theme.Icon.applications, "/Applications"),
        ]
    }()

    /// What people call the folder with their code.
    private static let codeNames = ["dev", "Developer", "Projects", "projects", "Code", "code", "src", "repos", "git", "workspace", "Development"]

    static var paths: [String] { Settings.favourites ?? standard.map(\.path) }
    static var all: [Place] { paths.map(place) }
    /// Those that people added.
    static var own: [Place] { all.filter { place in !standard.contains { $0.path == place.path } } }

    static func place(_ path: String) -> Place {
        if let known = standard.first(where: { $0.path == path }) { return known }
        let name = path == "/" ? "Top of the Disk" : PathTools.name(of: path)
        return (name, codeNames.contains(name) ? Theme.Icon.development : Theme.Icon.folder, path)
    }

    /// Until 0.5.0 `dev` was there for everybody who has one. They keep it, and can remove it now.
    static func setUp() {
        guard Settings.favourites == nil else { return }
        var paths = standard.map(\.path)
        let dev = NSHomeDirectory() + "/dev"
        if Settings.hasWelcomed, PathTools.isFolder(dev) { paths.insert(dev, at: paths.count - 1) }
        Settings.favourites = paths
    }

    /// Blocking. A folder with code that isn't in the sidebar yet, for the welcome screen.
    nonisolated static func codeFolder(names: [String], home: String = NSHomeDirectory()) -> String? {
        // On most disks `code` and `Code` are the same, so take the name as it is written there.
        let there = Set((try? FileManager.default.contentsOfDirectory(atPath: home)) ?? [])
        return names.first { there.contains($0) && PathTools.isFolder(home + "/" + $0) }.map { home + "/" + $0 }
    }

    static func findCodeFolder() async -> String? {
        let names = codeNames
        let found = await Task.detached { codeFolder(names: names) }.value
        return found.flatMap { paths.contains($0) ? nil : $0 }
    }

    // MARK: Changes

    private struct Step { let title: String; let paths: [String] }
    private static var undoSteps: [Step] = []
    private static var redoSteps: [Step] = []
    /// `Remove “dev” from Sidebar`. Newer than any change of files, or nil.
    static var undoTitle: String? { undoSteps.last?.title }
    static var redoTitle: String? { redoSteps.last?.title }

    /// - Parameter next: the one they go before, or nil for the end.
    static func add(_ new: [String], before next: String? = nil) {
        let new = new.filter { !paths.contains($0) }
        guard !new.isEmpty else { return }
        var list = paths
        list.insert(contentsOf: new, at: next.flatMap(list.firstIndex) ?? list.count)
        set(list, title: "Add \(quoted(new)) to Sidebar")
    }

    static func remove(_ path: String) {
        set(paths.filter { $0 != path }, title: "Remove \(quoted([path])) from Sidebar")
    }

    static func move(_ path: String, before next: String?) {
        guard path != next else { return }
        var list = paths.filter { $0 != path }
        list.insert(path, at: next.flatMap(list.firstIndex) ?? list.count)
        set(list, title: "Move \(quoted([path])) in Sidebar")
    }

    static func restore() { set(standard.map(\.path), title: "Restore Standard Places") }

    private static func quoted(_ paths: [String]) -> String { paths.count == 1 ? "“\(place(paths[0]).name)”" : "\(paths.count) Folders" }

    private static func set(_ new: [String], title: String) {
        guard new != paths else { return }
        undoSteps.append(Step(title: title, paths: paths))
        redoSteps = []
        apply(new)
    }

    private static func apply(_ new: [String]) {
        Settings.favourites = new
        NotificationCenter.default.post(name: didChange, object: nil)
    }

    static func undo() {
        guard let step = undoSteps.popLast() else { return }
        redoSteps.append(Step(title: step.title, paths: paths))
        apply(step.paths)
    }

    static func redo() {
        guard let step = redoSteps.popLast() else { return }
        undoSteps.append(Step(title: step.title, paths: paths))
        apply(step.paths)
    }

    /// Files were changed since, and Undo means those now.
    static func forgetSteps() { undoSteps = []; redoSteps = [] }
}
