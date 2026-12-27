/// What something on the disk is, in the order in which the rules are asked: the first that fits.
public enum StorageKind: Int, Sendable, CaseIterable {
    case macOS, madeByTools, virtualMachines, apps, photosAndVideos, documents, code, everythingElse
    /// Only for a disk: what is used and was not counted.
    case notLookedInto

    public var title: String {
        switch self {
        case .macOS: "macOS"
        case .madeByTools: "Made by tools"
        case .virtualMachines: "Virtual machines"
        case .apps: "Apps"
        case .photosAndVideos: "Photos and videos"
        case .documents: "Documents"
        case .code: "Code"
        case .everythingElse: "Everything else"
        case .notLookedInto: "Not looked into"
        }
    }

    /// One sentence for the kinds whose name doesn't say enough.
    public var explanation: String? {
        switch self {
        case .madeByTools: "Build folders, packages and caches. Tools make them again when needed."
        case .notLookedInto: "Other apps’ private data, the Trash, snapshots and what macOS keeps for itself. FXer doesn’t open these."
        default: nil
        }
    }

    /// Always at the end of the list, whatever their size.
    var isLast: Bool { self == .macOS || self == .everythingElse || self == .notLookedInto }

    static let counted = allCases.filter { $0 != .notLookedInto }
}

/// Room on the disk for each kind, in bytes.
public struct KindSizes: Sendable, Equatable {
    var values = SIMD8<Int64>()

    public var total: Int64 { values.wrappedSum() }

    public internal(set) subscript(kind: StorageKind) -> Int64 {
        get { kind == .notLookedInto ? 0 : values[kind.rawValue] }
        set { if kind != .notLookedInto { values[kind.rawValue] = newValue } }
    }

    /// Those there are, largest first, for a bar in their colours.
    public var parts: [(kind: StorageKind, size: Int64)] {
        StorageKind.counted.map { ($0, self[$0]) }.filter { $0.1 > 0 }.sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0.rawValue < $1.0.rawValue }
    }
}

/// Kinds told from the end of a name. `.ts` and `.mts` are TypeScript here, not video.
enum StorageEndings {
    private static let lists: [(StorageKind, String)] = [
        (.virtualMachines, "qcow qcow2 vmdk vdi vhd vhdx utm pvm vmwarevm"),
        (.photosAndVideos, """
            jpg jpeg jpe png heic heif avif gif webp tif tiff bmp psd raw cr2 cr3 crw nef nrw arw dng raf orf rw2 pef srw mov mp4 m4v avi mkv webm mpg mpeg wmv flv \
            3gp m2ts braw r3d photoslibrary photolibrary aplibrary migratedphotolibrary imovielibrary fcpbundle tvlibrary lrcat lrdata lrlibrary
            """),
        (.documents, "pdf doc docx dot dotx odt ods odp rtf rtfd pages numbers key xls xlsx xlsm csv tsv ppt pptx txt text md markdown epub ibooks tex bib vsdx graffle sketch fig"),
        (.code, "ipynb dart ex exs erl hs clj scala zig jl pl pm vim el proto graphql ps1 bat s asm wat patch diff rst xcodeproj xcworkspace playground xcassets"),
        (.apps, "app"),
    ]

    private static let table: [UInt128: StorageKind] = {
        var table: [UInt128: StorageKind] = [:]
        // `log` is no document that somebody wrote, and no code.
        for ending in Language.extensions where ending != "log" { table[key(Array(ending.utf8)[...])] = .code }
        for (kind, endings) in lists { for ending in endings.split(separator: " ") { table[key(Array(ending.utf8)[...])] = kind } }
        table[0] = nil
        return table
    }()

    /// Zero when it is too long for any that is known.
    private static func key(_ ending: some Collection<UInt8>) -> UInt128 {
        guard ending.count <= 16 else { return 0 }
        return ending.reduce(0) { $0 << 8 | UInt128((65...90).contains($1) ? $1 + 32 : $1) }
    }

    /// By bytes, because this is asked for every file there is.
    static func kind(_ name: some BidirectionalCollection<UInt8>) -> StorageKind? {
        guard let dot = name.lastIndex(of: UInt8(ascii: ".")), dot != name.startIndex else { return nil }
        return table[key(name[name.index(after: dot)...])]
    }
}
