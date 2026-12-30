import Foundation

/// Lists everything below a folder, level by level, so that near things come first.
///
/// Leaves out version control and generated folders, does not follow links, and stays on one disk.
public struct TreeWalker: Sendable {
    public struct Found: Sendable, Equatable {
        /// Relative to the root: `src/utils/date.ts`.
        public let path: String
        public let isFolder: Bool
        /// Asked for every file at every letter somebody types, so it only cuts, and by bytes, because an accent can join the slash before it.
        var name: String { path.utf8.lastIndex(of: UInt8(ascii: "/")).map { String(decoding: path.utf8[path.utf8.index(after: $0)...], as: UTF8.self) } ?? path }

        public init(path: String, isFolder: Bool) {
            self.path = path
            self.isFolder = isFolder
        }
    }

    public struct Summary: Sendable, Equatable {
        /// Names of folders that were not looked into: `node_modules`.
        public internal(set) var skipped: Set<String> = []
        public internal(set) var isComplete = true
    }

    private static let always: Set<String> = [
        ".git", ".hg", ".svn", "node_modules", ".build", "DerivedData", "Pods", "Carthage", ".next", ".nuxt", ".turbo", ".cache",
        ".parcel-cache", "__pycache__", ".venv", "venv", ".tox", ".mypy_cache", ".pytest_cache", ".gradle", ".terraform", ".Trash",
    ]
    /// Ordinary words, so only generated when a project file lies next to them.
    private static let besideProject: Set<String> = ["build", "dist", "out", "target", "coverage"]
    private static let projectFiles: Set<String> = [
        "Package.swift", "package.json", "Cargo.toml", "pom.xml", "build.gradle", "build.gradle.kts", "CMakeLists.txt",
        "pyproject.toml", "setup.py", "go.mod", "composer.json", "Makefile",
    ]
    /// macOS asks for permission before an app may look into these.
    private static let personal: Set<String> = ["Desktop", "Documents", "Downloads", "Pictures", "Movies", "Music", "Public"]

    public let root: String
    private let includesHidden: Bool
    private let skipsPersonal: Bool
    private let home: String

    /// - Parameter skipsPersonal: for searches nobody asked for in so many words. They must not cause permission questions.
    public init(root: String, includesHidden: Bool, skipsPersonal: Bool, home: String = NSHomeDirectory()) {
        self.root = root
        self.includesHidden = includesHidden
        self.skipsPersonal = skipsPersonal
        self.home = home
    }

    /// Calls `found` with each folder's contents. Return false from it to stop.
    public func walk(isCancelled: () -> Bool = { false }, found: ([Found]) -> Bool) -> Summary {
        var summary = Summary()
        var level = [""]
        let disk = PathTools.disk(of: root)
        while !level.isEmpty {
            var next: [String] = []
            for relative in level {
                if isCancelled() { summary.isComplete = false; return summary }
                let folder = relative.isEmpty ? root : Disk.join(root, relative)
                guard relative.isEmpty || Stamp(folder)?.device == disk else { continue }
                let entries = Self.entries(of: folder)
                let isProject = Self.isProject(entries.map(\.name))
                var batch: [Found] = []
                for (name, isFolder) in entries {
                    if !includesHidden, name.hasPrefix(".") {
                        if Self.always.contains(name), isFolder { summary.skipped.insert(name) }
                        continue
                    }
                    if name == ".DS_Store" { continue }
                    let path = relative.isEmpty ? name : relative + "/" + name
                    guard isFolder else { batch.append(Found(path: path, isFolder: false)); continue }
                    if Self.isMade(name, inProject: isProject) || isPersonal(name, in: folder) {
                        summary.skipped.insert(name)
                        continue
                    }
                    // Packages look like files, so they are listed and not entered.
                    let isPackage = !FileKind.fileExtension(of: name).isEmpty && FolderReader.isPackage(Disk.join(folder, name))
                    batch.append(Found(path: path, isFolder: !isPackage))
                    if !isPackage { next.append(path) }
                }
                if !batch.isEmpty, !found(batch) { summary.isComplete = false; return summary }
            }
            level = next
        }
        return summary
    }

    static func isProject(_ names: [String]) -> Bool { names.contains(where: projectFiles.contains) }

    /// Whether a folder of this name is version control's or made by tools.
    static func isMade(_ name: String, inProject: Bool) -> Bool { always.contains(name) || (inProject && besideProject.contains(name)) }

    private func isPersonal(_ name: String, in folder: String) -> Bool {
        guard folder == home else { return false }
        return name == "Library" || (skipsPersonal && Self.personal.contains(name))
    }

    static func entries(of folder: String) -> [(name: String, isFolder: Bool)] {
        guard let dir = opendir(folder) else { return [] }
        defer { closedir(dir) }
        let offset = MemoryLayout<dirent>.offset(of: \.d_name)!
        var result: [(String, Bool)] = []
        while let entry = readdir(dir) {
            let name = String(cString: (UnsafeRawPointer(entry) + offset).assumingMemoryBound(to: CChar.self))
            if name == "." || name == ".." { continue }
            let type = entry.pointee.d_type
            result.append((name, type == DT_DIR || (type == DT_UNKNOWN && Stamp(Disk.join(folder, name))?.isFolder == true)))
        }
        return result.sorted { $0.0 < $1.0 }
    }
}

public enum Project {
    private static let markers = ["Package.swift", "package.json", "Cargo.toml", "go.mod", "pyproject.toml", "pom.xml", "build.gradle"]

    /// The project a folder belongs to: the nearest repository, else the nearest project file.
    /// Never the home folder or anything above it.
    public static func root(of folder: String, home: String = NSHomeDirectory()) -> String? {
        var candidates: [String] = []
        var current = PathTools.normalize(folder)
        while current != home, current != "/", !home.hasPrefix(current + "/") {
            candidates.append(current)
            guard let up = PathTools.parent(of: current) else { break }
            current = up
        }
        return candidates.first { Disk.exists($0 + "/.git") }
            ?? candidates.first { folder in markers.contains { Disk.exists(folder + "/" + $0) } }
    }
}
