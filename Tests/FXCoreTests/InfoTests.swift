import Foundation
import ImageIO
import Synchronization
import Testing
import UniformTypeIdentifiers
@testable import FXCore

private func picture(_ path: String, width: Int, height: Int, orientation: Int = 1) throws {
    let context = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                         bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
    context.setFillColor(CGColor(red: 1, green: 0.5, blue: 0, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    let type = PathTools.name(of: path).hasSuffix("jpg") ? UTType.jpeg : .png
    let target = try #require(CGImageDestinationCreateWithURL(URL(filePath: path) as CFURL, type.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(target, context.makeImage()!, [kCGImagePropertyOrientation: orientation] as CFDictionary)
    #expect(CGImageDestinationFinalize(target))
}

@Suite struct ItemInfoTests {
    @Test func aFile() throws {
        let temp = try TempFolder(), path = temp.path + "/a.txt"
        try Data("hello".utf8).write(to: URL(filePath: path))
        chmod(path, 0o640)
        let info = try #require(ItemInfo.read(path))
        #expect(info.size == 5 && info.sizeOnDisk! >= 0 && info.folder == temp.path && info.linkTarget == nil)
        #expect(info.octal == "640" && info.symbols == "rw-r-----")
        #expect(info.owner == .init(name: NSUserName(), isMe: true) && info.obstacle == nil)
        #expect(info.rights.map(\.words) == ["Read and write", "Read only", "No access"])
        #expect(info.rights[0].who == "You" && info.rights[1].who == "Group \(info.group)")
        #expect(abs(info.created!.timeIntervalSinceNow) < 60 && !info.isLocked && !info.hasCustomRules && !info.isOnlyInICloud)
        chflags(path, UInt32(UF_IMMUTABLE))
        #expect(ItemInfo.read(path)?.isLocked == true)
        #expect(ItemInfo.read(temp.path + "/none") == nil)
    }

    @Test func foldersLinksAndOthers() throws {
        let temp = try TempFolder()
        try temp.folder("d")
        chmod(temp.path + "/d", 0o1755)
        try temp.link("l", to: "d")
        try temp.link("broken", to: "nowhere")
        let folder = try #require(ItemInfo.read(temp.path + "/d")), link = try #require(ItemInfo.read(temp.path + "/l"))
        #expect(folder.size == nil && folder.octal == "1755" && folder.rights.map(\.words) == ["Open and change", "Open", "Open"])
        #expect(link.linkTarget == "d" && link.resolvedTarget == PathTools.realPath(temp.path + "/d") && link.obstacle != nil)
        #expect(try #require(ItemInfo.read(temp.path + "/broken")).resolvedTarget == nil)
        let hosts = try #require(ItemInfo.read("/etc/hosts"))
        #expect(hosts.owner == .init(name: "root", isMe: false) && hosts.obstacle == "It belongs to root.")
        #expect(ItemInfo.read("/usr")?.isLockedBySystem == true && ItemInfo.read("/")?.folder == nil)
        #expect(Set((0..<8).map { ItemInfo.words($0, isFolder: false) }).count == 8)
        #expect(ItemInfo.words(0, isFolder: true) == "No access")
    }

    @Test func pictureSizes() throws {
        let temp = try TempFolder()
        try picture(temp.path + "/a.png", width: 30, height: 20)
        try picture(temp.path + "/turned.jpg", width: 30, height: 20, orientation: 6)
        try Data("no".utf8).write(to: URL(filePath: temp.path + "/bad.png"))
        #expect(try #require(ItemInfo.pictureSize(temp.path + "/a.png")) == (30, 20))
        #expect(try #require(ItemInfo.pictureSize(temp.path + "/turned.jpg")) == (20, 30))
        #expect(ItemInfo.pictureSize(temp.path + "/bad.png") == nil && ItemInfo.pictureSize(temp.path) == nil)
    }

    @Test func countingAFolder() async throws {
        let temp = try TempFolder()
        try temp.folder("d/sub/shut")
        try temp.file("d/a", bytes: 1000)
        try temp.file("d/sub/b", bytes: 500)
        try temp.file("d/.DS_Store", bytes: 10)
        link(temp.path + "/d/a", temp.path + "/d/again")
        try temp.link("d/out", to: "/usr")
        chmod(temp.path + "/d/sub/shut", 0)
        let found = try await FolderContents.measure(temp.path + "/d")
        #expect(found.size == 1510 + 4) // The link itself is as long as its text.
        #expect(found.items == 6 && found.folders == 2 && found.unreadable == 1)
        #expect(try await FolderContents.measure(temp.path + "/d/a").size == 1000)
        await #expect(throws: ListingError.self) { try await FolderContents.measure(temp.path + "/none") }
        let stopped = Task { try await FolderContents.measure("/") }
        stopped.cancel()
        await #expect(throws: CancellationError.self) { try await stopped.value }
    }

    @Test func checksums() async throws {
        let temp = try TempFolder(), path = temp.path + "/a"
        try Data("abc".utf8).write(to: URL(filePath: path))
        #expect(try await Checksum.sha256(path) == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        try temp.file("empty")
        #expect(try await Checksum.sha256(temp.path + "/empty") == "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
        try temp.file("big", bytes: 5_000_000)
        let last = Mutex(0.0)
        let big = try await Checksum.sha256(temp.path + "/big") { value in last.withLock { $0 = value } }
        #expect(try shell(["/usr/bin/shasum", "-a", "256", temp.path + "/big"]).output.hasPrefix(big) && last.withLock { $0 } == 1)
        await #expect(throws: Checksum.Failure.notAFile) { try await Checksum.sha256(temp.path) }
        mkfifo(temp.path + "/pipe", 0o600)
        await #expect(throws: Checksum.Failure.notAFile) { try await Checksum.sha256(temp.path + "/pipe") }
        let stopped = Task { try await Checksum.sha256(temp.path + "/big") }
        stopped.cancel()
        await #expect(throws: CancellationError.self) { try await stopped.value }
    }

    @Test func theLastCommit() throws {
        let temp = try TempFolder()
        try git(temp.path, "init", "-q")
        try temp.folder("src")
        try temp.file("src/a b.txt")
        try git(temp.path, "add", ".")
        try git(temp.path, "commit", "-qm", "First \u{1b}[31mline\n\nMore")
        try temp.file("other", bytes: 3)
        try git(temp.path, "add", ".")
        try git(temp.path, "commit", "-qm", "Second")
        let first = try #require(LastCommit.of("src/a b.txt", in: temp.path))
        #expect(first.author == "T" && first.subject == "First \u{FFFD}[31mline" && first.id.count == 40 && abs(first.date.timeIntervalSinceNow) < 60)
        #expect(LastCommit.of("src", in: temp.path) == first && LastCommit.of("", in: temp.path)?.subject == "Second")
        #expect(LastCommit.of("new", in: temp.path) == nil && LastCommit.of(":(top)other", in: temp.path) == nil)
    }
}

@Suite struct ThumbnailTests {
    @Test func madeOnceAndMadeAgainAfterAChange() async throws {
        let temp = try TempFolder(), path = temp.path + "/a.png", thumbnails = Thumbnails()
        try picture(path, width: 400, height: 200)
        let image = try #require(try await thumbnails.image(for: path, side: 100))
        #expect(image.width == 100 && image.height == 50)
        _ = try await thumbnails.image(for: path, side: 100)
        #expect(thumbnails.made.withLock { $0 } == 1)
        // Never larger than the picture.
        #expect(try await thumbnails.image(for: path, side: 1000)?.width == 400)
        try picture(path, width: 100, height: 200)
        #expect(try await thumbnails.image(for: path, side: 100)?.height == 100)
        #expect(thumbnails.made.withLock { $0 } == 3)
    }

    @Test func turnedPicturesStandUpright() async throws {
        let temp = try TempFolder()
        try picture(temp.path + "/a.jpg", width: 200, height: 100, orientation: 6)
        let image = try #require(try await Thumbnails().image(for: temp.path + "/a.jpg", side: 100))
        #expect(image.width == 50 && image.height == 100)
    }

    @Test func nothingForWhatHasNone() async throws {
        let temp = try TempFolder(), thumbnails = Thumbnails()
        try Data("no".utf8).write(to: URL(filePath: temp.path + "/bad.png"))
        try temp.folder("folder.png")
        mkfifo(temp.path + "/pipe.png", 0o600)
        for name in ["bad.png", "folder.png", "pipe.png", "none.png", "a.txt"] { #expect(try await thumbnails.image(for: temp.path + "/" + name, side: 64) == nil) }
        #expect(!Thumbnails.canShow("a.ts") && !Thumbnails.canShow("a.swift") && Thumbnails.canShow("a.PDF") && Thumbnails.canShow("a.heic") && Thumbnails.canShow("a.mov"))
        // A tiny file that says it is enormous.
        var head = Data([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 0, 0, 0, 13]), body = Data("IHDR".utf8)
        for number in [60000, 60000] as [UInt32] { withUnsafeBytes(of: number.bigEndian) { body.append(contentsOf: $0) } }
        body.append(contentsOf: [8, 2, 0, 0, 0])
        var crc: UInt32 = .max
        for byte in body { crc ^= UInt32(byte); for _ in 0..<8 { crc = crc & 1 != 0 ? (crc >> 1) ^ 0xedb8_8320 : crc >> 1 } }
        head += body
        withUnsafeBytes(of: (~crc).bigEndian) { head.append(contentsOf: $0) }
        try head.write(to: URL(filePath: temp.path + "/bomb.png"))
        #expect(try await thumbnails.image(for: temp.path + "/bomb.png", side: 64) == nil)
    }

    @Test func memoryHasALimit() async throws {
        let temp = try TempFolder(), thumbnails = Thumbnails(limit: 200_000)
        for number in 0..<12 {
            try picture(temp.path + "/\(number).png", width: 100, height: 100)
            _ = try await thumbnails.image(for: temp.path + "/\(number).png", side: 100)
            #expect(thumbnails.cost <= 200_000)
        }
        #expect(thumbnails.count > 0 && thumbnails.count < 12)
        // The newest is still there.
        _ = try await thumbnails.image(for: temp.path + "/11.png", side: 100)
        #expect(thumbnails.made.withLock { $0 } == 12)
        thumbnails.forgetAll()
        #expect(thumbnails.cost == 0)
    }

    @Test func whatNobodyWaitsForIsNotMade() async throws {
        let temp = try TempFolder(), thumbnails = Thumbnails(atOnce: 1)
        for number in 0..<40 { try picture(temp.path + "/\(number).png", width: 1500, height: 1500) }
        let path = temp.path
        let tasks = (0..<40).map { number in Task { try await thumbnails.image(for: path + "/\(number).png", side: 200) } }
        tasks.dropFirst().forEach { $0.cancel() }
        for task in tasks.dropFirst() { await #expect(throws: CancellationError.self) { try await task.value } }
        _ = try await tasks[0].value
        #expect(thumbnails.made.withLock { $0 } < 10)
    }

    @Test func aPDF() async throws {
        let temp = try TempFolder(), path = temp.path + "/a.pdf"
        var box = CGRect(x: 0, y: 0, width: 200, height: 100)
        let context = try #require(CGContext(URL(filePath: path) as CFURL, mediaBox: &box, nil))
        context.beginPDFPage(nil)
        context.fill(CGRect(x: 10, y: 10, width: 50, height: 50))
        context.endPDFPage()
        context.closePDF()
        let image = try #require(try await Thumbnails().image(for: path, side: 100))
        #expect(max(image.width, image.height) <= 100)
    }

    @Test func nothingIsFetchedAndTheThreadIsAsBefore() {
        let type = IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES, before = getiopolicy_np(type, IOPOL_SCOPE_THREAD)
        #expect(Disk.withoutDownloads { getiopolicy_np(type, IOPOL_SCOPE_THREAD) } == IOPOL_MATERIALIZE_DATALESS_FILES_OFF)
        #expect(getiopolicy_np(type, IOPOL_SCOPE_THREAD) == before)
    }
}

struct RightsTests {
    private func info(_ mode: mode_t, folder: Bool = false) throws -> ItemInfo {
        let temp = try TempFolder(), path = temp.path + "/a"
        if folder { try temp.folder("a") } else { try Data().write(to: URL(filePath: path)) }
        chmod(path, mode)
        defer { chmod(path, 0o755) }
        return try #require(ItemInfo.read(path))
    }

    @Test func files() throws {
        let plain = try info(0o644)
        #expect(plain.level(0) == 6 && plain.level(1) == 4 && !plain.canRun)
        #expect(plain.choices(0).map(\.words) == ["Read and write", "Read only"] && plain.choices(2).map(\.words) == ["Read and write", "Read only", "No access"])
        #expect(plain.mode(giving: 1, 0) == 0o604 && plain.mode(giving: 2, 6) == 0o646 && plain.mode(running: true) == 0o755)
        let program = try info(0o755)
        #expect(program.canRun && program.mode(running: false) == 0o644)
        #expect(program.mode(giving: 0, 4) == 0o555 && program.mode(giving: 2, 0) == 0o750)
        // Odd ones are shown as they are.
        #expect(try info(0o622).choices(1).map(\.level) == [6, 4, 0, 2])
    }

    @Test func folders() throws {
        let folder = try info(0o750, folder: true)
        #expect(!folder.canRun && folder.level(0) == 7 && folder.level(1) == 5 && folder.level(2) == 0)
        #expect(folder.mode(giving: 2, 5) == 0o755 && folder.mode(giving: 1, 0) == 0o700)
    }
}
