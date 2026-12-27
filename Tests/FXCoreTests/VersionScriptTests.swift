import Foundation
import Testing

/// `scripts/version.sh` moves whole folders, so it is tried on made-up repositories, with a folder for a Trash.
@Suite struct VersionScriptTests {
    /// A repository with a remote, which is a folder too.
    final class Project {
        let temp: TempFolder, main: String, versions: String, trash: String

        init() throws {
            temp = try TempFolder()
            let root = try #require(realpath(temp.path, nil).map { pointer in defer { free(pointer) }; return String(cString: pointer) })
            (main, versions, trash) = (root + "/app", root + "/app-versions", root + "/trash")
            for folder in [main + "/scripts", trash] { try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true) }
            let script = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appending(path: "scripts/version.sh")
            try FileManager.default.copyItem(atPath: script.path, toPath: main + "/scripts/version.sh")
            try write(".build-*/\nbuild/\n", to: main + "/.gitignore")
            try git(root, "init", "-q", "--bare", "-b", "main", "remote.git")
            try git(main, "init", "-q", "-b", "main")
            try git(main, "remote", "add", "origin", root + "/remote.git")
            try commit(main)
            try git(main, "push", "-q", "origin", "main")
        }

        func write(_ text: String, to path: String) throws { try text.write(toFile: path, atomically: true, encoding: .utf8) }

        func commit(_ folder: String) throws {
            try git(folder, "add", "-A")
            try git(folder, "commit", "-q", "-m", "A step")
        }

        @discardableResult func git(_ folder: String, _ arguments: String...) throws -> String {
            let done = try run(["/usr/bin/git", "-C", folder, "-c", "user.name=Test", "-c", "user.email=test@example.com", "-c", "maintenance.auto=false"] + arguments)
            try #require(done.status == 0, "\(arguments): \(done.text)")
            return done.text.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        func version(_ arguments: String..., from folder: String? = nil) throws -> (status: Int32, text: String) {
            try run(["/bin/bash", (folder ?? main) + "/scripts/version.sh"] + arguments)
        }

        private func run(_ command: [String]) throws -> (status: Int32, text: String) {
            let process = Process(), pipe = Pipe()
            process.executableURL = URL(filePath: command[0])
            process.arguments = Array(command.dropFirst())
            process.environment = ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "HOME": temp.path, "GIT_CONFIG_GLOBAL": "/dev/null", "GIT_CONFIG_SYSTEM": "/dev/null",
                                   "FXER_PRETEND_TRASH": trash]
            process.standardOutput = pipe
            process.standardError = pipe
            try process.run()
            let text = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            process.waitUntilExit()
            return (process.terminationStatus, text)
        }

        func has(_ path: String) -> Bool { FileManager.default.fileExists(atPath: path) }
    }

    @Test func aVersionIsMadeAndFinished() throws {
        let project = try Project(), folder = project.versions + "/blue-door"
        let made = try project.version("new", "blue/door")
        #expect(made.status == 0 && made.text.contains(folder), "\(made.text)")
        #expect(try project.git(folder, "branch", "--show-current") == "blue/door")
        #expect(try project.version("new", "blue/door").status != 0)

        try project.write("x", to: folder + "/new.txt")
        #expect(try project.version("list").text.contains("1 uncommitted"))
        #expect(try project.version("done", "blue/door").text.contains("1 uncommitted"))
        try project.commit(folder)
        #expect(try project.version("done", "blue/door").text.contains("not on GitHub"))
        try project.git(folder, "push", "-q", "origin", "blue/door")
        #expect(try project.version("done", "blue/door").text.contains("not in main"))
        #expect(project.has(folder + "/new.txt"))

        // Merged on GitHub: the script sees it without a pull here. It works from a version as well.
        try project.git(folder, "push", "-q", "origin", "blue/door:main")
        try FileManager.default.createDirectory(atPath: folder + "/.build-notes", withIntermediateDirectories: true)
        try project.write("a picture", to: folder + "/.build-notes/a.png")
        #expect(try project.version("new", "other").status == 0)
        let done = try project.version("done", "blue/door", from: project.versions + "/other")
        #expect(done.status == 0 && done.text.contains(".build-notes/"), "\(done.text)")
        #expect(!project.has(folder) && project.has(project.trash + "/blue-door/new.txt") && project.has(project.trash + "/blue-door/.build-notes/a.png"))
        #expect(try !project.git(project.main, "worktree", "list").contains("blue-door"))

        // The branch is still there, so one can go on with it.
        #expect(try project.version("new", "blue/door").status == 0 && project.has(folder + "/new.txt"))
    }

    @Test func aBranchOfGitHubsIsContinued() throws {
        let project = try Project()
        try project.git(project.main, "push", "-q", "origin", "main:theirs")
        #expect(try project.version("new", "theirs").status == 0)
        #expect(try project.git(project.versions + "/theirs", "rev-parse", "--abbrev-ref", "@{upstream}") == "origin/theirs")
    }

    @Test func nothingElseIsEverMoved() throws {
        let project = try Project(), outside = project.temp.path + "/outside"
        try project.git(project.main, "worktree", "add", "-q", "-b", "outside", outside)
        try FileManager.default.createDirectory(atPath: project.versions + "/plain", withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(atPath: project.versions + "/linked", withDestinationPath: outside)
        for name in ["", ".", "..", "../app", "../outside", "/", project.main, outside, "-f", "a/../../app", "outside", "main", "app", "plain", "linked", "a b", "*"] {
            #expect(try project.version("done", name).status != 0, "\(name)")
        }
        #expect(project.has(project.main + "/scripts/version.sh") && project.has(outside + "/scripts/version.sh") && project.has(project.versions + "/plain"))
        #expect(try FileManager.default.contentsOfDirectory(atPath: project.trash) == [])
    }

    @Test func aVersionInUseStays() throws {
        let project = try Project()
        for name in ["busy", "locked"] { #expect(try project.version("new", name).status == 0) }
        try project.git(project.main, "worktree", "lock", project.versions + "/locked")
        #expect(try project.version("done", "locked").text.contains("locked"))

        let worker = Process()
        worker.executableURL = URL(filePath: "/bin/sleep")
        worker.arguments = ["60"]
        worker.currentDirectoryURL = URL(filePath: project.versions + "/busy")
        try worker.run()
        #expect(try project.version("done", "busy").text.contains("sleep"))
        worker.terminate()
        worker.waitUntilExit()
        #expect(try project.version("done", "busy").status == 0)
    }

    @Test func withoutTheTrashNothingIsLost() throws {
        let project = try Project()
        #expect(try project.version("new", "stays").status == 0)
        try FileManager.default.removeItem(atPath: project.trash)
        try project.write("not a folder", to: project.trash)
        #expect(try project.version("done", "stays").status != 0)
        #expect(project.has(project.versions + "/stays/scripts/version.sh"))
        #expect(try project.git(project.main, "worktree", "list").contains("app-versions/stays"))
    }
}
