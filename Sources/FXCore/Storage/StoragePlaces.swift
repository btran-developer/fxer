import Foundation

/// Every place that the storage view knows by its path. The one list of what is never opened is here, too.
public struct StoragePlaces: Sendable {
    enum Rule: Equatable, Sendable {
        /// Never opened: macOS would ask a question, for some of them after every launch, or refuse.
        case guarded
        /// Not part of what is counted: other disks, and the second way to the same files.
        case elsewhere
        /// All of it is of this kind, and it is one thing in the list.
        case whole(StorageKind)
        /// Each thing in it is one in the list.
        case each(StorageKind)
        /// As if it were not inside of what is around it.
        case ordinary
    }

    /// In a home folder. Containers ask again after every launch; Calendars, Reminders and AddressBook ask once; for the rest it takes Full Disk Access.
    private static let guarded = [
        "Library/Containers", "Library/Group Containers", "Library/Daemon Containers", ".Trash", "Library/Mail", "Library/Messages", "Library/Safari",
        "Library/Calendars", "Library/Reminders", "Library/Application Support/AddressBook", "Library/Application Support/MobileSync",
        "Library/Application Support/CallHistoryDB", "Library/Application Support/com.apple.TCC", "Library/HomeKit", "Library/Cookies", "Library/Suggestions",
        "Library/Metadata/CoreSpotlight", "Library/IdentityServices", "Library/PersonalizationPortrait", "Library/Biome", "Library/Accounts",
    ]

    /// Caches in a home folder. Only what is made or fetched again by itself: no toolchains, no settings.
    private static let caches = [
        "Library/Developer/Xcode/DerivedData", ".npm", ".cargo/registry", ".cargo/git", ".m2/repository", ".gradle/caches", ".bun/install/cache", "go/pkg/mod",
        "Library/pnpm/store", ".pnpm-store", ".yarn/berry/cache", ".nuget/packages", ".ivy2/cache", ".cocoapods/repos", ".pub-cache/hosted", ".composer/cache",
    ]
    private static let machines = ["Library/Developer/CoreSimulator", ".colima", ".lima", ".docker", ".tart", ".android/avd", ".vagrant.d/boxes", ".local/share/containers"]
    /// Programs that a tool installed. Many are repositories or full of source files, and would pass for somebody's own code.
    private static let toolchains = [".rustup", ".nvm", ".pyenv", ".rbenv", ".asdf", ".volta", ".sdkman", ".local/share/mise"]

    let home: String
    /// Where the startup disk begins: `/`, except in tests.
    let top: String
    let rules: [String: Rule]

    public init(home: String = NSHomeDirectory()) { self.init(home: home, top: "/") }

    init(home: String, top: String) {
        self.home = home
        self.top = top
        var rules: [String: Rule] = [:]
        for path in Self.guarded { rules[Disk.join(home, path)] = .guarded }
        for path in Self.caches { rules[Disk.join(home, path)] = .whole(.madeByTools) }
        for path in ["Library/Caches", ".cache"] { rules[Disk.join(home, path)] = .each(.madeByTools) }
        for path in Self.machines { rules[Disk.join(home, path)] = .whole(.virtualMachines) }
        for path in ["Parallels", "VirtualBox VMs"] { rules[Disk.join(home, path)] = .each(.virtualMachines) }
        for path in Self.toolchains { rules[Disk.join(home, path)] = .whole(.apps) }
        for path in ["Applications", "Library/Application Support"] {
            rules[Disk.join(home, path)] = .each(.apps)
            rules[Disk.join(top, path)] = .each(.apps)
        }
        for path in ["opt/homebrew", "usr/local/Cellar", "usr/local/Caskroom"] { rules[Disk.join(top, path)] = .each(.apps) }
        rules[Disk.join(top, "usr/local/Homebrew")] = .whole(.apps)
        rules[Disk.join(top, "Library/Developer/CoreSimulator")] = .whole(.virtualMachines)
        for path in ["System", "usr", "bin", "sbin", "private/var", "private/etc"] { rules[Disk.join(top, path)] = .whole(.macOS) }
        rules[Disk.join(top, "usr/local")] = .ordinary
        for path in ["System/Volumes", "Volumes", "dev"] { rules[Disk.join(top, path)] = .elsewhere }
        self.rules = rules
    }

    /// `/Users`, whose homes are places of their own.
    var users: String { Disk.join(top, "Users") }

    /// FXer's own copies for Review Changes share their room with the files they were made of, in every FXer there is, trials too.
    func isOwnCopies(_ path: String) -> Bool {
        let support = Disk.join(home, "Library/Application Support/FXer")
        guard path.utf8.starts(with: support.utf8), path.hasSuffix("/" + KeptFolders.name) else { return false }
        return path.utf8.dropFirst(support.utf8.count).count { $0 == UInt8(ascii: "/") } == 1
    }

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
