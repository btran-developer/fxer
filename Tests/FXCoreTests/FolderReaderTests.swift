import Foundation
import Synchronization
import Testing
@testable import FXCore

@Suite struct FolderReaderTests {
    private func read(_ path: String) throws -> [String: FileItem] {
        Dictionary(uniqueKeysWithValues: try FolderReader.read(path).map { ($0.name, $0) })
    }

    @Test func filesAndFolders() throws {
        let temp = try TempFolder()
        try temp.file("a.png", bytes: 1234)
        try temp.folder("src")
        let items = try read(temp.path)
        #expect(items.count == 2)
        #expect(items["a.png"]?.size == 1234)
        #expect(items["a.png"]?.isFolder == false)
        #expect(items["src"]?.isFolder == true)
        #expect(items["src"]?.size == nil)
        #expect(items["src"]?.kind == "Folder")
        #expect(abs(items["a.png"]!.modified.timeIntervalSinceNow) < 60)
    }

    @Test func hiddenByNameAndByFlag() throws {
        let temp = try TempFolder()
        try temp.file(".env")
        try temp.file("flagged")
        try temp.file("plain")
        chflags(temp.path + "/flagged", UInt32(UF_HIDDEN))
        let items = try read(temp.path)
        #expect(items[".env"]?.isHidden == true)
        #expect(items["flagged"]?.isHidden == true)
        #expect(items["plain"]?.isHidden == false)
    }

    @Test func links() throws {
        let temp = try TempFolder()
        try temp.folder("real")
        try temp.file("data.txt", bytes: 7)
        try temp.link("toFolder", to: "real")
        try temp.link("toFile", to: "data.txt")
        try temp.link("broken", to: "gone/away")
        try temp.link("loop", to: "loop")
        let items = try read(temp.path)
        #expect(items["toFolder"]?.isFolder == true)
        #expect(items["toFolder"]?.link == .valid(target: "real"))
        #expect(items["toFile"]?.isFolder == false)
        #expect(items["toFile"]?.size == 7)
        #expect(items["broken"]?.link == .broken(target: "gone/away"))
        #expect(items["broken"]?.kind == "Broken link")
        #expect(items["loop"]?.isBrokenLink == true)
    }

    @Test func packagesAreFiles() throws {
        let temp = try TempFolder()
        try temp.folder("Demo.app/Contents")
        try temp.folder("v1.2")
        try temp.link("Linked.app", to: "Demo.app")
        let items = try read(temp.path)
        #expect(items["Demo.app"]?.isPackage == true)
        #expect(items["Demo.app"]?.isFolder == false)
        #expect(items["Linked.app"]?.isFolder == false)
        #expect(items["v1.2"]?.isFolder == true)
    }

    @Test func problemFoldersSayWhy() throws {
        let temp = try TempFolder()
        try temp.folder("locked")
        try temp.file("file")
        chmod(temp.path + "/locked", 0)
        #expect(throws: ListingError.noPermission(byPrivacySettings: false)) { try FolderReader.read(temp.path + "/locked") }
        #expect(throws: ListingError.notFound) { try FolderReader.read(temp.path + "/nope") }
        #expect(throws: ListingError.notAFolder) { try FolderReader.read(temp.path + "/file") }
    }

    @Test func linkedFolderKeepsTheTypedPath() throws {
        let temp = try TempFolder()
        try temp.folder("real")
        try temp.file("real/x")
        try temp.link("alias", to: "real")
        #expect(try read(temp.path + "/alias")["x"]?.path == temp.path + "/alias/x")
    }

    @Test func emptyFolder() throws {
        let temp = try TempFolder()
        #expect(try FolderReader.read(temp.path).isEmpty)
    }

    @Test func cancelledLoadThrows() async throws {
        let temp = try TempFolder()
        for i in 0..<500 { try temp.file("f\(i)") }
        let path = temp.path
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await FolderReader.load(path, order: ItemOrder())
        }
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(throws: CancellationError.self) { try FolderReader.read(path, isCancelled: { true }) }
    }

    @Test func typeScriptIsNotVideo() {
        #expect(FileKind.describeFile(extension: "ts", isExecutable: false) == "TypeScript source")
        #expect(FileKind.describeFile(extension: "zzqq", isExecutable: false) == "ZZQQ file")
        #expect(FileKind.describeFile(extension: "", isExecutable: true) == "Unix executable")
    }

    @Test func extensions() {
        #expect(FileKind.fileExtension(of: "a.TAR.GZ") == "gz")
        #expect(FileKind.fileExtension(of: ".gitignore") == "")
        #expect(FileKind.fileExtension(of: "Makefile") == "")
        #expect(FileKind.fileExtension(of: "odd.") == "")
    }

    @Test func watcherReportsChangesHereButNotDeepBelow() async throws {
        let temp = try TempFolder()
        try temp.folder("one/two/three")
        let hits = Mutex(0)
        let watcher = FolderWatcher(path: temp.path, latency: 0.05) { _ in hits.withLock { $0 += 1 } }
        // Let the stream start and any events from the setup above drain.
        try await Task.sleep(for: .seconds(1))
        hits.withLock { $0 = 0 }
        try temp.file("one/two/three/deep")
        try await Task.sleep(for: .seconds(1))
        #expect(hits.withLock { $0 } == 0)
        try temp.file("here")
        for _ in 0..<50 where hits.withLock({ $0 }) == 0 { try await Task.sleep(for: .milliseconds(100)) }
        #expect(hits.withLock { $0 } > 0)
        withExtendedLifetime(watcher) {}
    }

    @Test func whatHappensBeforeTheWatchingBeginsIsNotMissed() async throws {
        let temp = try TempFolder(), file = temp.path + "/old", new = temp.path + "/new"
        try temp.file("old")
        try await Task.sleep(for: .milliseconds(20))
        // A new name, and one that only has other contents, which the folder's date doesn't show.
        for change in [{ _ = FileManager.default.createFile(atPath: new, contents: nil) },
                       { try? Data("other".utf8).write(to: URL(filePath: file)); Thread.sleep(forTimeInterval: 0.3) }] as [@Sendable () -> Void] {
            let hits = Mutex(0)
            let watcher = FolderWatcher(path: temp.path, latency: 0.05, starting: change) { _ in hits.withLock { $0 += 1 } }
            for _ in 0..<100 where hits.withLock({ $0 }) == 0 { try await Task.sleep(for: .milliseconds(50)) }
            #expect(hits.withLock { $0 } > 0)
            withExtendedLifetime(watcher) {}
        }
    }

    @Test func aFolderThatIsGoneBeforeTheWatchingBeginsIsToldOnce() async throws {
        let temp = try TempFolder(), root = temp.path
        try temp.folder("deleted")
        try temp.folder("renamed")
        // The last one was never there, and must not be told again and again.
        let changes: [@Sendable () -> Void] = [{ _ = rmdir(root + "/deleted") }, { _ = rename(root + "/renamed", root + "/other") }, {}]
        for (name, change) in zip(["deleted", "renamed", "never"], changes) {
            let hits = Mutex(0)
            let watcher = FolderWatcher(path: root + "/" + name, latency: 0.05, starting: change) { _ in hits.withLock { $0 += 1 } }
            for _ in 0..<100 where hits.withLock({ $0 }) == 0 { try await Task.sleep(for: .milliseconds(50)) }
            try await Task.sleep(for: .milliseconds(500))
            #expect(hits.withLock { $0 } == 1, "\(name)")
            withExtendedLifetime(watcher) {}
        }
    }
}
