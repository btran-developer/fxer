import Foundation

/// A temporary folder that removes itself.
final class TempFolder {
    let path: String

    init() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "fxer-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        path = url.path(percentEncoded: false)
    }

    deinit {
        chmod(path + "/locked", 0o700)
        try? FileManager.default.removeItem(atPath: path)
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
