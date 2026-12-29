import Foundation
import Testing

/// `scripts/ship.sh` publishes to everybody, so it is tried with stand-ins for macOS's tools and for GitHub.
@Suite struct ShipScriptTests {
    @Test func itPublishesOnlyWhatItShould() throws {
        let script = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appending(path: "scripts/ship-test.sh")
        let process = Process(), pipe = Pipe()
        process.executableURL = URL(filePath: "/bin/bash")
        process.arguments = [script.path]
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        let said = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        #expect(process.terminationStatus == 0 && said.contains("22 checks, 0 failed"), "\(said)")
    }
}
