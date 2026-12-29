import Foundation

/// The project around a folder. Found by looking for files, never by running anything.
public struct ProjectInfo: Sendable, Equatable {
    public enum Checkout: Sendable { case ordinary, worktree, submodule }

    /// Whether this is a worktree somewhere inside that folder, where some agents keep theirs. It is other work then, with changes and comments of its own.
    public func isApart(from folder: String) -> Bool { checkout == .worktree && root.hasPrefix(folder + "/") }

    /// The repository's folder, or the package's when there is no git.
    public let root: String
    /// The nearest folder with a project file. Differs from `root` in a monorepo.
    public let package: String
    public let isRepository: Bool
    public let checkout: Checkout
    public let stacks: [Stack]
    public let commands: [RunCommand]

    public var name: String { PathTools.name(of: root) }
    /// `Node · npm + Make`, or nil when nothing says what it is.
    public var madeWith: String? { stacks.isEmpty ? nil : stacks.map(\.title).joined(separator: " + ") }
    /// `packages/web`, or nil in the main package.
    public var packagePath: String? { package == root ? nil : PathFormats.relative(package, to: root) }

    /// Blocking. Nil in ordinary folders, in the home folder and above it.
    public static func detect(at folder: String, home: String = NSHomeDirectory()) -> ProjectInfo? {
        var candidates: [String] = []
        var current = PathTools.normalize(folder)
        while current != home, current != "/", !home.hasPrefix(current + "/") {
            candidates.append(current)
            guard let up = PathTools.parent(of: current) else { break }
            current = up
        }
        // Inside .git there is no project to work on.
        guard !candidates.contains(where: { PathTools.name(of: $0) == ".git" }) else { return nil }

        let repository = candidates.first { isRepository($0) }
        // Read once, for a folder can hold very many files.
        var package: (path: String, stacks: [Stack], names: Set<String>)?
        for path in candidates {
            let names = TreeWalker.entries(of: path).map(\.name), stacks = Stack.detect(in: names)
            if !stacks.isEmpty { package = (path, stacks, Set(names)); break }
            if path == repository { break }
        }
        guard let root = repository ?? package?.path else { return nil }

        var stacks = package?.stacks ?? []
        // In a monorepo the lockfile is at the top.
        if let index = stacks.firstIndex(where: { $0.family == .node }), stacks[index].tool == nil {
            let tool = repository.flatMap { top in
                top == package?.path ? nil : Stack.lockfiles.first { Disk.exists(top + "/" + $0.0) }?.1
            }
            stacks[index] = Stack(.node, tool: tool ?? "npm")
        }
        return ProjectInfo(
            root: root, package: package?.path ?? root, isRepository: repository != nil,
            checkout: repository.map(checkout) ?? .ordinary, stacks: stacks,
            commands: package.map { RunCommand.all(in: $0.path, names: $0.names, stacks: stacks) } ?? []
        )
    }

    /// The same in the background. Cancelling returns at once, even when the disk never answers.
    public static func find(at folder: String) async throws -> ProjectInfo? {
        try await FolderReader.run { _ in detect(at: folder) }
    }

    /// A folder, or in worktrees and submodules a file that points elsewhere. An empty `.git` folder is neither.
    static func isRepository(_ path: String) -> Bool {
        let git = path + "/.git"
        return PathTools.isFolder(git) ? Disk.exists(git + "/HEAD") : pointer(git) != nil
    }

    private static func pointer(_ file: String) -> String? {
        guard let text = SmallFile.text(file, limit: 5_000), text.hasPrefix("gitdir: ") else { return nil }
        return text.dropFirst(8).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func checkout(_ root: String) -> Checkout {
        guard let target = pointer(root + "/.git") else { return .ordinary }
        return target.contains("/worktrees/") ? .worktree : target.contains("/modules/") ? .submodule : .ordinary
    }

    /// Where git keeps this checkout's state. Outside the root for worktrees and submodules.
    public var gitFolders: [String] {
        guard isRepository else { return [] }
        guard let target = Self.pointer(root + "/.git") else { return [root + "/.git"] }
        let own = target.hasPrefix("/") ? PathTools.normalize(target) : PathTools.normalize(root + "/" + target)
        guard let common = SmallFile.text(own + "/commondir", limit: 5_000)?.trimmingCharacters(in: .whitespacesAndNewlines) else { return [own] }
        return [own, common.hasPrefix("/") ? PathTools.normalize(common) : PathTools.normalize(own + "/" + common)]
    }
}
