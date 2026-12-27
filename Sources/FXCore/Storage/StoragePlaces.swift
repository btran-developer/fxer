import Foundation

/// Every place that the storage view knows by its path. The one list of what is never opened is here, too.
public struct StoragePlaces: Sendable {
    enum Rule: Equatable, Sendable {
        /// Never opened: macOS would ask a question, for some of them after every launch, or refuse.
        case guarded
        /// macOS asks once, and remembers the answer. Opened only when somebody wants that, or goes there themselves.
        case asks
        /// Not part of what is counted: other disks, and the second way to the same files.
        case elsewhere
        /// As if nothing was around it: somebody's own files, though they lie among those of programs.
        case ordinary
        /// All of it is of this kind, and it is one thing in the list.
        case whole(StorageKind)
        /// Each thing in it is one in the list.
        case each(StorageKind)
    }

    /// In a home folder. Containers ask again after every launch; Calendars, Reminders and AddressBook ask once; for the rest it takes Full Disk Access.
    private static let guarded = [
        "Library/Containers", "Library/Group Containers", "Library/Daemon Containers", ".Trash", "Library/Mail", "Library/Messages", "Library/Safari",
        "Library/Calendars", "Library/Reminders", "Library/Application Support/AddressBook", "Library/Application Support/MobileSync",
        "Library/Application Support/CallHistoryDB", "Library/Application Support/com.apple.TCC", "Library/HomeKit", "Library/Cookies", "Library/Suggestions",
        "Library/Metadata/CoreSpotlight", "Library/IdentityServices", "Library/PersonalizationPortrait", "Library/Biome", "Library/Accounts",
    ]

    /// In a home folder. Desktop, Documents, Downloads and what is in the cloud ask for themselves; in Pictures, Music and Movies it is the library of
    /// Photos, Music or TV. Other disks can ask as well, and are never part of a count.
    private static let asking = ["Desktop", "Documents", "Downloads", "Pictures", "Music", "Movies", "Library/Mobile Documents", "Library/CloudStorage"]
    /// Those where one answer is for everything in them. To have read one is to know that the next time there is no question.
    private static let simple = ["Desktop", "Documents", "Downloads"]

    /// Caches in a home folder. Only what is made or fetched again by itself: no toolchains, no settings.
    private static let caches = [
        "Library/Developer/Xcode/DerivedData", ".npm", ".cargo/registry", ".cargo/git", ".m2/repository", ".gradle/caches", ".bun/install/cache", "go/pkg/mod",
        "Library/pnpm/store", ".pnpm-store", ".yarn/berry/cache", ".nuget/packages", ".ivy2/cache", ".cocoapods/repos", ".pub-cache/hosted", ".composer/cache",
    ]
    private static let machines = ["Library/Developer/CoreSimulator", ".colima", ".lima", ".docker", ".tart", ".android/avd", ".vagrant.d/boxes", ".local/share/containers"]
    /// What programs keep for themselves, as in `Library/Application Support`.
    private static let programs = ["Applications", "Library", "Library/Application Support", ".local", ".local/share", ".config"]

    let home: String
    /// Where the startup disk begins: `/`, except in tests.
    let top: String
    let rules: [String: Rule]
    private let asking: Set<String>

    /// - Parameter opens: of the places that macOS asks about, those to be opened all the same.
    public init(home: String = NSHomeDirectory(), opens: Opens = .none) { self.init(home: home, top: "/", opens: opens) }

    /// Which of the places that macOS asks about are counted.
    public enum Opens: Equatable, Sendable {
        case all, only(Set<String>)
        public static let none = Opens.only([])
        func contains(_ path: String) -> Bool {
            switch self {
            case .all: true
            case .only(let paths): paths.contains(path)
            }
        }
    }

    /// Whether a question about this folder is over for good once it was read.
    public static func isSettledByReading(_ path: String, home: String = NSHomeDirectory()) -> Bool { simple.contains { path == Disk.join(home, $0) } }

    init(home: String, top: String, opens: Opens = .none) {
        self.home = home
        self.top = top
        asking = Set(Self.asking.map { Disk.join(home, $0) })
        var rules: [String: Rule] = [:]
        for path in Self.guarded { rules[Disk.join(home, path)] = .guarded }
        for path in asking { rules[path] = opens.contains(path) ? .ordinary : .asks }
        for path in Self.caches { rules[Disk.join(home, path)] = .whole(.madeByTools) }
        for path in ["Library/Caches", ".cache"] { rules[Disk.join(home, path)] = .each(.madeByTools) }
        for path in Self.machines { rules[Disk.join(home, path)] = .whole(.virtualMachines) }
        for path in ["Parallels", "VirtualBox VMs"] { rules[Disk.join(home, path)] = .each(.virtualMachines) }
        for path in Self.programs { rules[Disk.join(home, path)] = .each(.apps) }
        for path in ["Applications", "Library", "Library/Application Support", "opt", "opt/homebrew", "opt/homebrew/Cellar", "opt/homebrew/Caskroom", "usr/local", "usr/local/Cellar", "usr/local/Caskroom"] { rules[Disk.join(top, path)] = .each(.apps) }
        rules[Disk.join(top, "Library/Caches")] = .each(.madeByTools)
        rules[Disk.join(top, "Library/Developer/CoreSimulator")] = .whole(.virtualMachines)
        for path in ["System", "usr", "bin", "sbin", "private/var", "private/etc", "Library/Updates"] { rules[Disk.join(top, path)] = .whole(.macOS) }
        for path in ["System/Volumes", "Volumes", "dev"] { rules[Disk.join(top, path)] = .elsewhere }
        self.rules = rules
    }

    /// Whether reading in there can wait for somebody's answer.
    func mayAsk(_ path: String) -> Bool { asking.contains(path) }

    /// `/Users`, whose homes are places of their own.
    var users: String { Disk.join(top, "Users") }

    /// FXer's own copies for Review Changes share their room with the files they were made of, in every FXer there is, trials too.
    func isOwnCopies(_ path: String) -> Bool {
        let support = Disk.join(home, "Library/Application Support/FXer")
        guard path.utf8.starts(with: support.utf8), path.hasSuffix("/" + KeptFolders.name) else { return false }
        return path.utf8.dropFirst(support.utf8.count).count { $0 == UInt8(ascii: "/") } == 1
    }

    /// A hidden folder in the home belongs to the program that made it. Many are repositories or full of source files, and would pass for somebody's own code.
    func isProgramsOwn(_ path: String, _ name: String) -> Bool { name.hasPrefix(".") && path == Disk.join(home, name) }

    /// A home folder is no project, whatever lies in it, and neither is anything above it.
    func isHomeOrAbove(_ path: String) -> Bool { path == top || path == home || Self.isInside(home, path) }

    /// A stray `package.json` among the downloads makes no project of them. A repository does.
    func isPersonal(_ path: String) -> Bool {
        ["Desktop", "Documents", "Downloads", "Pictures", "Movies", "Music", "Public", "Library"].contains { path == Disk.join(home, $0) }
    }

    /// The way people know: the startup disk is two volumes joined into one, and the second has a way of its own.
    static func known(_ path: String) -> String {
        let data = "/System/Volumes/Data"
        if path == data { return "/" }
        return isInside(path, data) ? "/" + PathTools.relative(path, to: data) : path
    }

    /// Somewhere below, by bytes: an accent at the start of a name would join the slash before it.
    static func isInside(_ path: String, _ folder: String) -> Bool {
        if folder == "/" { return path != "/" }
        let path = path.utf8, folder = folder.utf8
        return path.count > folder.count && path.starts(with: folder) && path[path.index(path.startIndex, offsetBy: folder.count)] == UInt8(ascii: "/")
    }
}
