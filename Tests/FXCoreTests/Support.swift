import Foundation
@testable import FXCore

/// A temporary folder that removes itself.
final class TempFolder {
    let path: String

    init() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "fxer-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        path = url.path(percentEncoded: false)
    }

    deinit { Self.remove(path) }

    /// Also removes what tests locked or made unreadable.
    static func remove(_ path: String) {
        for tool in [["/usr/bin/chflags", "-R", "nouchg"], ["/bin/chmod", "-RN"], ["/bin/chmod", "-R", "u+rwX"], ["/bin/rm", "-rf"]] {
            _ = try? shell(tool + [path])
        }
    }

    func file(_ name: String, bytes: Int = 0) throws {
        try Data(count: bytes).write(to: URL(filePath: path + "/" + name))
    }

    func folder(_ name: String) throws {
        try FileManager.default.createDirectory(atPath: path + "/" + name, withIntermediateDirectories: true)
    }

    func link(_ name: String, to target: String) throws {
        try FileManager.default.createSymbolicLink(atPath: path + "/" + name, withDestinationPath: target)
    }
}

@discardableResult
func shell(_ arguments: [String]) throws -> (status: Int32, output: String) {
    let process = Process(), pipe = Pipe()
    process.executableURL = URL(filePath: arguments[0])
    process.arguments = Array(arguments.dropFirst())
    process.standardOutput = pipe
    process.standardError = FileHandle.nullDevice
    try process.run()
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    return (process.terminationStatus, String(decoding: data, as: UTF8.self))
}

/// A small temporary disk, for what only happens between disks or on a full one. Not shown in Finder.
final class TempDisk {
    let path: String
    private let folder: TempFolder

    init(megabytes: Int = 24, format: String = "APFS") throws {
        folder = try TempFolder()
        path = folder.path + "/disk"
        try folder.folder("disk")
        let image = folder.path + "/image.dmg"
        let made = try shell(["/usr/bin/hdiutil", "create", "-size", "\(megabytes)m", "-fs", format, "-volname", "FXERTEST", "-quiet", image])
        let attached = try shell(["/usr/bin/hdiutil", "attach", image, "-nobrowse", "-noautoopen", "-quiet", "-mountpoint", path])
        guard made.status == 0, attached.status == 0 else { throw CocoaError(.fileWriteUnknown) }
    }

    deinit { _ = try? shell(["/usr/bin/hdiutil", "detach", path, "-force", "-quiet"]) }
}

/// Plain git, for setting things up.
@discardableResult func git(_ folder: String, _ arguments: String...) throws -> (status: Int32, output: String) {
    try shell([Git.executable!, "-C", folder, "-c", "user.name=T", "-c", "user.email=t@example.com", "-c", "commit.gpgsign=false", "-c", "init.defaultBranch=main", "-c", "maintenance.auto=false"] + arguments)
}
