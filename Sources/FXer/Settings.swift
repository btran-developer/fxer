import AppKit
import FXCore

/// The few choices FXer remembers between launches.
enum Settings {
    /// Set by the developer tools so that a test run never changes the user's choices.
    static var isEphemeral = false

    static var showsHidden: Bool = UserDefaults.standard.bool(forKey: "showsHidden") {
        didSet { if !isEphemeral { UserDefaults.standard.set(showsHidden, forKey: "showsHidden") } }
    }

    /// Finder's habit. FXer's own is that Return opens.
    static var returnRenames: Bool = UserDefaults.standard.bool(forKey: "returnRenames") {
        didSet { if !isEphemeral { UserDefaults.standard.set(returnRenames, forKey: "returnRenames") } }
    }

    static var lastFolder: String? {
        get { isEphemeral ? nil : UserDefaults.standard.string(forKey: "lastFolder") }
        set { if !isEphemeral { UserDefaults.standard.set(newValue, forKey: "lastFolder") } }
    }

    /// Folding away what tools make, and showing useful dotfiles, inside projects.
    static var quietFolders: Bool = UserDefaults.standard.object(forKey: "quietFolders") as? Bool ?? true {
        didSet { if !isEphemeral { UserDefaults.standard.set(quietFolders, forKey: "quietFolders") } }
    }

    /// How much of the painted sky there is.
    static var scenery: Scenery = UserDefaults.standard.string(forKey: "scenery").flatMap(Scenery.init) ?? .full {
        didSet {
            if !isEphemeral { UserDefaults.standard.set(scenery.rawValue, forKey: "scenery") }
            NotificationCenter.default.post(name: sceneryDidChange, object: nil)
        }
    }
    static let sceneryDidChange = Notification.Name("Settings.sceneryDidChange")

    /// What the sky shows, and the colours of everything. A name from a later version stands for the first one, and is kept until somebody chooses.
    static var theme = WindowTheme(saved: UserDefaults.standard.string(forKey: "theme")) {
        didSet {
            if !isEphemeral { UserDefaults.standard.set(theme.rawValue, forKey: "theme") }
            guard theme != oldValue else { return }
            Repainting.change(to: theme)
            NotificationCenter.default.post(name: themeDidChange, object: nil)
        }
    }
    static let themeDidChange = Notification.Name("Settings.themeDidChange")

    /// Contrast and transparency settings of the Mac come first.
    static var shownScenery: Scenery { macDisplay().hidesSky ? .off : scenery }

    /// Tests and pictures are the same on every Mac, and bring their own.
    static var macDisplay: () -> MacDisplay = {
        let mac = NSWorkspace.shared
        return isEphemeral ? .init() : .init(reducesTransparency: mac.accessibilityDisplayShouldReduceTransparency, increasesContrast: mac.accessibilityDisplayShouldIncreaseContrast)
    }

    /// Storage counts folders that macOS asks about before an app may read them. Somebody chose that once.
    static var countsAsked: Bool = UserDefaults.standard.bool(forKey: "countsAsked") {
        didSet { if !isEphemeral { UserDefaults.standard.set(countsAsked, forKey: "countsAsked") } }
    }

    /// Of those, the ones that FXer has read already: macOS doesn't ask again, and has no way to tell beforehand.
    static var foldersRead: Set<String> = Set(UserDefaults.standard.stringArray(forKey: "foldersRead") ?? []) {
        didSet { if !isEphemeral, foldersRead != oldValue { UserDefaults.standard.set(foldersRead.sorted(), forKey: "foldersRead") } }
    }

    static var showsPreview: Bool = UserDefaults.standard.bool(forKey: "showsPreview") {
        didSet { if !isEphemeral { UserDefaults.standard.set(showsPreview, forKey: "showsPreview") } }
    }

    /// What a new window starts with. Each tab keeps its own.
    static var style: FolderStyle = UserDefaults.standard.string(forKey: "style").flatMap(FolderStyle.init) ?? (UserDefaults.standard.bool(forKey: "showsColumns") ? .columns : .list) {
        didSet { if !isEphemeral { UserDefaults.standard.set(style.rawValue, forKey: "style") } }
    }

    /// Of the pictures in the icon view, in points.
    static var iconSize: Double = (UserDefaults.standard.object(forKey: "iconSize") as? Double).map { min(max($0, IconLayout.sizes.lowerBound), IconLayout.sizes.upperBound) } ?? IconLayout.usual {
        didSet {
            guard iconSize != oldValue else { return }
            if !isEphemeral { UserDefaults.standard.set(iconSize, forKey: "iconSize") }
            NotificationCenter.default.post(name: iconSizeDidChange, object: nil)
        }
    }
    static let iconSizeDidChange = Notification.Name("Settings.iconSizeDidChange")

    /// Long lines of code go on below instead of beyond the edge.
    static var wrapsCode: Bool = UserDefaults.standard.object(forKey: "wrapsCode") as? Bool ?? true {
        didSet { if !isEphemeral { UserDefaults.standard.set(wrapsCode, forKey: "wrapsCode") } }
    }

    /// How much of the list's or the columns' room the preview takes, once somebody dragged its edge. Up to 0.12 the columns kept a width in points,
    /// which becomes about the same in a window as FXer opens it.
    static var previewShare: Double? = UserDefaults.standard.object(forKey: "previewShare") as? Double ?? (UserDefaults.standard.object(forKey: "previewWidth") as? Double).map { min($0 / 780, 0.6) } {
        didSet {
            guard previewShare != oldValue else { return }
            if !isEphemeral {
                UserDefaults.standard.set(previewShare, forKey: "previewShare")
                UserDefaults.standard.removeObject(forKey: "previewWidth")
            }
            NotificationCenter.default.post(name: previewShareDidChange, object: nil)
        }
    }
    static let previewShareDidChange = Notification.Name("Settings.previewShareDidChange")

    /// Paths in the sidebar, in order. Nil until they were first set up.
    static var favourites: [String]? = UserDefaults.standard.stringArray(forKey: "favourites") {
        didSet { if !isEphemeral { UserDefaults.standard.set(favourites, forKey: "favourites") } }
    }

    /// Bundle identifiers. Nil means the best one installed.
    static var editor: String? = UserDefaults.standard.string(forKey: "editor") {
        didSet { if !isEphemeral { UserDefaults.standard.set(editor, forKey: "editor") } }
    }

    static var terminal: String? = UserDefaults.standard.string(forKey: "terminal") {
        didSet { if !isEphemeral { UserDefaults.standard.set(terminal, forKey: "terminal") } }
    }

    /// The coding agent used last, by name, and those people added.
    static var agent: String? = UserDefaults.standard.string(forKey: "agent") {
        didSet { if !isEphemeral { UserDefaults.standard.set(agent, forKey: "agent") } }
    }

    /// Whether an agent that starts in a project makes FXer keep copies there, for Review Changes.
    static var tracksAgents: Bool = UserDefaults.standard.object(forKey: "tracksAgents") as? Bool ?? true {
        didSet { if !isEphemeral { UserDefaults.standard.set(tracksAgents, forKey: "tracksAgents") } }
    }

    /// What the list of changes shows first: what is to review, or what isn't committed. Whichever somebody looked at last.
    static var reviewsFirst: Bool = UserDefaults.standard.bool(forKey: "reviewsFirst") {
        didSet { if !isEphemeral { UserDefaults.standard.set(reviewsFirst, forKey: "reviewsFirst") } }
    }

    /// What a branch goes into, where somebody chose that.
    static var branchTargets: ChosenTargets = UserDefaults.standard.data(forKey: "branchTargets").flatMap { try? JSONDecoder().decode(ChosenTargets.self, from: $0) } ?? ChosenTargets() {
        didSet { if !isEphemeral { UserDefaults.standard.set(try? JSONEncoder().encode(branchTargets), forKey: "branchTargets") } }
    }

    static var ownAgents: [Agent] = UserDefaults.standard.data(forKey: "ownAgents").flatMap { try? JSONDecoder().decode([Agent].self, from: $0) }?
        // Written by hand, one could switch its questions off.
        .filter { Agent.problem(name: $0.name, command: $0.command, arguments: $0.arguments) == nil } ?? [] {
        didSet { if !isEphemeral { UserDefaults.standard.set(try? JSONEncoder().encode(ownAgents), forKey: "ownAgents") } }
    }

    /// Agents that act without asking, of which that was said.
    static var knownAgentNotes: [String] = UserDefaults.standard.stringArray(forKey: "knownAgentNotes") ?? [] {
        didSet { if !isEphemeral { UserDefaults.standard.set(knownAgentNotes, forKey: "knownAgentNotes") } }
    }

    /// Where the login shell looks for commands, as it said last.
    static var loginPath: [String]? = UserDefaults.standard.stringArray(forKey: "loginPath") {
        didSet { if !isEphemeral { UserDefaults.standard.set(loginPath, forKey: "loginPath") } }
    }

    /// On lines, for an agent, by the folder that is reviewed.
    static var oldComments: Data? { isEphemeral ? nil : UserDefaults.standard.data(forKey: "comments") }
    nonisolated static func leaveOldComments(_ data: Data?) {
        UserDefaults.standard.set(data, forKey: "comments")
    }

    /// Which folders you go to, for Cmd-K. Never leaves this Mac.
    static var habits: FolderHabits = {
        UserDefaults.standard.data(forKey: "folderHabits").flatMap { try? JSONDecoder().decode(FolderHabits.self, from: $0) } ?? FolderHabits()
    }() {
        didSet { if !isEphemeral { UserDefaults.standard.set(try? JSONEncoder().encode(habits), forKey: "folderHabits") }; NotificationCenter.default.post(name: habitsDidChange, object: nil) }
    }
    static let habitsDidChange = Notification.Name("Settings.habitsDidChange")

    /// Windows and tabs to open again.
    static var session: SavedSession? {
        get { isEphemeral ? nil : UserDefaults.standard.data(forKey: "session").flatMap { try? JSONDecoder().decode(SavedSession.self, from: $0) } }
        set { if !isEphemeral { UserDefaults.standard.set(newValue.flatMap { try? JSONEncoder().encode($0) }, forKey: "session") } }
    }

    static var hasWelcomed: Bool {
        get { isEphemeral || UserDefaults.standard.bool(forKey: "hasWelcomed") }
        set { if !isEphemeral { UserDefaults.standard.set(newValue, forKey: "hasWelcomed") } }
    }

    static var windowFrame: NSRect? {
        get { isEphemeral ? nil : UserDefaults.standard.string(forKey: "windowFrame").map(NSRectFromString) }
        set { if !isEphemeral { UserDefaults.standard.set(newValue.map(NSStringFromRect), forKey: "windowFrame") } }
    }

    /// Whether somebody said no to `fxer` taking the place of `fx`.
    static var keepsOldCommand: Bool {
        get { isEphemeral || UserDefaults.standard.bool(forKey: "keepsOldCommand") }
        set { if !isEphemeral { UserDefaults.standard.set(newValue, forKey: "keepsOldCommand") } }
    }

    static var order: ItemOrder = {
        let column = UserDefaults.standard.string(forKey: "sortColumn").flatMap(ItemOrder.Column.init) ?? .name
        return ItemOrder(column, ascending: !UserDefaults.standard.bool(forKey: "sortDescending"), foldersAlwaysFirst: UserDefaults.standard.bool(forKey: "foldersAlwaysFirst"))
    }() {
        didSet {
            guard !isEphemeral else { return }
            UserDefaults.standard.set(order.column.rawValue, forKey: "sortColumn")
            UserDefaults.standard.set(!order.ascending, forKey: "sortDescending")
            UserDefaults.standard.set(order.foldersAlwaysFirst, forKey: "foldersAlwaysFirst")
        }
    }
}
