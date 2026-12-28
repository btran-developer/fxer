import Foundation
import Testing

/// `scripts/install.sh` replaces the app in daily use, so it is tried on made-up apps, with a folder for a Trash.
@Suite struct InstallScriptTests {
    private final class Place {
        let project: VersionScriptTests.Project, kept: String, app: String

        init() throws {
            project = try VersionScriptTests.Project()
            (kept, app) = (project.main + "/.build-release", project.main + "/build/FXer.app")
            let script = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appending(path: "scripts/install.sh")
            try FileManager.default.copyItem(atPath: script.path, toPath: project.main + "/scripts/install.sh")
        }

        /// A signed app that does nothing but say its version.
        func make(_ version: String, at path: String, id: String = "dev.btran.fxer") throws {
            try FileManager.default.createDirectory(atPath: path + "/Contents/MacOS", withIntermediateDirectories: true)
            let info = ["CFBundleShortVersionString": version, "CFBundleIdentifier": id, "CFBundleExecutable": "FXer", "CFBundlePackageType": "APPL"]
            try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0).write(to: URL(filePath: path + "/Contents/Info.plist"))
            try FileManager.default.copyItem(atPath: "/bin/sleep", toPath: path + "/Contents/MacOS/FXer")
            try #require(try project.run(["/usr/bin/codesign", "--force", "--sign", "-", path]).status == 0)
        }

        func stage(_ version: String, id: String = "dev.btran.fxer") throws { try make(version, at: kept + "/staged-\(version)/FXer.app", id: id) }

        func install(_ version: String) throws -> (status: Int32, text: String) { try project.run(["/bin/bash", project.main + "/scripts/install.sh", version]) }

        func version(_ path: String) -> String? { NSDictionary(contentsOfFile: path + "/Contents/Info.plist")?["CFBundleShortVersionString"] as? String }

        func names(_ folder: String) throws -> [String] { try FileManager.default.contentsOfDirectory(atPath: folder).sorted() }
    }

    @Test func oneBackupStays() throws {
        let place = try Place()
        try place.make("0.3.0", at: place.app)
        for old in ["0.1.0", "0.2.0"] { try place.make(old, at: place.kept + "/previous-\(old).app") }
        try place.stage("0.3.0")
        try place.stage("0.4.0")
        try place.project.write("notes", to: place.kept + "/notes.txt")
        let done = try place.install("0.4.0")
        #expect(done.status == 0, "\(done.text)")
        #expect(place.version(place.app) == "0.4.0" && place.version(place.kept + "/previous-0.3.0.app") == "0.3.0")
        #expect(try place.names(place.kept) == ["notes.txt", "previous-0.3.0.app"])
        #expect(try place.names(place.project.trash) == ["previous-0.1.0.app", "previous-0.2.0.app", "staged-0.3.0", "staged-0.4.0"])
        #expect(try place.names(place.project.main + "/build") == ["FXer.app"])
    }

    @Test func whatIsWrongChangesNothing() throws {
        let place = try Place()
        try place.make("0.3.0", at: place.app)
        try place.make("0.2.0", at: place.kept + "/previous-0.2.0.app")
        try place.stage("0.3.0")
        try place.stage("0.5.0", id: "dev.btran.fxer.trial")
        try place.stage("0.6.0")
        try place.project.write("changed", to: place.kept + "/staged-0.6.0/FXer.app/Contents/MacOS/FXer")
        for version in ["0.3.0", "0.4.0", "0.5.0", "0.6.0", "", "..", "0.6.0/../0.3.0"] { #expect(try place.install(version).status != 0, "\(version)") }

        // With the app open.
        try place.stage("0.7.0")
        let app = Process()
        app.executableURL = URL(filePath: place.app + "/Contents/MacOS/FXer")
        app.arguments = ["60"]
        try app.run()
        let refused = try place.install("0.7.0")
        app.terminate()
        app.waitUntilExit()
        #expect(refused.status != 0 && refused.text.contains("is open"), "\(refused.text)")

        #expect(place.version(place.app) == "0.3.0" && place.version(place.kept + "/previous-0.2.0.app") == "0.2.0")
        #expect(try place.names(place.project.trash) == [] && place.names(place.project.main + "/build") == ["FXer.app"])
    }

    @Test func withoutTheTrashItIsStillInstalled() throws {
        let place = try Place()
        try place.make("0.3.0", at: place.app)
        try place.make("0.2.0", at: place.kept + "/previous-0.2.0.app")
        try place.stage("0.4.0")
        try FileManager.default.removeItem(atPath: place.project.trash)
        let done = try place.install("0.4.0")
        #expect(done.status == 0 && done.text.contains("Could not be moved"), "\(done.text)")
        #expect(place.version(place.app) == "0.4.0" && place.version(place.kept + "/previous-0.2.0.app") == "0.2.0")
    }
}
