import Foundation
import Testing

/// `scripts/ship.sh` publishes to everybody, so it is tried with stand-ins for macOS's tools and for GitHub.
@Suite struct ShipScriptTests {
    @Test func itPublishesOnlyWhatItShould() throws { try run("ship-test.sh", says: "27 checks, 0 failed") }

    /// What starts GitHub's checks again may never do so for a real fault.
    @Test func onlyAMissingMacStartsTheChecksAgain() throws { try run("restart-checks-test.sh", says: "12 checks, 0 failed") }

    /// The page that FXer's owner reads before a merge. What it leaves out, nobody asks about.
    @Test func thePageSaysWhatChangedAndWhatIsNotKnown() throws { try run("what-changed-test.sh", says: "34 checks, 0 failed") }

    /// With macOS's own tools, a made-up home and throwaway certificates.
    @Test func theCertificateMovesAndItsKeyStays() throws { try run("signing-test.sh", says: "19 checks, 0 failed") }

    private func run(_ name: String, says wanted: String) throws {
        let script = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appending(path: "scripts/\(name)")
        let process = Process(), pipe = Pipe()
        process.executableURL = URL(filePath: "/bin/bash")
        process.arguments = [script.path]
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        let said = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        #expect(process.terminationStatus == 0 && said.contains(wanted), "\(said)")
    }
}
