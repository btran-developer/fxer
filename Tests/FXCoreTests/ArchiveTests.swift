import Foundation
import Testing
@testable import FXCore

/// Writes tar files by hand, also those that no honest program makes.
struct TarMaker {
    private var data = Data()

    mutating func add(_ name: String, _ text: String = "", type: Character = "0", link: String = "", mode: Int = 0o644) {
        var head = [UInt8](repeating: 0, count: 512)
        func put(_ text: String, at: Int, limit: Int) { for (index, byte) in text.utf8.prefix(limit).enumerated() { head[at + index] = byte } }
        func octal(_ number: Int, _ width: Int) -> String { let text = String(number, radix: 8); return String(repeating: "0", count: width - text.count) + text }
        put(name, at: 0, limit: 100)
        put(octal(mode, 7), at: 100, limit: 7)
        put(octal(0, 7), at: 108, limit: 7)
        put(octal(0, 7), at: 116, limit: 7)
        put(octal(text.utf8.count, 11), at: 124, limit: 11)
        put(octal(1_700_000_000, 11), at: 136, limit: 11)
        put(String(type), at: 156, limit: 1)
        put(link, at: 157, limit: 100)
        put("ustar", at: 257, limit: 5)
        put("00", at: 263, limit: 2)
        put("        ", at: 148, limit: 8)
        put(octal(head.reduce(0) { $0 + Int($1) }, 6) + "\0 ", at: 148, limit: 8)
        data += head
        data += Data(text.utf8) + Data(count: (512 - text.utf8.count % 512) % 512)
    }

    func write(to path: String) throws { try (data + Data(count: 1024)).write(to: URL(filePath: path)) }
}

private final class Bench {
    let temp: TempFolder
    let ops: FileOperations
    /// Where archives are opened. Nothing outside it may ever change.
    var here: String { temp.path + "/here" }

    init() throws {
        temp = try TempFolder()
        for name in ["here", "bin"] { try temp.folder(name) }
        let bin = temp.path + "/bin"
        ops = FileOperations(trash: FolderTrash { _ in bin })
    }

    func write(_ path: String, _ text: String, mode: mode_t = 0o644) throws {
        let full = temp.path + "/" + path
        try FileManager.default.createDirectory(atPath: PathTools.parent(of: full)!, withIntermediateDirectories: true)
        try Data(text.utf8).write(to: URL(filePath: full))
        chmod(full, mode)
    }

    func read(_ path: String) -> String? { try? String(contentsOfFile: temp.path + "/" + path, encoding: .utf8) }

    /// `path=contents`, `path/` or `path->target`.
    func list(_ folder: String = "here") -> [String] {
        let root = temp.path + "/" + folder
        return (FileManager.default.subpaths(atPath: root) ?? []).sorted().map { name in
            let path = root + "/" + name
            guard let stamp = Stamp(path) else { return name + "?" }
            if stamp.isFolder { return name + "/" }
            if stamp.type == S_IFLNK { return name + "->" + ((try? TreeCopy.linkTarget(path)) ?? "?") }
            return name + "=" + ((try? String(contentsOfFile: path, encoding: .utf8)) ?? "(\(stamp.size))")
        }
    }

    func extract(_ name: String, control: OperationControl = OperationControl()) -> FileOperations.Outcome {
        ops.perform(.extract([here + "/" + name]), control: control)
    }

    func tar(_ name: String, _ fill: (inout TarMaker) -> Void) throws {
        var maker = TarMaker()
        fill(&maker)
        try maker.write(to: here + "/" + name)
    }

    /// With the archive as the only thing in `here`, so that anything else was left behind.
    func expectRefused(_ name: String, _ error: (String) -> OperationError, sourceLocation: SourceLocation = #_sourceLocation) {
        let outcome = extract(name)
        #expect(outcome.failures.map(\.error) == [error(name)], sourceLocation: sourceLocation)
        #expect(outcome.record.isEmpty, sourceLocation: sourceLocation)
        #expect((try? Disk.children(of: here)) == [name], "something was left behind", sourceLocation: sourceLocation)
    }
}

@Suite struct CompressTests {
    @Test func oneFolderThereAndBack() throws {
        let bench = try Bench()
        try bench.write("here/site/é ü.txt", "one")
        try bench.write("here/site/run.sh", "two", mode: 0o755)
        try bench.write("here/site/[a]*?.txt", "three", mode: 0o444)
        try bench.write("here/site/sub/.DS_Store", "x")
        try bench.write("here/site/.env", "hidden")
        try bench.temp.link("here/site/sub/link", to: "../run.sh")
        try bench.temp.link("here/site/out", to: "/etc/hosts")
        try bench.temp.folder("here/site/empty")
        let outcome = bench.ops.perform(.compress([bench.here + "/site"]))
        #expect(outcome.failures.isEmpty)
        #expect(outcome.results == [bench.here + "/site.zip"])
        #expect(outcome.record.name == "Compression of “site”")

        // Another program reads it too, and Mac-only parts are not in it.
        let names = try shell(["/usr/bin/zipinfo", "-1", bench.here + "/site.zip"]).output
        #expect(names.contains("site/sub/link") && names.contains("site/empty/"))
        #expect(!names.contains("DS_Store") && !names.contains("__MACOSX") && !names.contains("._") && !names.contains("./"))
        #expect(try shell(["/usr/bin/unzip", "-tq", bench.here + "/site.zip"]).status == 0)
        // Bit 11 says that a name is UTF-8. Without it Windows shows other letters.
        let data = try Data(contentsOf: URL(filePath: bench.here + "/site.zip"))
        let place = try #require(data.range(of: Data("site/é ü.txt".utf8)) ?? data.range(of: Data("site/é ü.txt".decomposedStringWithCanonicalMapping.utf8)))
        #expect(data[place.lowerBound - 30 + 7] & 0x08 != 0)

        try bench.temp.folder("here/there")
        let back = bench.ops.perform(.extract([bench.here + "/site.zip"], to: bench.here + "/there"))
        #expect(back.failures.isEmpty)
        #expect(bench.list("here/there/site") == [".env=hidden", "[a]*?.txt=three", "empty/", "run.sh=two", "sub/", "sub/link->../run.sh", "é ü.txt=one"])
        #expect(Stamp.mode(bench.here + "/there/site/run.sh") == 0o755)
        #expect(Stamp.mode(bench.here + "/there/site/[a]*?.txt") == 0o444)
        #expect(back.leftOut.count == 1 && back.leftOut[0].contains("site/out"))
    }

    @Test func namesForSeveralAndWhenTaken() throws {
        let bench = try Bench()
        try bench.write("here/-rf", "1")
        try bench.write("here/@b", "2")
        try bench.write("here/sub/deep/c.txt", "3")
        let both = [bench.here + "/-rf", bench.here + "/@b"]
        #expect(bench.ops.perform(.compress(both)).results == [bench.here + "/Archive.zip"])
        #expect(bench.ops.perform(.compress(both)).results == [bench.here + "/Archive 2.zip"])
        #expect(try shell(["/usr/bin/zipinfo", "-1", bench.here + "/Archive.zip"]).output == "-rf\n@b\n")
        // From several folders: with the way to them, beside the folder they share. What is in a chosen folder isn't taken twice.
        let mixed = bench.ops.perform(.compress([bench.here + "/@b", bench.here + "/sub/deep", bench.here + "/sub/deep/c.txt"]))
        #expect(mixed.results == [bench.here + "/Archive 3.zip"])
        #expect(try shell(["/usr/bin/zipinfo", "-1", bench.here + "/Archive 3.zip"]).output == "@b\nsub/deep/\nsub/deep/c.txt\n")
        #expect(bench.ops.perform(.compress([bench.here + "/sub/deep/c.txt"])).results == [bench.here + "/sub/deep/c.txt.zip"])
    }

    @Test func undoAndRedo() throws {
        let bench = try Bench()
        try bench.write("here/a.txt", "1")
        let outcome = bench.ops.perform(.compress([bench.here + "/a.txt"]))
        let undone = bench.ops.revert(outcome.record)
        #expect(undone.failure == nil && bench.list() == ["a.txt=1"])
        #expect(bench.ops.revert(undone.reverted).failure == nil)
        #expect(Disk.exists(bench.here + "/a.txt.zip"))
    }

    @Test func whatCannotBeReadStopsItBeforeItStarts() throws {
        let bench = try Bench()
        try bench.write("here/d/a", "1", mode: 0)
        #expect(bench.ops.perform(.compress([bench.here + "/d"])).failures.map(\.error) == [.unreadable("a")])
        #expect(try Disk.children(of: bench.here) == ["d"])
        try bench.temp.folder("here/p")
        mkfifo(bench.here + "/p/pipe", 0o600)
        #expect(bench.ops.perform(.compress([bench.here + "/p"])).failures.map(\.error) == [.unsupported("pipe")])
        #expect(bench.ops.perform(.compress([bench.here + "/gone"])).failures.map(\.error) == [.vanished("gone")])
        #expect(try Disk.children(of: bench.here) == ["d", "p"])
    }

    @Test func progressAndCancel() throws {
        let bench = try Bench()
        // Random, so that it takes a while.
        _ = try shell(["/bin/dd", "if=/dev/urandom", "of=" + bench.here + "/big", "bs=1m", "count=400"])
        let control = OperationControl(), size = Int64(400 << 20)
        let watcher = Thread {
            while control.progress.done == 0 || control.progress.done == size { usleep(5000) }
            #expect(control.progress.total == size)
            control.cancel()
        }
        watcher.start()
        let outcome = bench.ops.perform(.compress([bench.here + "/big"]), control: control)
        #expect(outcome.wasCancelled && outcome.record.isEmpty)
        #expect(try Disk.children(of: bench.here) == ["big"])
        #expect(control.progress.done > 0 && control.progress.done < size)
    }
}

@Suite struct ExtractTests {
    @Test(arguments: [("t.tar", "-cf"), ("t.tar.gz", "-czf"), ("t.tgz", "-czf"), ("t.tar.bz2", "-cjf"), ("t.tar.xz", "-cJf")])
    func everyKindOfTar(_ name: String, _ option: String) throws {
        let bench = try Bench()
        try bench.write("made/a.txt", "one")
        try bench.write("made/b/c.txt", "two", mode: 0o755)
        _ = try shell(["/usr/bin/tar", option, bench.here + "/" + name, "-C", bench.temp.path + "/made", "a.txt", "b"])
        let outcome = bench.extract(name)
        #expect(outcome.failures.isEmpty)
        // More than one thing: into a folder with the archive's name.
        #expect(outcome.results == [bench.here + "/t"])
        #expect(bench.list("here/t") == ["a.txt=one", "b/", "b/c.txt=two"])
        #expect(Stamp.mode(bench.here + "/t/b/c.txt") == 0o755)
        #expect(bench.extract(name).results == [bench.here + "/t 2"])
        #expect(bench.ops.revert(outcome.record).failure == nil && !Disk.exists(bench.here + "/t"))
    }

    @Test(arguments: [("notes.txt.gz", "/usr/bin/gzip", ["-c"]), ("notes.txt.bz2", "/usr/bin/bzip2", ["-c"]), ("notes.txt.xz", "/usr/bin/compression_tool", ["-encode", "-a", "lzma"])])
    func singleFiles(_ name: String, _ tool: String, _ arguments: [String]) throws {
        let bench = try Bench()
        try bench.write("notes.txt", String(repeating: "hello ", count: 1000))
        let output = open(bench.here + "/" + name, O_CREAT | O_WRONLY, 0o644), input = open(bench.temp.path + "/notes.txt", O_RDONLY)
        #expect(try ToolRun.run(tool, arguments, input: input, output: output, control: OperationControl()).status == 0)
        close(output)
        close(input)
        #expect(bench.extract(name).results == [bench.here + "/notes.txt"])
        #expect(bench.read("here/notes.txt")?.count == 6000)
        #expect(bench.extract(name).results == [bench.here + "/notes 2.txt"])
    }

    @Test func oneThingKeepsItsName() throws {
        let bench = try Bench()
        try bench.tar("v1.2.3.tar") { $0.add("project/", type: "5", mode: 0o755); $0.add("project/a", "1") }
        try bench.write("here/project", "mine")
        #expect(bench.extract("v1.2.3.tar").results == [bench.here + "/project 2"])
        #expect(bench.read("here/project") == "mine" && bench.read("here/project 2/a") == "1")
    }

    @Test func macZipsHaveNoLeftovers() throws {
        let bench = try Bench()
        try bench.write("folder/a.txt", "1")
        setxattr(bench.temp.path + "/folder/a.txt", "com.apple.metadata:_kMDItemUserTags", "tag", 3, 0, 0)
        _ = try shell(["/usr/bin/ditto", "-c", "-k", "--sequesterRsrc", "--keepParent", bench.temp.path + "/folder", bench.here + "/f.zip"])
        #expect(bench.extract("f.zip").results == [bench.here + "/folder"])
        #expect(bench.list("here/folder") == ["a.txt=1"])
        #expect(getxattr(bench.here + "/folder/a.txt", "com.apple.metadata:_kMDItemUserTags", nil, 0, 0, 0) == 3)
    }

    /// Whatever is tried, the archive stays alone and the neighbours stay as they were.
    @Test func nothingLandsOutside() throws {
        func bench(_ name: String, _ fill: (inout TarMaker, String) -> Void) throws -> Bench {
            let bench = try Bench()
            try bench.write("victim", "safe")
            let path = bench.temp.path
            try bench.tar(name) { fill(&$0, path) }
            return bench
        }
        func isSafe(_ bench: Bench, _ comment: Comment, sourceLocation: SourceLocation = #_sourceLocation) {
            #expect(bench.read("victim") == "safe", comment, sourceLocation: sourceLocation)
            #expect((try? Disk.children(of: bench.temp.path)) == ["bin", "here", "victim"], comment, sourceLocation: sourceLocation)
        }
        for name in ["../evil", "a/../../evil", ".."] {
            let bench = try bench("x.tar") { tar, _ in tar.add("ok", "1"); tar.add(name, "x") }
            bench.expectRefused("x.tar", OperationError.unsafeArchive)
            isSafe(bench, "\(name)")
        }
        // An absolute path loses its beginning and ends up inside, as with every other tool.
        var there = try bench("abs.tar") { tar, path in tar.add("/victim", "x") }
        #expect(there.extract("abs.tar").results == [there.here + "/victim"])
        isSafe(there, "absolute")
        // Through a link, also when capitals differ.
        for second in ["out/evil", "OUT/evil"] {
            there = try bench("x.tar") { tar, _ in tar.add("out", type: "2", link: "../.."); tar.add(second, "x") }
            there.expectRefused("x.tar", OperationError.unsafeArchive)
            isSafe(there, "link")
        }
        // Hard links to something else.
        for link in ["../../victim", "s"] {
            there = try bench("x.tar") { tar, _ in tar.add("s", type: "2", link: "../../victim"); tar.add("h", type: "1", link: link); tar.add("h", "x") }
            _ = there.extract("x.tar")
            isSafe(there, "hard link")
        }
    }

    @Test func linksThatLeadOutStayOut() throws {
        let bench = try Bench()
        try bench.tar("x.tar") {
            $0.add("top/", type: "5", mode: 0o755)
            $0.add("top/a", "1")
            $0.add("top/good", type: "2", link: "a")
            $0.add("top/sub/up", type: "2", link: "../a")
            $0.add("top/broken", type: "2", link: "nothing")
            $0.add("top/abs", type: "2", link: "/etc/hosts")
            $0.add("top/beside", type: "2", link: "../x.tar")
            // Reads as if it stayed inside, but `here` is the folder itself.
            $0.add("top/here", type: "2", link: ".")
            $0.add("top/sly", type: "2", link: "here/here/../../x.tar")
            $0.add("top/loop", type: "2", link: "loop")
            $0.add("top/pipe", type: "6")
        }
        let outcome = bench.extract("x.tar")
        #expect(outcome.failures.isEmpty)
        #expect(bench.list("here/top") == ["a=1", "broken->nothing", "good->a", "here->.", "sub/", "sub/up->../a"])
        #expect(outcome.leftOut.count == 5)
    }

    @Test func hardLinksInsideAreFine() throws {
        let bench = try Bench()
        try bench.tar("x.tar") { $0.add("d/a", "1"); $0.add("d/b", type: "1", link: "d/a") }
        #expect(bench.extract("x.tar").failures.isEmpty)
        #expect(bench.list("here/d") == ["a=1", "b=1"])
    }

    @Test func namesThatAreOneHere() throws {
        var bench = try Bench()
        try bench.tar("x.tar") { $0.add("README", "1"); $0.add("readme", "2") }
        bench.expectRefused("x.tar") { .sameNames($0, "readme") }
        bench = try Bench()
        try bench.tar("x.tar") { $0.add("Src/a", "1"); $0.add("src/b", "2") }
        bench.expectRefused("x.tar") { .sameNames($0, "src") }
        bench = try Bench()
        try bench.tar("x.tar") { $0.add("\u{e9}", "1"); $0.add("e\u{301}", "2") }
        #expect(bench.extract("x.tar").failures.count == 1)
        // The very same name twice is how tar replaces a file. The last one counts.
        bench = try Bench()
        try bench.tar("x.tar") { $0.add("./a", "1"); $0.add("a", "2") }
        #expect(bench.extract("x.tar").failures.isEmpty && bench.read("here/a") == "2")
    }

    @Test func rightsAreTamed() throws {
        let bench = try Bench()
        try bench.tar("x.tar") {
            $0.add("d/", type: "5", mode: 0o000)
            $0.add("d/su", "1", mode: 0o6755)
            $0.add("d/shut/", type: "5", mode: 0o1000)
            $0.add("d/shut/x", "2", mode: 0o400)
        }
        let outcome = bench.extract("x.tar")
        #expect(outcome.failures.isEmpty)
        #expect(Stamp.mode(bench.here + "/d/su") == 0o755)
        #expect(Stamp.mode(bench.here + "/d/shut")! & 0o7700 == 0o700)
        #expect(Stamp.mode(bench.here + "/d/shut/x") == 0o400)
        #expect(bench.ops.revert(outcome.record).failure == nil)
    }

    @Test func theMarkOfADownloadIsPassedOn() throws {
        let bench = try Bench(), mark = "0083;5f000000;Browser;"
        try bench.tar("x.tar") { $0.add("d/tool", "1", mode: 0o555); $0.add("d/l", type: "2", link: "tool") }
        setxattr(bench.here + "/x.tar", Extraction.quarantine, mark, mark.utf8.count, 0, 0)
        #expect(bench.extract("x.tar").failures.isEmpty)
        for path in ["d", "d/tool", "d/l"] {
            #expect(Disk.attribute(Extraction.quarantine, of: bench.here + "/" + path).map { String(decoding: $0.value, as: UTF8.self) } == mark, "\(path)")
        }
        #expect(Stamp.mode(bench.here + "/d/tool") == 0o555)
        _ = try shell(["/usr/bin/xattr", "-d", Extraction.quarantine, bench.here + "/x.tar"])
        _ = bench.extract("x.tar")
        #expect(Disk.attribute(Extraction.quarantine, of: bench.here + "/d 2/tool") == nil)
    }

    @Test func passwordsDamageAndOtherThings() throws {
        var bench = try Bench()
        try bench.write("secret", "1")
        _ = try shell(["/usr/bin/zip", "-qj", "-P", "pw", bench.here + "/x.zip", bench.temp.path + "/secret"])
        bench.expectRefused("x.zip", OperationError.needsPassword)

        bench = try Bench()
        _ = try shell(["/bin/dd", "if=/dev/urandom", "of=" + bench.temp.path + "/noise", "bs=1k", "count=300"])
        _ = try shell(["/usr/bin/tar", "-czf", bench.temp.path + "/x.tgz", "-C", bench.temp.path, "noise"])
        try Data(contentsOf: URL(filePath: bench.temp.path + "/x.tgz")).prefix(100_000).write(to: URL(filePath: bench.here + "/x.tgz"))
        bench.expectRefused("x.tgz", OperationError.damagedArchive)

        bench = try Bench()
        _ = try shell(["/usr/bin/zip", "-qj", bench.temp.path + "/x.zip", bench.temp.path + "/bin"])
        try Data([0x50, 0x4b, 3, 4] + [UInt8](repeating: 7, count: 500)).write(to: URL(filePath: bench.here + "/x.zip"))
        bench.expectRefused("x.zip", OperationError.damagedArchive)

        for text in ["", "hello", "Rar!\u{1a}"] {
            bench = try Bench()
            try bench.write("here/x.zip", text)
            bench.expectRefused("x.zip", OperationError.notAnArchive)
        }
        bench = try Bench()
        try bench.tar("x.tar") { _ in }
        #expect(bench.extract("x.tar").failures.count == 1)
        #expect(try Disk.children(of: bench.here) == ["x.tar"])
        mkfifo(bench.here + "/pipe.zip", 0o600)
        #expect(bench.extract("pipe.zip").failures.map(\.error) == [.notAnArchive("pipe.zip")])
        try bench.temp.folder("here/folder.zip")
        #expect(bench.extract("folder.zip").failures.count == 1)
    }

    /// The tool knows a kind of archive that is only a text, and may take files of this Mac into what it makes.
    @Test func aListOfFilesIsNoArchive() throws {
        var bench = try Bench()
        try bench.write("private", "secret")
        let text = "#mtree\n./stolen type=file mode=0644 size=6 contents=\(bench.temp.path)/private\n"
        try bench.write("here/x.zip", text)
        bench.expectRefused("x.zip", OperationError.notAnArchive)
        // Packed, it is unpacked as the text it is.
        bench = try Bench()
        try bench.write("x", text)
        _ = try shell(["/bin/sh", "-c", "/usr/bin/gzip -c \"$1\" > \"$2\"", "sh", bench.temp.path + "/x", bench.here + "/x.tar.gz"])
        #expect(bench.extract("x.tar.gz").results == [bench.here + "/x"])
        #expect(bench.read("here/x") == text)
    }

    @Test func moreThanTheDiskCanHold() throws {
        let bench = try Bench()
        // Two hundred megabytes of nothing, in a small file.
        _ = try shell(["/usr/sbin/mkfile", "200m", bench.temp.path + "/zeros"])
        _ = try shell(["/usr/bin/zip", "-qj", bench.here + "/x.zip", bench.temp.path + "/zeros"])
        #expect(throws: OperationError.tooLarge("x.zip")) {
            _ = try Extraction(of: bench.here + "/x.zip", in: bench.here, control: OperationControl()) { _ in 100_000_000 }
        }
        #expect(try Disk.children(of: bench.here) == ["x.zip"])
        #expect(Extraction.reserve(50_000_000) == 5_000_000 && Extraction.reserve(.max) == 1_000_000_000)
    }

    @Test func cancelLeavesNothing() throws {
        let bench = try Bench()
        _ = try shell(["/bin/dd", "if=/dev/urandom", "of=" + bench.temp.path + "/big", "bs=1m", "count=300"])
        _ = try shell(["/usr/bin/tar", "-cjf", bench.here + "/x.tbz", "-C", bench.temp.path, "big"])
        let control = OperationControl()
        Thread {
            while (control.progress.fraction ?? 0) == 0 { usleep(5000) }
            control.cancel()
        }.start()
        let outcome = bench.extract("x.tbz", control: control)
        #expect(outcome.wasCancelled && outcome.record.isEmpty)
        #expect(try Disk.children(of: bench.here) == ["x.tbz"])
    }

    @Test func contentNames() {
        #expect(ArchiveFormat.contentName(of: "a.tar.gz") == "a" && ArchiveFormat.contentName(of: "a.b.ZIP") == "a.b")
        #expect(ArchiveFormat.contentName(of: "data.json.gz") == "data.json" && ArchiveFormat.contentName(of: "x.jar") == "x")
        #expect(ArchiveFormat.looksLikeOne("a.tgz") && !ArchiveFormat.looksLikeOne("a.txt") && !ArchiveFormat.looksLikeOne(".zip"))
    }
}

/// One at a time: each mounts an image.
@Suite(.serialized) struct ArchiveDiskTests {
    @Test func aSmallDiskIsNeverFilled() throws {
        let disk = try TempDisk(megabytes: 40), temp = try TempFolder()
        _ = try shell(["/bin/dd", "if=/dev/urandom", "of=" + temp.path + "/noise", "bs=1m", "count=60"])
        _ = try shell(["/usr/bin/tar", "-czf", temp.path + "/x.tgz", "-C", temp.path, "noise"])
        let bin = temp.path, ops = FileOperations(trash: FolderTrash { _ in bin })
        let outcome = ops.perform(.extract([temp.path + "/x.tgz"], to: disk.path))
        // Written faster than anybody looks, it can be the disk itself that says no.
        #expect([OperationError.tooLarge("x.tgz"), .diskFull].contains(outcome.failures.first?.error))
        #expect(try Disk.children(of: disk.path).allSatisfy { !$0.hasPrefix(Disk.temporaryPrefix) && $0 != "noise" })

        // And when compressing.
        _ = try shell(["/bin/dd", "if=/dev/urandom", "of=" + disk.path + "/a", "bs=1m", "count=22"])
        #expect(ops.perform(.compress([disk.path + "/a"])).failures.map(\.error) == [.diskFull])
        #expect(try Disk.children(of: disk.path).allSatisfy { !$0.hasPrefix(Disk.temporaryPrefix) && !$0.hasSuffix(".zip") })
    }

    @Test func capitalsMatterOnSomeDisks() throws {
        let disk = try TempDisk(format: "Case-sensitive APFS"), temp = try TempFolder()
        var tar = TarMaker()
        tar.add("README", "1")
        tar.add("readme", "2")
        try tar.write(to: temp.path + "/x.tar")
        #expect(FileOperations().perform(.extract([temp.path + "/x.tar"], to: disk.path)).failures.isEmpty)
        #expect(try Disk.children(of: disk.path + "/x") == ["README", "readme"])
    }
}

@Suite struct GuardTests {
    @Test func lockAndPermissionsThereAndBack() throws {
        let bench = try Bench(), path = bench.here + "/a", other = bench.here + "/b"
        try bench.write("here/a", "1", mode: 0o640)
        try bench.write("here/b", "2", mode: 0o600)
        let mode = bench.ops.perform(.setPermissions([path, other], 0o755))
        #expect(mode.failures.isEmpty && Stamp.mode(path) == 0o755 && Stamp.mode(other) == 0o755)
        let lock = bench.ops.perform(.setLocked([path], true))
        #expect(lock.record.name == "Locking of “a”")
        #expect(Stamp(path)?.isLocked == true)
        // Locked means locked.
        #expect(bench.ops.perform(.setPermissions([path], 0o600)).failures.map(\.error) == [.locked("a")])
        #expect(bench.ops.perform(.trash([path])).failures.map(\.error) == [.locked("a")])

        let undone = bench.ops.revert(lock.record)
        #expect(undone.failure == nil && Stamp(path)?.isLocked == false)
        let redone = bench.ops.revert(undone.reverted)
        #expect(redone.failure == nil && Stamp(path)?.isLocked == true)
        #expect(bench.ops.revert(redone.reverted).failure == nil)
        #expect(bench.ops.revert(mode.record).failure == nil)
        #expect(Stamp.mode(path) == 0o640 && Stamp.mode(other) == 0o600)
    }

    @Test func nothingChangedIsNothingToUndo() throws {
        let bench = try Bench()
        try bench.write("here/a", "1", mode: 0o644)
        #expect(bench.ops.perform(.setPermissions([bench.here + "/a"], 0o644)).record.isEmpty)
        #expect(bench.ops.perform(.setLocked([bench.here + "/a"], false)).record.isEmpty)
    }

    @Test func undoLooksFirst() throws {
        let bench = try Bench(), path = bench.here + "/a"
        try bench.write("here/a", "1", mode: 0o644)
        let outcome = bench.ops.perform(.setPermissions([path], 0o600))
        chmod(path, 0o666)
        #expect(bench.ops.revert(outcome.record).failure == .changed("a"))
        #expect(Stamp.mode(path) == 0o666)
    }

    @Test func onlyOnesOwnAndNeverWhatIsInside() throws {
        let bench = try Bench()
        #expect(bench.ops.perform(.setPermissions(["/etc/hosts"], 0o777)).failures.map(\.error) == [.notOwner("hosts")])
        #expect(bench.ops.perform(.setLocked(["/etc/hosts"], true)).failures.map(\.error) == [.notOwner("hosts")])
        try bench.write("here/d/a", "1", mode: 0o600)
        try bench.temp.link("here/l", to: "d/a")
        #expect(bench.ops.perform(.setPermissions([bench.here + "/l"], 0o777)).failures.map(\.error) == [.notKept("l")])
        // Special bits stay as they are, and can't be asked for.
        chmod(bench.here + "/d", 0o1755)
        #expect(bench.ops.perform(.setPermissions([bench.here + "/d"], 0o6700)).failures.isEmpty)
        #expect(Stamp.mode(bench.here + "/d") == 0o1700 && Stamp.mode(bench.here + "/d/a") == 0o600)
    }

    @Test func anAppForOneFile() throws {
        let bench = try Bench(), path = bench.here + "/a.txt"
        try bench.write("here/a.txt", "1")
        let first = bench.ops.perform(.setOpener(path, Opener(identifier: "com.example.one", path: "/Applications/One.app")))
        #expect(first.failures.isEmpty && Opener.isSet(on: path) && first.record.name == "App of “a.txt”")
        let second = bench.ops.perform(.setOpener(path, Opener(identifier: "com.example.two", path: "/Applications/Two.app")))
        // The first is no longer how it is, so the second has to go first.
        #expect(bench.ops.revert(first.record).failure == .changed("a.txt"))
        #expect(bench.ops.revert(second.record).failure == nil)
        let undone = bench.ops.revert(first.record)
        #expect(undone.failure == nil && !Opener.isSet(on: path) && bench.read("here/a.txt") == "1")
        #expect(bench.ops.revert(undone.reverted).failure == nil && Opener.isSet(on: path))
        #expect(bench.ops.perform(.setOpener(path, nil)).failures.isEmpty && !Opener.isSet(on: path))
        #expect(bench.ops.perform(.setOpener(path, nil)).record.isEmpty)
        _ = bench.ops.perform(.setLocked([path], true))
        #expect(bench.ops.perform(.setOpener(path, Opener(identifier: "x", path: "/x"))).failures.map(\.error) == [.locked("a.txt")])
        _ = bench.ops.perform(.setLocked([path], false))
    }

    /// What is only noted on a file must not get in the way of undoing how it came to be.
    @Test func changesOnACopyLeaveItsUndoAlone() throws {
        let bench = try Bench(), folder = bench.here + "/there"
        try bench.write("here/a.txt", "1")
        try bench.write("here/there/b.txt", "2")
        let copied = bench.ops.perform(.copy([bench.here + "/a.txt"], to: folder)), path = folder + "/a.txt"
        for request in [Request.setOpener(path, Opener(identifier: "com.example.one", path: "/Applications/One.app")), .setPermissions([path], 0o600), .setLocked([path], true)] {
            let done = bench.ops.perform(request)
            #expect(done.failures.isEmpty && bench.ops.revert(done.record).failure == nil)
        }
        #expect(bench.ops.revert(copied.record).failure == nil && Stamp(path) == nil && bench.read("here/a.txt") == "1")
    }

    @Test func survivesARestartOfFXer() throws {
        let bench = try Bench(), path = bench.here + "/a", store = UndoStore(path: bench.temp.path + "/undo/ledger.json")
        try bench.write("here/a", "1", mode: 0o644)
        var ledger = UndoLedger()
        ledger.add(bench.ops.perform(.setLocked([path], true)).record)
        store.save(ledger)
        var loaded = store.load()
        let record = loaded.takeUndo()
        #expect(bench.ops.revert(try #require(record)).failure == nil && Stamp(path)?.isLocked == false)
    }
}

/// A look inside, for the preview.
struct ListingTests {
    private func lines(_ listing: ArchiveListing?) -> [String]? {
        listing?.rows.map { String(repeating: "  ", count: $0.depth) + $0.name + ($0.isFolder ? "/" : $0.size.map { "=\($0)" } ?? "") }
    }

    @Test func zipAndTarWithoutUnpacking() throws {
        let bench = try Bench()
        try bench.write("here/site/src/größe.ts", "12345")
        try bench.write("here/site/.env", "1")
        try bench.write("here/site/readme.md", "123")
        let zip = try #require(bench.ops.perform(.compress([bench.here + "/site"])).results.first), before = bench.list()
        let found = try #require(ArchiveListing.read(zip))
        #expect(lines(found) == ["site/", "  src/", "    größe.ts=5", "  .env=1", "  readme.md=3"])
        #expect(found.files == 3 && found.size == 9 && !found.isCut && !found.needsPassword && found.kind == "Zip archive")

        _ = try ToolRun.run("/usr/bin/tar", ["-czf", bench.temp.path + "/bin/a.tgz", "site"], in: bench.here, control: OperationControl())
        let tar = try #require(ArchiveListing.read(bench.temp.path + "/bin/a.tgz"))
        #expect(lines(tar) == ["site/", "  src/", "    größe.ts", "  .env", "  readme.md"])
        #expect(tar.files == 3 && tar.size == nil && !tar.isCut && tar.kind == "Tar archive")
        // Nothing was made or changed by looking.
        #expect(bench.list() == before)
    }

    @Test func oddOnes() throws {
        let bench = try Bench()
        try bench.write("here/no.zip", "just text")
        #expect(ArchiveListing.read(bench.here + "/no.zip") == nil && ArchiveListing.read(bench.here + "/gone.zip") == nil && ArchiveListing.read(bench.here) == nil)
        // Names that would lead out are only shown, and what a Mac adds is left out.
        var tar = TarMaker()
        tar.add("../../out", "1")
        tar.add("a/b/c", "1")
        tar.add("a/._b", "1")
        tar.add("__MACOSX/x", "1")
        try tar.write(to: bench.here + "/odd.tar")
        #expect(lines(ArchiveListing.read(bench.here + "/odd.tar")) == ["../", "  ../", "    out", "a/", "  b/", "    c"])
    }

    @Test func aLongOneIsCut() throws {
        let bench = try Bench()
        var tar = TarMaker()
        for number in 0..<3_000 { tar.add("f/\(number)", "") }
        try tar.write(to: bench.here + "/many.tar")
        let found = try #require(ArchiveListing.read(bench.here + "/many.tar"))
        #expect(found.rows.count == ArchiveListing.mostRows && found.isCut && found.files == 3_000)
        // And one that takes too long is let go.
        let begin = ContinuousClock.now
        _ = ArchiveListing.read(bench.here + "/many.tar", timeout: 0)
        #expect(ContinuousClock.now - begin < .seconds(2))
    }
}
