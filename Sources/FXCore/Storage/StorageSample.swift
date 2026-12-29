#if DEBUG || FXER_TOOLS
import Foundation

extension StorageCount {
    /// Made up, for pictures and checks of the view. Not in a release.
    package enum Sample: String, CaseIterable { case disk, asks, counting, folder, empty, single, long, many }

    package static func sample(_ which: Sample, home: String = "/Users/me") -> StorageCount {
        func bytes(_ gigabytes: Double) -> Int64 { Int64((gigabytes * 1000).rounded()) * 1_000_000 }
        func sizes(_ parts: [(StorageKind, Double)]) -> KindSizes { parts.reduce(into: KindSizes()) { $0[$1.0] += bytes($1.1) } }
        func tally(_ parts: [(StorageKind, Double)]) -> Tally { Tally(sizes: sizes(parts), files: 1) }
        func place(_ path: String, _ parts: (StorageKind, Double)...) -> Row { Row(path: path, isFolder: true, kind: nil, tally: tally(parts)) }
        func thing(_ path: String, _ kind: StorageKind, _ size: Double, isFolder: Bool = true) -> Row {
            var one = tally([(kind, size)])
            one.things[kind.rawValue] = 1
            return Row(path: path, isFolder: isFolder, kind: kind, tally: one)
        }
        func made(_ root: String, _ all: [(StorageKind, Double)], _ places: [Row], _ others: Int, _ rest: [(StorageKind, Double)]) -> StorageCount {
            var count = StorageCount(root: root)
            count.isFinished = true
            count.tally = tally(all)
            count.places = Listing(kept: places, rest: Smaller(count: others, sizes: sizes(rest)))
            return count
        }
        let dev = home + "/dev"
        switch which {
        case .asks:
            var count = sample(.disk, home: home)
            count.asks = ["Desktop", "Documents", "Downloads", "Library/Mobile Documents", "Movies", "Music", "Pictures"].map { home + "/" + $0 }
            for path in count.asks { if count.moveToTrash(path) { count.trashWasEmptied() } }
            return count
        case .disk:
            var count = made("/", [(.photosAndVideos, 96.4), (.madeByTools, 78.3), (.apps, 61.7), (.virtualMachines, 44), (.documents, 21.6), (.code, 9.8), (.macOS, 24.9), (.everythingElse, 18.3)], [
                place(home + "/Pictures", (.photosAndVideos, 71.2)), place(dev, (.madeByTools, 53.6), (.code, 9.8)),
                place(home + "/Library", (.virtualMachines, 20), (.madeByTools, 18.6), (.apps, 9.4), (.everythingElse, 10.6)), place("/Applications", (.apps, 52.3)),
                place(home + "/Movies", (.photosAndVideos, 25.2)), place(home + "/.colima", (.virtualMachines, 24)), place(home + "/Downloads", (.documents, 8.8), (.everythingElse, 6.1)),
                place(home + "/Documents", (.documents, 12.8)), place(home + "/.npm", (.madeByTools, 6.1)),
            ], 14, [(.everythingElse, 1.6)])
            count.disk = DiskRoom(capacity: bytes(494.4), used: bytes(371.2), free: bytes(123.2))
            let tools = [thing(dev + "/tidewatch/target", .madeByTools, 21.4), thing(home + "/Library/Caches", .madeByTools, 18.6), thing(dev + "/lighthouse/node_modules", .madeByTools, 9.7),
                         thing(dev + "/harbor/.build", .madeByTools, 8.2), thing(home + "/.npm", .madeByTools, 6.1), thing(dev + "/fog-horn/node_modules", .madeByTools, 5.9),
                         thing(dev + "/charts/.venv", .madeByTools, 5.1), thing(dev + "/storefront/node_modules", .madeByTools, 2.2)]
            count.things[StorageKind.madeByTools.rawValue] = Listing(kept: tools, rest: Smaller(count: 31, sizes: sizes([(.madeByTools, 1.1)])))
            count.things[StorageKind.apps.rawValue] = Listing(kept: [thing("/Applications/Xcode.app", .apps, 12.4), thing("/Applications/Blender.app", .apps, 4.1)], rest: Smaller(count: 86, sizes: sizes([(.apps, 45.2)])))
            count.things[StorageKind.photosAndVideos.rawValue] = Listing(kept: [thing(home + "/Pictures/Photos Library.photoslibrary", .photosAndVideos, 58.1), thing(home + "/Movies/regatta.mov", .photosAndVideos, 11.9, isFolder: false)],
                                                                      rest: Smaller(count: 912, sizes: sizes([(.photosAndVideos, 26.4)])))
            return count
        case .counting:
            var count = made("/", [(.photosAndVideos, 41.3), (.madeByTools, 53.6), (.apps, 52.3), (.code, 9.8), (.macOS, 24.9), (.everythingElse, 2.2)], [
                place(dev, (.madeByTools, 53.6), (.code, 9.8)), place("/Applications", (.apps, 52.3)), place(home + "/Pictures", (.photosAndVideos, 41.3)), place(home + "/Downloads", (.everythingElse, 2.2)),
            ], 0, [])
            count.isFinished = false
            count.disk = DiskRoom(capacity: bytes(494.4), used: bytes(371.2), free: bytes(123.2))
            return count
        case .folder:
            var count = made(dev, [(.madeByTools, 53.6), (.code, 9.8)], [
                place(dev + "/tidewatch", (.madeByTools, 21.4), (.code, 2.5)), place(dev + "/lighthouse", (.madeByTools, 9.7), (.code, 3.4)), place(dev + "/harbor", (.madeByTools, 8.2), (.code, 0.8)),
                place(dev + "/fog-horn", (.madeByTools, 5.9), (.code, 0.7)), place(dev + "/charts", (.madeByTools, 5.1), (.code, 1.2)), place(dev + "/storefront", (.madeByTools, 2.2), (.code, 0.9)),
            ], 3, [(.madeByTools, 1.1), (.code, 0.3)])
            count.things[StorageKind.madeByTools.rawValue] = Listing(kept: [thing(dev + "/tidewatch/target", .madeByTools, 21.4), thing(dev + "/lighthouse/node_modules", .madeByTools, 9.7)], rest: Smaller(count: 9, sizes: sizes([(.madeByTools, 22.5)])))
            count.tally.notOpened = 2
            return count
        // More than a window shows.
        case .many:
            let places = (1...40).map { place(dev + "/boat-\($0)", (.code, Double(50 - $0) / 10)) }
            return made(dev, [(.code, 118)], places, 0, [])
        case .empty: return made(home + "/new", [], [], 0, [])
        case .single:
            return made(home + "/Movies", [(.photosAndVideos, 25.2)], [
                Row(path: home + "/Movies/regatta.mov", isFolder: false, kind: nil, tally: tally([(.photosAndVideos, 11.9)])), place(home + "/Movies/Trailers", (.photosAndVideos, 8.6)),
                Row(path: home + "/Movies/harbour at dawn.mp4", isFolder: false, kind: nil, tally: tally([(.photosAndVideos, 4.7)])),
            ], 0, [])
        case .long:
            let name = "a name that goes on and on " + String(repeating: "and on ", count: 24) + "to its end", folder = String(repeating: "W", count: 200)
            var count = made(dev, [(.madeByTools, 9000.4), (.code, 1234.5)], [place(dev + "/" + name, (.madeByTools, 9000.4), (.code, 1000)), place(dev + "/" + folder, (.code, 234.5))], 0, [])
            count.things[StorageKind.madeByTools.rawValue] = Listing(kept: [thing(dev + "/" + folder + "/" + name, .madeByTools, 9000), thing(dev + "/" + folder + "/a", .madeByTools, 0.4)])
            return count
        }
    }
}
#endif
