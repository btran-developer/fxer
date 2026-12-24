import Foundation
import Synchronization
import UniformTypeIdentifiers

/// Human-readable kinds ("PNG image"). Looked up once per extension, because
/// asking the system for every file is the slowest part of reading a big folder.
enum FileKind {
    private static let cache = Mutex<[String: String]>([:])

    /// The extension without its dot, lowercased. Empty for `.gitignore`, `Makefile` and `odd.`.
    static func fileExtension(of name: String) -> String {
        let bytes = name.utf8
        guard let dot = bytes.lastIndex(of: UInt8(ascii: ".")), dot != bytes.startIndex else { return "" }
        let start = bytes.index(after: dot)
        return start == bytes.endIndex ? "" : name[start...].lowercased()
    }

    static func describeFile(extension ext: String, isExecutable: Bool) -> String {
        if ext.isEmpty { return isExecutable ? "Unix executable" : "Document" }
        return cached("f." + ext) {
            describe(UTType(filenameExtension: ext, conformingTo: .data)) ?? "\(ext.uppercased()) file"
        }
    }

    static func describePackage(extension ext: String) -> String {
        cached("p." + ext) {
            describe(UTType(filenameExtension: ext, conformingTo: .directory)) ?? "Package"
        }
    }

    private static func describe(_ type: UTType?) -> String? {
        guard let type, !type.isDynamic, let text = type.localizedDescription, let first = text.first else { return nil }
        return first.uppercased() + text.dropFirst()
    }

    private static func cached(_ key: String, make: () -> String) -> String {
        if let hit = cache.withLock({ $0[key] }) { return hit }
        let value = make()
        cache.withLock { $0[key] = value }
        return value
    }
}
