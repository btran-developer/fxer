import Foundation
import Testing
@testable import FXCore

@Suite struct CommentStoreTests {
    private func comments(_ texts: String...) throws -> ReviewComments {
        var made = ReviewComments()
        for text in texts { made.add(try #require(ReviewComment(path: "a.ts", text: text))) }
        return made
    }

    private func files(_ temp: TempFolder) -> [String] { ((try? Disk.children(of: temp.path + "/Comments")) ?? []).sorted() }

    @Test func oneFileForEachFolder() throws {
        let temp = try TempFolder(), store = CommentStore(in: temp.path), one = try comments("One"), two = try comments("Two", "Three")
        #expect(store.all().isEmpty && files(temp) == [])
        #expect(store.save(one, on: "/work/one") && store.save(two, on: "/work/two") && store.all() == ["/work/one": one, "/work/two": two])
        let names = files(temp)
        #expect(names.count == 2 && names.allSatisfy { Stamp.mode(temp.path + "/Comments/" + $0) == 0o600 } && Stamp.mode(temp.path + "/Comments") == 0o700)
        // Only the changed one is written.
        let before = names.map { Stamp(temp.path + "/Comments/" + $0) }
        #expect(store.save(try comments("Other"), on: "/work/one"))
        #expect(zip(before, names.map { Stamp(temp.path + "/Comments/" + $0) }).count { $0?.isSameItem(as: $1) == true } == 1)
        // Settled, nothing is left of it.
        #expect(store.save(ReviewComments(), on: "/work/one") && files(temp).count == 1 && store.all() == ["/work/two": two])
        #expect(store.save(ReviewComments(), on: "/nowhere") && files(temp).count == 1)
    }

    @Test func aFileThatCannotBeRead() throws {
        let temp = try TempFolder(), store = CommentStore(in: temp.path), one = try comments("One"), two = try comments("Two")
        _ = store.save(one, on: "/work/one")
        let path = temp.path + "/Comments/" + files(temp)[0], broken = Data("{\"version\":7,".utf8)
        try broken.write(to: URL(filePath: path))
        #expect(store.all().isEmpty)
        #expect(store.save(ReviewComments(), on: "/work/one") && FileManager.default.contents(atPath: path) == broken)
        #expect(store.save(two, on: "/work/one") && FileManager.default.contents(atPath: path) == broken && store.all() == ["/work/one": two])
        #expect(store.save(try comments("Three"), on: "/work/one") && files(temp).count == 2)
        #expect(store.save(ReviewComments(), on: "/work/one") && files(temp).count == 1 && FileManager.default.contents(atPath: path) == broken)
        // Not allowed to.
        _ = store.save(two, on: "/work/two")
        let locked = temp.path + "/Comments/" + files(temp).first { $0 != PathTools.name(of: path) }!
        chmod(locked, 0)
        #expect(store.save(one, on: "/work/two") && store.all() == ["/work/two": one])
        // Readable again: both count, and are one file from the next change on.
        chmod(locked, 0o600)
        #expect(Set(store.all()["/work/two"]?.all.map(\.text) ?? []) == ["One", "Two"])
        #expect(store.save(one, on: "/work/two") && files(temp).count == 2 && store.all() == ["/work/two": one])
    }

    /// From the preferences of 0.13.0, whenever FXer ends in between.
    @Test func movingOver() throws {
        let temp = try TempFolder(), store = CommentStore(in: temp.path)
        let old = ["/a": try comments("A"), "/b": try comments("B", "B2"), "/c": try comments("C")], data = try JSONEncoder().encode(old)
        var steps: [Data?] = []
        let kept = store.takeOver(data) { steps.append($0) }
        #expect(kept.isEmpty)
        #expect(store.all() == old && steps.count == 3 && steps.last == .some(nil))
        // Everything is in a file by the time that it leaves the preferences.
        #expect(try steps.compactMap(\.self).map { try JSONDecoder().decode([String: ReviewComments].self, from: $0).keys.sorted() } == [["/b", "/c"], ["/c"]])

        // It ended after a file was written and before that was noted. By now, there is more in the file.
        let other = try TempFolder(), second = CommentStore(in: other.path), newer = try comments("A", "newer")
        _ = second.save(newer, on: "/a")
        var left: Data?? = nil
        _ = second.takeOver(data) { left = $0 }
        #expect(second.all() == ["/a": newer, "/b": old["/b"]!, "/c": old["/c"]!] && left == .some(nil))

        // Nothing can be written: nothing leaves the preferences.
        let full = try TempFolder(), third = CommentStore(in: full.path)
        try full.folder("Comments")
        chmod(full.path + "/Comments", 0o500)
        var isTold = false
        let stayed = third.takeOver(data) { _ in isTold = true }
        #expect(!isTold && stayed == old)
        _ = third.takeOver(Data("what".utf8)) { _ in isTold = true }
        #expect(!isTold)
    }

    @Test func foldersThatAreGone() throws {
        let temp = try TempFolder(), store = CommentStore(in: temp.path), day: TimeInterval = 24 * 3_600, start = Date(timeIntervalSince1970: 1_800_000_000)
        try temp.folder("work/here")
        try temp.folder("work/gone")
        for name in ["here", "gone"] { _ = store.save(try comments(name), on: temp.path + "/work/" + name) }
        #expect(store.overdue(now: start) == [])
        rmdir(temp.path + "/work/gone")
        #expect(store.overdue(now: start) == [] && store.overdue(now: start + 29 * day) == [])
        // A change of the comments doesn't make it forget.
        #expect(store.save(try comments("gone", "more"), on: temp.path + "/work/gone"))
        #expect(store.overdue(now: start + 31 * day) == [temp.path + "/work/gone"] && store.all().count == 2)
        // It is there again, and then gone once more: that counts from the beginning.
        try temp.folder("work/gone")
        #expect(store.overdue(now: start + 32 * day) == [])
        rmdir(temp.path + "/work/gone")
        #expect(store.overdue(now: start + 33 * day) == [] && store.overdue(now: start + 62 * day) == [] && store.overdue(now: start + 64 * day).count == 1)
        // Not for a folder that only can't be looked into.
        try temp.folder("work/gone")
        chmod(temp.path + "/work", 0)
        #expect(store.overdue(now: start + 200 * day) == [])
        chmod(temp.path + "/work", 0o755)
    }

    @Test func aDiskThatIsUnplugged() throws {
        let temp = try TempFolder()
        func presence(_ root: String, disk: String?) throws -> CommentStore.Presence { CommentStore.presence(.init(root: root, comments: try comments("x"), disk: disk)) }
        let own = try #require(URL(filePath: temp.path).resourceValues(forKeys: [.volumeUUIDStringKey]).volumeUUIDString)
        #expect(try presence("/Volumes/fxer-no-such-disk/work", disk: "A DISK") == .unknown && presence("/Volumes/fxer-no-such-disk/work", disk: nil) == .unknown)
        // Where it was put in place elsewhere, only an empty folder is left.
        #expect(try presence(temp.path + "/work", disk: "A DISK") == .unknown)
        #expect(try presence(temp.path + "/deep/work", disk: own) == .gone && presence(temp.path + "/work", disk: nil) == .gone && presence(temp.path, disk: "A DISK") == .here)
    }
}
