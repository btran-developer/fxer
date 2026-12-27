import Foundation

/// Counts what takes up the room in a folder or on a disk. Never by itself: only when somebody asks.
///
/// Links are not followed, other disks not entered, a file with several names counts once, and nothing is fetched from iCloud.
public struct StorageCounter: Sendable {
    /// Rows that are kept for each list. The rest is only a number.
    static let kept = 200
    /// Folders read at a time. More of them wait for each other in macOS.
    static let workers = max(4, min(6, ProcessInfo.processInfo.activeProcessorCount - 2))

    let rules: StorageRules
    private let room: @Sendable (String) -> DiskRoom?
    /// Before a folder is read. Tests wait here, as macOS lets an app wait for an answer.
    var onRead: (@Sendable (String) -> Void)?

    /// - Parameter room: how full a disk is, or nil for a folder. Tests bring their own.
    public init(places: StoragePlaces = StoragePlaces(), room: @escaping @Sendable (String) -> DiskRoom? = DiskRoom.of) {
        rules = StorageRules(places: places)
        self.room = room
    }

    /// In the background, saying now and then what it has. Cancelling the task stops it, and returns at once.
    /// Throws `StorageProblem`, `ListingError` or `CancellationError`.
    public func count(_ path: String, progress: @escaping @Sendable (StorageCount) -> Void = { _ in }) async throws -> StorageCount {
        try await FolderReader.run { try count(path, workers: Self.workers, isCancelled: $0, progress: progress) }
    }

    /// Blocking.
    func count(_ path: String, workers: Int = workers, every pause: Duration = .milliseconds(250), isCancelled: () -> Bool = { false }, progress: @escaping (StorageCount) -> Void = { _ in }) throws -> StorageCount {
        guard let real = PathTools.realPath(path) else { throw ListingError(errno: errno) }
        let root = StoragePlaces.known(real)
        let setting = try rules.setting(for: root)
        let walk = StorageWalk(root: root, setting: setting, rules: rules, disk: room(root), workers: workers, pause: pause, onRead: onRead, progress: progress)
        withoutActuallyEscaping(isCancelled) { isCancelled in
            // Every use of it is over when this returns, and it only reads a flag.
            nonisolated(unsafe) let isCancelled = isCancelled
            DispatchQueue.concurrentPerform(iterations: workers) { _ in Disk.withoutDownloads { walk.work { isCancelled() } } }
        }
        if isCancelled() || walk.isStopped { throw CancellationError() }
        if walk.problem != 0 { throw ListingError(errno: walk.problem) }
        // Asked again, because the disk went on filling or emptying in the meantime.
        var count = walk.sums.count(root: root, disk: room(root))
        count.isFinished = true
        return count
    }
}

/// One count, shared by the threads that work on it.
private final class StorageWalk: @unchecked Sendable {
    struct Job {
        let path: String
        let setting: StorageRules.Setting
        /// Indices in the sums, or -1. Without a place, everything directly in here is one.
        let place: Int
        let thing: Int
        var lane = 0
    }

    /// Folders waiting to be read, for one place. The places take turns, so that one with a million small folders doesn't keep the others waiting.
    private struct Lane {
        /// macOS can ask about something in it, and whoever reads there then waits for the answer.
        let asks: Bool
        var jobs: [Job] = []
    }

    private let root: String, rules: StorageRules, disk: DiskRoom?
    private let progress: (StorageCount) -> Void
    private let onRead: (@Sendable (String) -> Void)?

    /// Guards everything below.
    private let lock = NSCondition()
    private var lanes = [Lane(asks: false)]
    /// Lanes with jobs, in the order of their turns, from `first` on.
    private var turns: [Int] = [], first = 0
    /// Those with jobs that wait because enough read where macOS asks. The rest of the count goes on.
    private var held: [Int] = [], asking = 0
    private let mostAsking: Int
    private var busy = 0
    private var device: Int32?
    private var isReporting = false
    private let pause: Duration
    /// The first comes sooner.
    private var next: ContinuousClock.Instant
    private(set) var sums = StorageSums()
    private(set) var isStopped = false
    private(set) var problem: Int32 = 0

    init(root: String, setting: StorageRules.Setting, rules: StorageRules, disk: DiskRoom?, workers: Int, pause: Duration, onRead: (@Sendable (String) -> Void)?, progress: @escaping (StorageCount) -> Void) {
        self.root = root
        self.rules = rules
        self.disk = disk
        self.pause = pause
        next = .now + pause / 2
        self.progress = progress
        self.onRead = onRead
        mostAsking = max(1, workers / 2)
        add(Job(path: root, setting: setting, place: -1, thing: -1))
    }

    func work(_ isCancelled: () -> Bool) {
        var folder = StorageFolder(), limits = StorageSums.Limits()
        while let (job, disk) = take() {
            onRead?(job.path)
            let code = folder.read(job.path, onDisk: disk, isCancelled: isCancelled)
            var found = code == 0 ? look(at: folder, job, limits) : StorageSums.Found()
            if code != 0 { found.fail(job.path, code) }
            if isCancelled() { stop(); return }
            limits = finish(job, found, folder.disk, code)
        }
    }

    private func take() -> (Job, disk: Int32?)? {
        lock.lock()
        defer { lock.unlock() }
        while !isStopped {
            if let job = nextJob() {
                busy += 1
                return (job, device)
            }
            if busy == 0 { return nil }
            lock.wait()
        }
        return nil
    }

    private func add(_ job: Job) {
        if lanes[job.lane].jobs.isEmpty { turns.append(job.lane) }
        lanes[job.lane].jobs.append(job)
    }

    private func nextJob() -> Job? {
        while first < turns.count {
            let lane = turns[first]
            first += 1
            if first > 4096, first * 2 > turns.count { turns.removeFirst(first); first = 0 }
            if lanes[lane].asks {
                guard asking < mostAsking else { held.append(lane); continue }
                asking += 1
            }
            let job = lanes[lane].jobs.removeLast()
            if !lanes[lane].jobs.isEmpty { turns.append(lane) }
            return job
        }
        return nil
    }

    private func stop() {
        lock.lock()
        isStopped = true
        lock.broadcast()
        lock.unlock()
    }

    private func finish(_ job: Job, _ found: StorageSums.Found, _ disk: Int32, _ code: Int32) -> StorageSums.Limits {
        lock.lock()
        // The first is the folder itself, alone: the others wait until it tells the disk.
        if device == nil {
            device = disk
            problem = code
        }
        if lanes[job.lane].asks {
            asking -= 1
            turns += held
            held = []
        }
        for (folder, new) in zip(found.folders, sums.add(found, to: job)) {
            var new = new
            if folder.isPlace || folder.asks {
                lanes.append(Lane(asks: folder.asks))
                new.lane = lanes.count - 1
            }
            add(new)
        }
        busy -= 1
        lock.broadcast()
        let limits = sums.limits, now = ContinuousClock.now
        guard now >= next, !isReporting, !isStopped, busy > 0 || first < turns.count else {
            lock.unlock()
            return limits
        }
        isReporting = true
        let copy = sums
        lock.unlock()
        progress(copy.count(root: root, disk: self.disk))
        lock.lock()
        isReporting = false
        // Never more than a tenth of one thread's time.
        next = .now + max(pause, (ContinuousClock.now - now) * 10)
        lock.unlock()
        return limits
    }

    private func look(at folder: StorageFolder, _ job: Job, _ limits: StorageSums.Limits) -> StorageSums.Found {
        var found = StorageSums.Found()
        var here = StorageRules.Folder(setting: job.setting)
        if job.setting.sealed == nil {
            here = rules.arrive(at: job.path, job.setting, names: folder.entries.map(folder.name),
                                folders: folder.entries.filter { $0.isFolder && !$0.isMount }.map(folder.name))
        }
        if folder.isIncomplete { found.fail(job.path, EIO) }
        for entry in folder.entries {
            if entry.isUnreadable { found.fail(Disk.join(job.path, folder.name(of: entry)), EIO); continue }
            if entry.isFolder {
                if entry.isMount || entry.isElsewhere { continue }
                let name = folder.name(of: entry), path = Disk.join(job.path, name)
                switch rules.enter(name, at: path, from: here) {
                case .closed(let reason): if let reason { found.leaveOut(path, reason) }
                case .open(let setting, let begins):
                    let isOpened = job.place < 0 && root == rules.places.top && (path == rules.places.home || path == rules.places.users)
                    found.folders.append(.init(path: path, setting: setting, begins: begins, isPlace: job.place < 0 && !isOpened, asks: rules.places.mayAsk(path)))
                }
                continue
            }
            let (kind, isOwn) = StorageRules.file(folder.bytes(of: entry), in: here.setting)
            if entry.links > 1 {
                let file = StorageSums.Linked(folder: job.path, name: folder.name(of: entry), kind: kind, size: entry.size, links: entry.links,
                                              place: job.place, thing: isOwn ? -1 : job.thing)
                found.linked.append((StorageSums.FileID(disk: folder.disk, id: entry.id), file))
                continue
            }
            found.tally.files += 1
            guard entry.size > 0 else { continue }
            found.tally.sizes.values[kind.rawValue] += entry.size
            if isOwn { found.tally.things[kind.rawValue] += 1 }
            let isThing = isOwn && entry.size >= limits.things[kind.rawValue], isPlace = job.place < 0
            if isPlace { found.filePlaces += 1 }
            guard isThing || (isPlace && entry.size >= limits.place) else { continue }
            let row = StorageSums.fileRow(Disk.join(job.path, folder.name(of: entry)), kind, entry.size, isThing: isOwn)
            if isThing { found.things.append((kind, row)) }
            if isPlace { found.places.append(row) }
        }
        return found
    }
}

/// Everything counted so far.
private struct StorageSums {
    typealias Row = StorageCount.Row
    typealias Tally = StorageCount.Tally

    struct FileID: Hashable { let disk: Int32, id: UInt64 }

    /// A file with several names. It belongs to the one that comes first, so that two counts agree whichever was met first.
    struct Linked {
        var folder: String, name: String
        var kind: StorageKind
        let size: Int64
        let links: UInt32
        var place: Int, thing: Int
        var seen: UInt32 = 1
        /// Its names are in different places, or in different things.
        var isInPlaces = false, isInThings = false
        var path: String { Disk.join(folder, name) }
    }

    /// What one folder adds.
    struct Found {
        struct Folder { let path: String, setting: StorageRules.Setting, begins: StorageKind?, isPlace: Bool, asks: Bool }
        var tally = Tally()
        var folders: [Folder] = []
        var things: [(kind: StorageKind, row: Row)] = []
        var places: [Row] = []
        var filePlaces = 0
        var linked: [(id: FileID, file: Linked)] = []
        var notOpened: [StorageCount.NotOpened] = []

        mutating func fail(_ path: String, _ code: Int32) {
            // Gone, or something else took its place in the meantime.
            if code != ENOENT, code != ENOTDIR, code != ELOOP { leaveOut(path, .refused) }
        }

        mutating func leaveOut(_ path: String, _ reason: StorageCount.NotOpened.Reason) {
            tally.notOpened += 1
            notOpened.append(.init(path: path, reason: reason))
        }
    }

    /// A file below these has no row any more.
    struct Limits {
        var things = SIMD8<Int64>()
        var place: Int64 = 0
    }

    /// The largest files of a list.
    private struct Largest {
        var rows: [Row] = []
        var limit: Int64 { rows.count < StorageCounter.kept ? 0 : rows[rows.count - 1].size }

        mutating func add(_ row: Row) {
            if rows.count == StorageCounter.kept, !Row.isLarger(row, rows[rows.count - 1]) { return }
            var low = 0, high = rows.count
            while low < high {
                let middle = (low + high) / 2
                if Row.isLarger(rows[middle], row) { low = middle + 1 } else { high = middle }
            }
            rows.insert(row, at: low)
            if rows.count > StorageCounter.kept { rows.removeLast() }
        }
    }

    /// A folder that is one thing. `outer` is the thing around it.
    private struct Thing {
        let path: String, kind: StorageKind, place: Int, outer: Int
        var tally = Tally()
    }

    private var tally = Tally()
    private var places: [(path: String, tally: Tally)] = []
    private var things: [Thing] = []
    private var fileThings = [Largest](repeating: Largest(), count: 8)
    private var placeFiles = Largest()
    private var filePlaces = 0
    private var linked: [FileID: Linked] = [:]
    private var notOpened: [StorageCount.NotOpened] = [], asks: [String] = []

    var limits: Limits {
        var limits = Limits(place: placeFiles.limit)
        for index in fileThings.indices { limits.things[index] = fileThings[index].limit }
        return limits
    }

    static func fileRow(_ path: String, _ kind: StorageKind, _ size: Int64, isThing: Bool, shared: Int64 = 0) -> Row {
        var tally = Tally(files: 1, shared: shared)
        tally.sizes[kind] = size
        if isThing { tally.things[kind.rawValue] = 1 }
        return Row(path: path, isFolder: false, kind: kind, tally: tally)
    }

    /// Returns what is to be read next.
    mutating func add(_ found: Found, to job: StorageWalk.Job) -> [StorageWalk.Job] {
        add(found.tally, place: job.place, thing: job.thing)
        for (kind, row) in found.things { fileThings[kind.rawValue].add(row) }
        for row in found.places { placeFiles.add(row) }
        filePlaces += found.filePlaces
        if notOpened.count < 200 { notOpened += found.notOpened.prefix(200 - notOpened.count) }
        asks += found.notOpened.filter { $0.reason == .asks }.map(\.path)
        for (id, file) in found.linked { add(file, id) }
        return found.folders.map { folder in
            var place = job.place, thing = job.thing
            if folder.isPlace {
                places.append((folder.path, Tally()))
                place = places.count - 1
            }
            if let kind = folder.begins {
                things.append(Thing(path: folder.path, kind: kind, place: place, outer: thing))
                thing = things.count - 1
            }
            return StorageWalk.Job(path: folder.path, setting: folder.setting, place: place, thing: thing, lane: job.lane)
        }
    }

    private mutating func add(_ more: Tally, place: Int, thing: Int) {
        tally += more
        if place >= 0 { places[place].tally += more }
        add(more, toThing: thing)
    }

    private mutating func add(_ more: Tally, toThing thing: Int) {
        var thing = thing
        while thing >= 0 {
            things[thing].tally += more
            thing = things[thing].outer
        }
    }

    private mutating func add(_ file: Linked, _ id: FileID) {
        guard var known = linked[id] else { linked[id] = file; return }
        known.seen += 1
        // Two names without a row around them are two rows.
        if known.place != file.place || file.place < 0 { known.isInPlaces = true }
        if known.thing != file.thing || file.thing < 0 { known.isInThings = true }
        if file.path < known.path {
            known.folder = file.folder
            known.name = file.name
            known.kind = file.kind
            known.place = file.place
            known.thing = file.thing
        }
        linked[id] = known
    }

    /// What there is to show. On a copy, because files with several names are only added here.
    func count(root: String, disk: DiskRoom?) -> StorageCount {
        var sums = self
        // What macOS has on other volumes belongs to the rest of it.
        if let system = disk?.system, system > 0, let index = things.firstIndex(where: { $0.path == Disk.join(root, "System") }) {
            var more = Tally()
            more.sizes[.macOS] = system
            sums.add(more, place: things[index].place, thing: index)
        }
        for file in linked.values {
            // It stays when the row goes that doesn't have all of its names.
            let isElsewhere = file.seen < file.links, isThing = file.thing < 0 && file.size > 0
            let inPlace = Self.fileRow(file.path, file.kind, file.size, isThing: isThing, shared: isElsewhere || file.isInPlaces ? file.size : 0)
            let inThing = Self.fileRow(file.path, file.kind, file.size, isThing: isThing, shared: isElsewhere || file.isInThings ? file.size : 0)
            sums.tally += inPlace.tally
            if file.place >= 0 { sums.places[file.place].tally += inPlace.tally }
            sums.add(inThing.tally, toThing: file.thing)
            guard file.size > 0 else { continue }
            if file.thing < 0 { sums.fileThings[file.kind.rawValue].add(inThing) }
            if file.place < 0 {
                sums.placeFiles.add(inPlace)
                sums.filePlaces += 1
            }
        }
        for index in things.indices where sums.things[index].tally.sizes[things[index].kind] > 0 {
            var one = Tally()
            one.things[things[index].kind.rawValue] = 1
            sums.add(one, place: things[index].place, thing: index)
        }
        var count = sums.listed(root)
        count.disk = disk
        return count
    }

    private func listed(_ root: String) -> StorageCount {
        var count = StorageCount(root: root)
        count.tally = tally
        count.notOpened = notOpened
        count.asks = asks.sorted()

        let folders = places.filter { $0.tally.sizes.total > 0 }
        var rows = folders.map { Row(path: $0.path, isFolder: true, kind: nil, tally: $0.tally) }
        rows += placeFiles.rows.map { Row(path: $0.path, isFolder: false, kind: nil, tally: $0.tally) }
        rows.sort(by: Row.isLarger)
        count.places.kept = Array(rows.prefix(StorageCounter.kept))
        count.places.rest.count = folders.count + filePlaces - count.places.kept.count
        count.places.rest.sizes.values = count.places.kept.reduce(tally.sizes.values) { $0 &- $1.sizes.values }

        var byKind = fileThings.map(\.rows)
        for thing in things where thing.tally.sizes[thing.kind] > 0 {
            byKind[thing.kind.rawValue].append(Row(path: thing.path, isFolder: true, kind: thing.kind, tally: thing.tally))
        }
        for kind in StorageKind.counted {
            let kept = Array(byKind[kind.rawValue].sorted(by: Row.isLarger).prefix(StorageCounter.kept))
            count.things[kind.rawValue].kept = kept
            count.things[kind.rawValue].rest.count = Int(tally.things[kind.rawValue]) - kept.count
            count.things[kind.rawValue].rest.sizes[kind] = kept.reduce(tally.sizes[kind]) { $0 - $1.size }
        }
        return count
    }
}
