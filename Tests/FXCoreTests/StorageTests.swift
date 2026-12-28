import Foundation
import Testing
@testable import FXCore

/// A made-up startup disk with a made-up home, in a temporary folder.
private final class MadeUpDisk {
    let temp: TempFolder
    let top: String
    var home: String { top + "/Users/me" }
    /// Most tests want everything. Those about questions say so.
    var opens = StoragePlaces.Opens.all
    var places: StoragePlaces { StoragePlaces(home: home, top: top, opens: opens) }

    init() throws {
        temp = try TempFolder()
        top = try #require(PathTools.realPath(temp.path))
        try temp.folder("Users/me")
    }

    /// Contents that take room, in blocks of 4 KB. Makes the folders on the way.
    func add(_ path: String, _ blocks: Int = 1) throws {
        let whole = path.hasPrefix("~") ? home + path.dropFirst() : top + "/" + path
        // By bytes, because of names that begin with an accent.
        let cut = try #require(whole.utf8.lastIndex(of: UInt8(ascii: "/")))
        try FileManager.default.createDirectory(atPath: String(whole[..<cut]), withIntermediateDirectories: true)
        #expect(FileManager.default.createFile(atPath: whole, contents: Data(repeating: 7, count: blocks * 4096)))
    }

    func path(_ path: String) -> String { path.hasPrefix("~") ? home + path.dropFirst() : top + "/" + path }

    func count(_ path: String = "", room: DiskRoom? = nil, workers: Int = 4) throws -> StorageCount {
        let root = path.isEmpty ? top : self.path(path)
        return try StorageCounter(places: places, room: { [top] in $0 == top ? room : nil }).count(root, workers: workers)
    }
}

private let block: Int64 = 4096

/// For what changes something: `#expect` holds its values in constants.
private func check(_ isRight: Bool, at place: SourceLocation = #_sourceLocation) { #expect(isRight, sourceLocation: place) }

private extension StorageCount {
    /// In blocks, by kind.
    var blocks: [StorageKind: Int64] { Dictionary(uniqueKeysWithValues: tally.sizes.parts.map { ($0.kind, $0.size / block) }) }
    func names(_ kind: StorageKind) -> [String] { things(of: kind).rows.map { String($0.path.dropFirst(root.count + 1)) } }
    var placeNames: [String] { places.rows.map { String($0.path.dropFirst(root.count + 1)) } }
    /// Whatever is counted is in exactly one place and in exactly one thing.
    var addsUp: Bool {
        func sum(_ listing: Listing) -> Int64 { listing.rows.reduce(listing.rest.size) { $0 + $1.size } }
        return sum(places) == counted && StorageKind.counted.allSatisfy { sum(things(of: $0)) == tally.sizes[$0] }
    }
}

@Suite struct StorageCountingTests {
    private func du(_ path: String) throws -> Int64 {
        let output = try shell(["/usr/bin/env", "BLOCKSIZE=512", "/usr/bin/du", "-s", path]).output
        return try #require(Int64(output.prefix { $0 != "\t" })) * 512
    }

    @Test func theSumAgreesWithDu() throws {
        let disk = try MadeUpDisk(), outside = try TempFolder()
        for number in 0..<300 { try disk.add("tree/\(number % 17)/\(number % 5)/file \(number).txt", number % 7) }
        try disk.add("tree/e\u{301}/\u{301}accent", 3)
        // Several names, a link to something large, a file with a hole, one with a second part, and one that macOS compressed.
        try disk.add("tree/store/a", 40)
        for name in ["b", "c"] { #expect(link(disk.path("tree/store/a"), disk.path("tree/3/" + name)) == 0) }
        try outside.file("large", bytes: 4_000_000)
        try disk.temp.link("tree/link", to: outside.path + "/large")
        try disk.temp.link("tree/folder link", to: outside.path)
        let hole = open(disk.path("tree/hole"), O_CREAT | O_WRONLY, 0o600)
        #expect(ftruncate(hole, 50_000_000) == 0 && pwrite(hole, "x", 1, 30_000_000) == 1)
        close(hole)
        try disk.add("tree/fork", 1)
        try Data(count: 90_000).write(to: URL(filePath: disk.path("tree/fork/..namedfork/rsrc")))
        try Data(count: 3_000_000).write(to: URL(filePath: outside.path + "/plain"))
        #expect(try shell(["/usr/bin/ditto", "--hfsCompression", outside.path + "/plain", disk.path("tree/compressed")]).status == 0)
        sync()

        let count = try disk.count("tree")
        let expected = try du(disk.path("tree"))
        #expect(count.counted == expected)
        #expect(count.addsUp && count.isFinished && count.notOpenedCount == 0)
        #expect(count.things(of: .everythingElse).rows.contains { $0.name == "\u{301}accent" && $0.folder.hasSuffix("/e\u{301}") })
    }

    /// `du` itself gives up on these.
    @Test func pathsLongerThanMacOSTakesAreCounted() throws {
        let disk = try MadeUpDisk()
        try disk.temp.folder("tree")
        // Seven folders of 200 letters.
        let long = String(repeating: "n", count: 200)
        #expect(try shell(["/bin/sh", "-c", "cd \"$1\" && for i in 1 2 3 4 5 6 7; do mkdir $2 && cd $2 || exit 1; done; head -c 204800 /dev/zero > deep.pdf", "sh", disk.path("tree"), long]).status == 0)
        let count = try disk.count("tree"), row = try #require(count.things(of: .documents).rows.first)
        #expect(row.name == "deep.pdf" && row.path.utf8.count > 1024 && row.size == 50 * block && count.notOpenedCount == 0)
    }

    @Test func aFileWithSeveralNamesCountsOnceAndAlwaysInTheSamePlace() throws {
        let disk = try MadeUpDisk()
        try disk.add("t/m/first.pdf", 10)
        for name in ["t/b/second.zip", "t/z/third.pdf"] {
            try disk.temp.folder(PathTools.parent(of: "/" + name)!)
            #expect(link(disk.path("t/m/first.pdf"), disk.path(name)) == 0)
        }
        try disk.add("t/m/own.pdf", 2)
        for workers in [1, 2, 8] {
            let count = try disk.count("t", workers: workers)
            #expect(count.blocks == [.everythingElse: 10, .documents: 2])
            #expect(count.placeNames == ["b", "m"] && count.addsUp && count.files == 2)
        }
        // Enough of them that no order of reading is right by luck.
        for number in 0..<20 {
            try disk.add("many/\(number)/file.pdf", 1)
            try disk.temp.folder("many/\((number + 7) % 20)")
            #expect(link(disk.path("many/\(number)/file.pdf"), disk.path("many/\((number + 7) % 20)/other.zip")) == 0)
        }
        let owners = (0..<20).map { min("many/\($0)/file.pdf", "many/\(($0 + 7) % 20)/other.zip") }
        let many = try disk.count("many")
        #expect(Set((many.names(.documents) + many.names(.everythingElse)).map { "many/" + $0 }) == Set(owners))
        // Its room stays while it has another name.
        var count = try disk.count("t")
        check(count.moveToTrash(disk.path("t/m")) && !count.freesLess)
        check(count.moveToTrash(disk.path("t/b")) && count.freesLess)
        // Both names in one row: it all goes.
        try disk.temp.folder("u/one")
        try disk.add("u/one/a", 3)
        #expect(link(disk.path("u/one/a"), disk.path("u/one/b")) == 0)
        count = try disk.count("u")
        check(count.moveToTrash(disk.path("u/one")) && !count.freesLess && count.inTrash == 3 * block)
        // One of the names alone: nothing goes.
        count = try disk.count("u")
        check(count.moveToTrash(disk.path("u/one/a")) && count.freesLess)
    }

    @Test func linksAreNotFollowedAndOtherDisksNotEntered() throws {
        let other = try TempDisk()
        try Data(repeating: 1, count: 1_000_000).write(to: URL(filePath: other.path + "/inside.mov"))
        let around = try #require(PathTools.realPath(PathTools.parent(of: other.path)!))
        try FileManager.default.createSymbolicLink(atPath: around + "/link.mov", withDestinationPath: other.path + "/inside.mov")
        let count = try StorageCounter(places: StoragePlaces(home: "/nobody", top: around)).count(around)
        #expect(count.things(of: .photosAndVideos).rows.isEmpty && count.disk == nil)
        #expect(count.placeNames == ["image.dmg"])

        // The disk itself can be counted, and says how full it is.
        let own = try StorageCounter(places: StoragePlaces(home: "/nobody", top: "/")).count(other.path)
        let room = try #require(own.disk)
        #expect(own.things(of: .photosAndVideos).rows.map(\.name) == ["inside.mov"])
        #expect(room.used >= own.counted && room.used + room.free <= room.capacity && room.capacity > 20_000_000)
        #expect(own.notLookedInto == room.used - own.counted)
        #expect(DiskRoom.of(around) == nil)
    }

    @Test func whatCannotBeReadIsSaid() throws {
        let disk = try MadeUpDisk()
        try disk.add("t/open/a.pdf", 2)
        try disk.add("t/open/shut/b.pdf", 5)
        chmod(disk.path("t/open/shut"), 0)
        let count = try disk.count("t")
        #expect(count.blocks == [.documents: 2])
        #expect(count.notOpened == [.init(path: disk.path("t/open/shut"), reason: .refused)] && count.notOpenedCount == 1)
        #expect(count.places.rows.first?.notOpened == 1)
        // The folder itself: an error, and not an empty one.
        #expect(throws: ListingError.noPermission(byPrivacySettings: false)) { try disk.count("t/open/shut") }
        #expect(throws: ListingError.notFound) { try disk.count("t/gone") }
        #expect(throws: ListingError.notAFolder) { try disk.count("t/open/a.pdf") }
    }

    @Test func cancellingStopsIt() async throws {
        let disk = try MadeUpDisk()
        for number in 0..<400 { try disk.add("t/\(number)/a.pdf") }
        let asked = Counter()
        #expect(throws: CancellationError.self) {
            _ = try StorageCounter(places: disk.places).count(disk.path("t"), workers: 2, isCancelled: { asked.next() > 50 })
        }
        // It stopped in the middle, and didn't ask for every folder.
        #expect(asked.value < 100)

        let counter = StorageCounter(places: disk.places), path = disk.path("t")
        let task = Task { try await counter.count(path) }
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(try await counter.count(path).files == 400)
    }

    @Test func itSaysWhatItHasWhileItCounts() throws {
        let disk = try MadeUpDisk()
        for number in 0..<300 { try disk.add("Users/me/t/\(number % 30)/\(number)/a.pdf", 2) }
        let seen = Seen(), room = DiskRoom(capacity: 1_000_000_000, used: 500_000_000, free: 500_000_000)
        let last = try StorageCounter(places: disk.places, room: { [top = disk.top] in $0 == top ? room : nil }).count(disk.top, workers: 3, every: .zero, progress: { seen.all.append($0) })
        #expect(seen.all.count > 3)
        var before: Int64 = 0
        for count in seen.all {
            #expect(!count.isFinished && count.addsUp)
            // What isn't counted yet is not called "Not looked into".
            #expect(count.notLookedInto == nil && !count.kinds().contains { $0.kind == .notLookedInto })
            #expect(count.counted >= before && count.counted <= last.counted)
            before = count.counted
        }
        #expect(seen.all.contains { $0.counted > 0 && $0.counted < last.counted })
        #expect(last.isFinished && last.counted == 600 * block && last.kinds().last?.kind == .notLookedInto)
    }

    @Test func theRestIsOneRow() throws {
        let disk = try MadeUpDisk()
        for number in 0..<260 { try disk.add("t/\(number).pdf", number % 4) }
        try disk.add("t/folder/large.mov", 9)
        let count = try disk.count("t")
        #expect(count.addsUp && count.places.kept.count == 196)
        let (rows, smaller) = count.places.largest(10)
        #expect(rows.count == 10 && rows[0].name == "folder" && smaller.count == 186)
        #expect(rows.reduce(smaller.size) { $0 + $1.size } == count.counted)

        for number in 260..<400 { try disk.add("t/\(number).pdf", 1) }
        let more = try disk.count("t")
        #expect(more.places.kept.count == StorageCounter.kept && more.addsUp)
        // By number: none, one, two or three blocks, and then one each.
        let sizes = ((0..<260).map { $0 % 4 } + (260..<400).map { _ in 1 }).sorted(by: >).prefix(StorageCounter.kept)
        #expect(more.things(of: .documents).kept.map { Int($0.size / block) } == Array(sizes))
        let documents = more.things(of: .documents).largest(5)
        #expect(documents.rows.count + documents.smaller.count == 195 + 140)
        #expect(more.places.largest(5).smaller.count == 196 + 140 - 5)
    }

    @Test func rowsKeepTheirPlaceWhileItCounts() throws {
        let disk = try MadeUpDisk()
        for (name, size) in [("a.pdf", 1), ("b.zip", 5), ("c.mov", 9), ("d.swift", 7)] { try disk.add("t/" + name, size) }
        let count = try disk.count("t")
        #expect(count.places.largest(3).rows.map(\.name) == ["c.mov", "d.swift", "b.zip"])
        let kept = count.places.largest(3, after: ["a.pdf", "b.zip"].map { disk.path("t/" + $0) })
        #expect(kept.rows.map(\.name) == ["a.pdf", "b.zip", "c.mov"] && kept.smaller.count == 1 && kept.smaller.size == 7 * block)
        #expect(count.kinds().map(\.kind) == [.photosAndVideos, .code, .documents, .everythingElse])
        #expect(count.kinds(after: [.documents, .code]).map(\.kind) == [.documents, .code, .photosAndVideos, .everythingElse])
    }

    final class Counter: Sendable {
        private let lock = NSLock()
        nonisolated(unsafe) private var number = 0
        var value: Int { lock.withLock { number } }
        func next() -> Int { lock.withLock { number += 1; return number } }
    }

    /// Only one report is made at a time.
    final class Seen: @unchecked Sendable { var all: [StorageCount] = [] }
}

@Suite struct StorageKindTests {
    @Test func generatedFoldersNeedEvidence() throws {
        let disk = try MadeUpDisk()
        try disk.add("t/web/package.json")
        try disk.add("t/web/node_modules/left-pad/icon.png", 6)
        try disk.add("t/web/src/node_modules/kept.js", 2)
        try disk.add("t/house/build/plan.pdf", 4)
        try disk.add("t/node_modules/letter.pdf", 3)
        let count = try disk.count("t")
        #expect(count.names(.madeByTools) == ["web/node_modules"])
        #expect(count.blocks == [.madeByTools: 6, .documents: 7, .code: 3] && count.addsUp)
    }

    @Test func gitHasTheLastWord() throws {
        let disk = try MadeUpDisk(), repository = disk.path("t/app")
        try disk.add("t/app/package.json")
        try disk.add("t/app/dist/shipped.js", 5)
        try disk.add("t/app/tools/build/cache.bin", 7)
        try disk.add("t/app/tools/target/mine.bin", 2)
        try disk.add("t/app/node_modules/x.js", 3)
        try Data("node_modules\n/tools/build/\n".utf8).write(to: URL(filePath: repository + "/.gitignore"))
        try git(repository, "init", "-q")
        try git(repository, "add", ".")
        try git(repository, "commit", "-qm", "First")
        let count = try disk.count("t")
        // Tracked: somebody's work, though package.json is beside it. Ignored: made, though nothing beside it says so.
        #expect(count.names(.madeByTools) == ["app/tools/build", "app/node_modules"])
        #expect(count.names(.code).contains("app/dist/shipped.js") && count.names(.code).contains("app/.git"))
        #expect(count.names(.code).contains("app/tools/target/mine.bin"))
        // From further down it is the same.
        #expect(try disk.count("t/app/tools").names(.madeByTools) == ["build"])
        #expect(try disk.count("t/app/node_modules").names(.madeByTools) == ["x.js"])

        // When git can't say what it tracks, nothing is offered as made by tools.
        try Data("broken".utf8).write(to: URL(filePath: repository + "/.git/index"))
        #expect(try disk.count("t").blocks[.madeByTools] == nil)
    }

    @Test func theFirstRuleThatFitsWins() throws {
        let disk = try MadeUpDisk()
        for (path, size) in [
            ("System/Library/a.png", 1), ("usr/lib/b.swift", 1), ("private/var/db/c.pdf", 1), ("usr/local/share/d.pdf", 1),
            ("~/Library/Caches/one/e.png", 2), ("~/Library/Caches/two/f", 3), ("~/.npm/_cacache/g.pdf", 4), ("~/.cargo/registry/h.rs", 5), ("~/.cargo/config.toml", 1),
            ("~/.colima/vm/i.png", 6), ("~/Library/Application Support/Box/disk.qcow2", 7), ("~/Documents/Windows.utm/data.img", 8),
            ("~/Library/Application Support/Box/j.pdf", 9), ("Applications/K.app/Contents/k.png", 10), ("~/Downloads/L.app/l.pdf", 11), ("~/.nvm/versions/node.h", 12),
            ("opt/homebrew/Cellar/tool/x.py", 13), ("~/Pictures/m.HEIC", 14), ("~/Movies/n.mov", 15), ("~/Documents/o.pdf", 16), ("~/dev/p/Package.swift", 1),
            ("~/dev/p/data.bin", 17), ("~/dev/p/q.png", 18), ("~/Downloads/r.zip", 19), ("~/Downloads/package.json", 1), ("~/Documents/film.ts", 20),
        ] { try disk.add(path, size) }
        let count = try disk.count()
        #expect(count.blocks == [
            .macOS: 3, .madeByTools: 14, .virtualMachines: 21, .apps: 57, .photosAndVideos: 47, .documents: 16, .code: 39, .everythingElse: 19,
        ])
        #expect(count.addsUp)
        #expect(count.names(.madeByTools) == ["Users/me/.cargo/registry", "Users/me/.npm", "Users/me/Library/Caches/two", "Users/me/Library/Caches/one"])
        #expect(count.names(.virtualMachines) == ["Users/me/Documents/Windows.utm", "Users/me/Library/Application Support/Box/disk.qcow2", "Users/me/.colima"])
        #expect(count.names(.apps) == ["opt/homebrew/Cellar/tool", "Users/me/.nvm", "Users/me/Downloads/L.app", "Applications/K.app", "Users/me/Library/Application Support/Box", "Users/me/.cargo", "usr/local/share"])
        // An app's folder shows its own part, and knows what else is in it.
        let box = try #require(count.things(of: .apps).rows.first { $0.name == "Box" })
        #expect(box.size == 9 * block && box.sizes.total == 16 * block && box.folder.hasSuffix("Application Support"))
        // For the disk, the home folder is taken apart.
        #expect(count.placeNames.contains("Users/me/Library") && count.placeNames.contains("Applications") && !count.placeNames.contains("Users"))
        #expect(count.kinds().map(\.kind) == [.apps, .photosAndVideos, .code, .virtualMachines, .documents, .madeByTools, .macOS, .everythingElse])
        // Inside of a thing, what is in it are the things.
        #expect(try disk.count("~/Library/Caches/one").names(.madeByTools) == ["e.png"])
        #expect(try disk.count("~/Library/Application Support/Box").names(.apps) == ["j.pdf"])
        #expect(try disk.count("~/Library").names(.madeByTools) == ["Caches/two", "Caches/one"])
    }

    /// What came with a program goes with it, and is never offered as something that tools make again.
    @Test func partsOfProgramsAreNotMadeByTools() throws {
        let disk = try MadeUpDisk()
        for path in ["Applications/Editor.app/Contents/app", "~/.vim/plugged/thing", "~/.vscode/extensions/one", "~/.local/share/nvim", "~/Library/Application Support/Zed/languages/x", "opt/homebrew/lib", "opt/tool"] {
            try disk.add(path + "/package.json")
            try disk.add(path + "/node_modules/a/index.js", 2)
            try disk.add(path + "/dist/b.js", 3)
        }
        // Caches among them still are, wherever they lie, and so is a project of somebody's own.
        try disk.add("~/.npm/x", 4)
        try disk.add("~/.cache/y/z", 5)
        try disk.add("Library/Caches/w/v", 6)
        try disk.add("~/dev/p/package.json")
        try disk.add("~/dev/p/node_modules/a.js", 7)
        try disk.add("Library/Updates/1/new.pkg", 8)
        let count = try disk.count()
        #expect(count.blocks == [.apps: 42, .madeByTools: 22, .code: 1, .macOS: 8] && count.addsUp)
        #expect(count.names(.madeByTools) == ["Users/me/dev/p/node_modules", "Library/Caches/w", "Users/me/.cache/y", "Users/me/.npm"])
    }

    @Test func aPackageIsOneThing() throws {
        let disk = try MadeUpDisk()
        try disk.add("t/Letter.rtfd/picture.png", 2)
        try disk.add("t/Letter.rtfd/TXT.rtf", 1)
        try disk.add("t/Album.photoslibrary/originals/1/a.heic", 5)
        try disk.add("t/Album.photoslibrary/database/b.sqlite", 4)
        try disk.add("t/v1.2/a.pdf", 1)
        let count = try disk.count("t")
        #expect(count.names(.photosAndVideos) == ["Album.photoslibrary"] && count.names(.documents) == ["Letter.rtfd", "v1.2/a.pdf"])
        #expect(count.blocks == [.photosAndVideos: 9, .documents: 4] && count.things(of: .photosAndVideos).rows[0].isFolder)
    }

    @Test func aHomeFolderIsNoProject() throws {
        let disk = try MadeUpDisk()
        try disk.add("~/package.json")
        try disk.add("~/build/mine.bin", 3)
        try disk.add("~/Downloads/Makefile")
        try disk.add("~/Downloads/file.bin", 2)
        let count = try disk.count("~")
        #expect(count.blocks == [.code: 1, .everythingElse: 6])
    }

    /// Every one on the list, with something in it, that must not be found.
    @Test func guardedPlacesAreNeverOpened() throws {
        let disk = try MadeUpDisk(), places = disk.places
        let guarded = places.rules.filter { $0.value == .guarded }.keys.sorted()
        for name in ["Containers", "Group Containers", "Mail", "Messages", "Safari"] { #expect(guarded.contains(disk.path("~/Library/" + name))) }
        #expect(guarded.contains(disk.path("~/.Trash")))
        for path in guarded { try disk.add(String(path.dropFirst(disk.top.count + 1)) + "/secret.pdf", 3) }
        try disk.add(".Trashes/501/old.pdf", 2)
        try disk.add("~/Library/mine.pdf", 1)
        // Without the right to read, an attempt would be called refused.
        for path in guarded { chmod(path, 0) }
        let count = try disk.count(room: DiskRoom(capacity: 900 * block, used: 500 * block, free: 400 * block))
        #expect(count.blocks == [.apps: 1])
        #expect(Set(count.notOpened.map(\.path)) == Set(guarded + [disk.path(".Trashes")]) && count.notOpened.allSatisfy { $0.reason == .guarded })
        #expect(count.notLookedInto == 499 * block)
        // Nor when somebody is in there already.
        for path in guarded { chmod(path, 0o700) }
        let trash = disk.path("~/.Trash")
        #expect(throws: StorageProblem.notOpened(trash, .guarded)) { try disk.count("~/.Trash") }
        try disk.temp.folder("Users/me/Library/Containers/app/Data")
        #expect(throws: StorageProblem.notOpened(disk.path("~/Library/Containers"), .guarded)) { try disk.count("~/Library/Containers/app/Data") }
    }

    private static let asking = ["Desktop", "Documents", "Downloads", "Library/CloudStorage", "Library/Mobile Documents", "Movies", "Music", "Pictures"]

    @Test func whatMacOSAsksAboutWaitsForSomebody() throws {
        let disk = try MadeUpDisk(), asking = Self.asking.map { disk.path("~/" + $0) }
        for name in Self.asking { try disk.add("~/\(name)/in/a.pdf", 2) }
        try disk.add("~/b.pdf", 1)
        let read = Paths()
        func count(_ path: String, _ opens: StoragePlaces.Opens) throws -> StorageCount {
            disk.opens = opens
            var counter = StorageCounter(places: disk.places)
            counter.onRead = { read.add($0) }
            return try counter.count(disk.path(path))
        }
        var now = try count("", .none)
        #expect(now.blocks == [.documents: 1] && now.asks == asking && now.notOpened.allSatisfy { $0.reason == .asks })
        // Not even looked at.
        #expect(read.all.allSatisfy { path in !asking.contains { path.hasPrefix($0) } })
        // Those whose answer is known.
        now = try count("", .only([asking[0]]))
        #expect(now.blocks == [.documents: 3] && now.asks == Array(asking.dropFirst()))
        now = try count("", .all)
        #expect(now.blocks == [.documents: 17] && now.asks.isEmpty && now.notOpenedCount == 0)
        // Whoever goes there has decided, for this one.
        for name in Self.asking {
            now = try count("~/" + name, .none)
            #expect(now.blocks == [.documents: 2] && now.asks.isEmpty)
            #expect(try count("~/\(name)/in", .none).blocks == [.documents: 2])
        }
        #expect(try count("~/Library", .none).asks.count == 2)
        // Somebody said no.
        chmod(asking[0], 0)
        now = try count("", .all)
        #expect(now.asks.isEmpty && now.notOpened == [.init(path: asking[0], reason: .refused)])
        chmod(asking[0], 0o700)
        #expect(Self.asking.filter { StoragePlaces.isSettledByReading(disk.path("~/" + $0), home: disk.home) } == ["Desktop", "Documents", "Downloads"])
    }

    /// macOS keeps whoever opens such a folder waiting until somebody answers.
    @Test func anOpenQuestionHoldsUpNothingElse() async throws {
        let disk = try MadeUpDisk()
        for name in Self.asking { try disk.add("~/\(name)/a.pdf", 2) }
        for number in 0..<60 { try disk.add("~/dev/\(number)/b.png", 1) }
        let read = Paths(), answer = DispatchSemaphore(value: 0), asking = Set(Self.asking.map { disk.path("~/" + $0) })
        var counter = StorageCounter(places: disk.places)
        counter.onRead = { path in
            read.add(path)
            if asking.contains(path) { answer.wait(); answer.signal() }
        }
        let task = Task { [counter] in try await counter.count(disk.top) }
        // All the others are read while nobody has answered.
        let limit = ContinuousClock.now + .seconds(20)
        while read.all.count(where: { $0.contains("/dev/") }) < 60, .now < limit { try await Task.sleep(for: .milliseconds(5)) }
        let whileWaiting = read.all
        answer.signal()
        let count = try await task.value
        #expect(whileWaiting.count { $0.contains("/dev/") } == 60)
        #expect((1..<StorageCounter.workers).contains(whileWaiting.count { asking.contains($0) }))
        #expect(count.blocks == [.documents: 16, .photosAndVideos: 60])
    }

    /// One place with very many folders must not keep what is large elsewhere waiting.
    @Test func placesTakeTurns() throws {
        let disk = try MadeUpDisk()
        // Several, so that the order of names on the disk can't make it right by luck.
        for number in 0..<300 { try disk.add("t/many \(number % 6)/\(number)/a.txt") }
        for name in ["a", "b", "z"] { try disk.add("t/\(name)/in/large.mov", 50) }
        let read = Paths()
        var counter = StorageCounter(places: disk.places)
        counter.onRead = { read.add($0) }
        let count = try counter.count(disk.path("t"), workers: 1)
        #expect(count.files == 303)
        #expect(try #require(read.all.lastIndex { $0.hasSuffix("/in") }) < 30)
    }

    @Test func otherVolumesOfMacOSBelongToIt() throws {
        let disk = try MadeUpDisk()
        try disk.add("System/a", 5)
        try disk.add("~/b.pdf", 1)
        let count = try disk.count(room: DiskRoom(capacity: 100 * block, used: 60 * block, free: 40 * block, system: 20 * block))
        #expect(count.blocks == [.macOS: 25, .documents: 1] && count.addsUp && count.notLookedInto == 34 * block)
        #expect(count.places.rows.first?.name == "System" && count.places.rows.first?.size == 25 * block)
        // On this Mac: what it starts from and memory on the disk, never more than is used.
        let room = try #require(DiskRoom.of("/"))
        #expect(room.system > 0 && room.system < room.used)
    }

    final class Paths: Sendable {
        private let lock = NSLock()
        nonisolated(unsafe) private var paths: [String] = []
        var all: [String] { lock.withLock { paths } }
        func add(_ path: String) { lock.withLock { paths.append(path) } }
    }

    @Test func ownCopiesAreLeftOut() throws {
        let disk = try MadeUpDisk()
        for name in ["FXer", "FXer Debug", "Kept"] { try disk.add("~/Library/Application Support/\(name)/Kept/x/a.swift", 4) }
        try disk.add("~/Library/Application Support/FXer/undo.json", 1)
        let count = try disk.count("~")
        #expect(count.blocks == [.apps: 5] && count.notOpened.map(\.reason) == [.ownCopies, .ownCopies])
    }
}

@Suite struct StorageSumTests {
    @Test func theDiskAddsUp() throws {
        let disk = try MadeUpDisk()
        try disk.add("~/a.pdf", 10)
        try disk.add("System/b", 5)
        var count = try disk.count(room: DiskRoom(capacity: 100 * block, used: 60 * block, free: 40 * block))
        #expect(count.used == 60 * block && count.notLookedInto == 45 * block)
        #expect(count.kinds().map(\.kind) == [.documents, .macOS, .notLookedInto] && count.kinds().reduce(0) { $0 + $1.size } == count.used)
        var bar = count.bar()
        #expect(abs(bar.parts.reduce(bar.free) { $0 + $1.share } - 1) < 0.000_001 && abs(bar.free - 0.4) < 0.000_001)

        // Copies that share their room count more than is used: never below zero, and the bar still fits.
        count = try disk.count(room: DiskRoom(capacity: 100 * block, used: 12 * block, free: 88 * block))
        #expect(count.notLookedInto == 0 && !count.kinds().contains { $0.kind == .notLookedInto })
        bar = count.bar()
        #expect(abs(bar.parts.reduce(bar.free) { $0 + $1.share } - 1) < 0.000_001)

        // A folder has neither.
        count = try disk.count("~")
        #expect(count.disk == nil && count.notLookedInto == nil && count.used == 10 * block && count.bar().free == 0)
        #expect(try disk.count().counted == 15 * block)
    }

    @Test func pathsAreThoseThatPeopleKnow() {
        #expect(StoragePlaces.known("/System/Volumes/Data/Users/me") == "/Users/me")
        #expect(StoragePlaces.known("/System/Volumes/Data") == "/")
        #expect(StoragePlaces.known("/System/Volumes/Database") == "/System/Volumes/Database")
        #expect(StoragePlaces.known("/Users/me") == "/Users/me")
        // The second way to the same files is not taken, and neither are other disks.
        let rules = StoragePlaces(home: "/Users/me").rules
        #expect(rules["/System/Volumes"] == .elsewhere && rules["/Volumes"] == .elsewhere)
    }

    /// Taking something out must give what a new count gives, whatever it is.
    @Test func movingToTheTrashNeedsNoNewCount() throws {
        var random = SplitMix(seed: 11)
        for round in 0..<12 {
            let disk = try MadeUpDisk()
            try disk.add("~/dev/web/package.json")
            try disk.temp.folder("Users/me/.Trash")
            let folders = ["~/dev/web/node_modules/a", "~/dev/web/src", "~/Library/Caches/one", "~/Library/Application Support/Box/deep", "~/Pictures/L.photoslibrary",
                           "Applications/K.app", "~/Documents", "System/x", "~/Library/Application Support/Box/V.utm"]
            for number in 0..<60 {
                let ending = ["pdf", "png", "swift", "bin", "qcow2"].randomElement(using: &random)!
                try disk.add("\(folders.randomElement(using: &random)!)/\(number).\(ending)", Int.random(in: 0...20, using: &random))
            }
            let room = DiskRoom(capacity: 9_000 * block, used: 5_000 * block, free: 4_000 * block)
            let first = try disk.count(room: room)
            var count = first, gone: [String] = []
            for step in 0..<4 {
                let rows = count.places.rows + StorageKind.allCases.flatMap { count.things(of: $0).rows }
                // Without its evidence, another count would call `node_modules` something else.
                let row = try #require(rows.filter { $0.name != "package.json" }.randomElement(using: &random)), used = count.used, before = count.inTrash
                check(count.moveToTrash(row.path))
                #expect(rename(row.path, disk.path("~/.Trash/\(step)")) == 0)
                gone.append(row.path)
                #expect(count.used == used && count.inTrash == before + row.sizes.total)
                // Compared as shown: the count also remembers what went.
                let again = try disk.count(room: room)
                #expect(count.addsUp && count.blocks == again.blocks && count.notLookedInto == again.notLookedInto, "round \(round): \(row.path)")
                #expect(count.places.rows == again.places.rows && count.places.rest == again.places.rest, "round \(round): \(row.path)")
                #expect(count.things.map(\.rows) == again.things.map(\.rows) && count.files == again.files, "round \(round): \(row.path)")
            }
            for path in gone.reversed() { check(count.putBack(path)) }
            #expect(count == first)
        }
    }

    @Test func whatHasNoRowNeedsANewCount() throws {
        let disk = try MadeUpDisk()
        for number in 0..<230 { try disk.add("t/in/\(number).pdf", 1 + number % 3) }
        try disk.add("t/other.zip", 1)
        let first = try disk.count("t")
        var count = first
        check(!count.moveToTrash(disk.path("t/in/99.pdf")) && !count.moveToTrash(disk.path("t")) && !count.putBack(disk.path("t/in")) && count == first)
        // Things without a row go with the place they are in.
        check(count.moveToTrash(disk.path("t/in/2.pdf")) && count.moveToTrash(disk.path("t/in")))
        #expect(count.things(of: .documents).largest(5).smaller.count == 0 && count.blocks == [.everythingElse: 1] && count.addsUp)
        // The folder around it is still in the Trash.
        check(!count.putBack(disk.path("t/in/2.pdf")))
        check(count.putBack(disk.path("t/in")) && count.putBack(disk.path("t/in/2.pdf")) && count == first)

        check(count.moveToTrash(disk.path("t/in")) && count.inTrash == first.counted - block)
        count.trashWasEmptied()
        check(count.inTrash == 0 && !count.putBack(disk.path("t/in")))
    }

    @Test func emptyingTheTrashFreesTheDisk() throws {
        let disk = try MadeUpDisk()
        try disk.add("~/a.pdf", 10)
        var count = try disk.count(room: DiskRoom(capacity: 100 * block, used: 60 * block, free: 40 * block))
        check(count.moveToTrash(disk.path("~/a.pdf")) && count.used == 60 * block && count.notLookedInto == 60 * block)
        count.trashWasEmptied(DiskRoom(capacity: 100 * block, used: 50 * block, free: 50 * block))
        #expect(count.used == 50 * block && count.notLookedInto == 50 * block)
    }

    struct SplitMix: RandomNumberGenerator {
        var state: UInt64
        init(seed: UInt64) { state = seed }
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }
}
