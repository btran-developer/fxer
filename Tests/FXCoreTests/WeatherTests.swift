import FXCore
import Foundation
import Testing

@Suite struct WeatherTests {
    private func repository() throws -> TempFolder {
        let temp = try TempFolder()
        for name in ["a.txt", "b.txt"] { try "1\n".write(toFile: temp.path + "/" + name, atomically: true, encoding: .utf8) }
        try git(temp.path, "init", "-q", "-b", "main")
        try git(temp.path, "add", ".")
        try git(temp.path, "commit", "-qm", "one")
        return temp
    }

    @Test func followsGit() throws {
        #expect(Weather(nil) == .still)
        let temp = try repository()
        func now() -> Weather { Weather(GitStatus.load(temp.path)) }
        #expect(now() == .clear)
        try "2\n".write(toFile: temp.path + "/a.txt", atomically: true, encoding: .utf8)
        #expect(now() == .rain)
        try git(temp.path, "commit", "-qam", "two")
        #expect(now() == .clear)
        try git(temp.path, "checkout", "-qb", "side", "HEAD~1")
        try "3\n".write(toFile: temp.path + "/a.txt", atomically: true, encoding: .utf8)
        try git(temp.path, "commit", "-qam", "three")
        _ = try git(temp.path, "merge", "-q", "main")
        #expect(now() == .storm)
        try "4\n".write(toFile: temp.path + "/a.txt", atomically: true, encoding: .utf8)
        try git(temp.path, "commit", "-qam", "settled")
        #expect(now() == .clear)
    }

    @Test func theWordsSayWhatIsChosenAndWhatOverridesIt() {
        #expect(Set(Scenery.allCases.map(\.words)).count == 3)
        for scenery in Scenery.allCases {
            for (transparency, contrast) in [(false, false), (true, false), (false, true), (true, true)] {
                let said = scenery.obstacle(MacDisplay(reducesTransparency: transparency, increasesContrast: contrast))
                #expect((said != nil) == (scenery != .off && (transparency || contrast)))
                #expect((said?.contains("Reduce transparency") ?? false) == (transparency && scenery != .off))
                #expect((said?.contains("Increase contrast") ?? false) == (contrast && scenery != .off))
                #expect(said?.contains(transparency && contrast ? " are on in " : " is on in ") ?? true)
            }
        }
    }
}
