import Foundation

public enum FileNames {
    /// `photo.jpg` is `photo` and `.jpg`; `.env`, `Makefile` and folders have no extension.
    public static func split(_ name: String, isFolder: Bool = false) -> (base: String, ext: String) {
        guard !isFolder, let dot = name.lastIndex(of: "."), dot != name.startIndex, name.index(after: dot) != name.endIndex
        else { return (name, "") }
        var base = String(name[..<dot]), ext = String(name[dot...])
        if base.lowercased().hasSuffix(".tar"), base.count > 4 {
            ext = base.suffix(4) + ext
            base = String(base.dropLast(4))
        }
        return (base, ext)
    }

    /// `a.txt`, `a copy.txt`, `a copy 2.txt`…
    static func copyName(_ name: String, isFolder: Bool, in folder: String) -> String {
        let (base, ext) = split(name, isFolder: isFolder)
        return firstFree(in: folder) { $0 == 1 ? fit(base, " copy", ext) : fit(base, " copy \($0)", ext) }
    }

    /// `a.txt`, `a 2.txt`, `a 3.txt`…
    static func numberedName(_ name: String, isFolder: Bool, in folder: String) -> String {
        let (base, ext) = split(name, isFolder: isFolder)
        return firstFree(in: folder) { fit(base, " \($0 + 1)", ext) }
    }

    static func firstFree(in folder: String, _ candidate: (Int) -> String) -> String {
        var number = 1
        while Disk.exists(Disk.join(folder, candidate(number))) { number += 1 }
        return candidate(number)
    }

    /// Shortens the base so the whole name stays within the 255 bytes a disk allows.
    private static func fit(_ base: String, _ suffix: String, _ ext: String) -> String {
        var base = base
        while (base + suffix + ext).utf8.count > 255, !base.isEmpty { base.removeLast() }
        return base + suffix + ext
    }

    static func validate(_ name: String) throws {
        if name.isEmpty { throw OperationError.invalidName("A name can’t be empty.") }
        if name == "." || name == ".." { throw OperationError.invalidName("“\(name)” is reserved by the system.") }
        if name.contains("/") { throw OperationError.invalidName("A name can’t contain a slash.") }
        if name.utf8.contains(0) { throw OperationError.invalidName("That name contains an invalid character.") }
        if name.utf8.count > 255 { throw OperationError.invalidName("That name is too long.") }
    }
}
