import Foundation

/// Folders that tools make and can make again.
public enum QuietFolders {
    /// Which stacks make a folder of that name.
    private static let makers: [String: Set<Stack.Family>] = {
        var makers: [String: Set<Stack.Family>] = [:]
        func add(_ names: [String], _ families: Set<Stack.Family>) { for name in names { makers[name, default: []].formUnion(families) } }
        add(["node_modules", ".next", ".nuxt", ".svelte-kit", ".turbo", ".parcel-cache", ".angular", "dist", "build", "out", "coverage", ".cache", ".output", ".vite", "storybook-static"], [.node])
        add(["target"], [.rust, .java])
        add([".build", ".swiftpm", "DerivedData", "build"], [.swift])
        add(["build", ".gradle", "out"], [.java])
        add([".venv", "venv", "__pycache__", ".tox", ".mypy_cache", ".pytest_cache", ".ruff_cache", "dist", "build", ".eggs", "htmlcov"], [.python])
        add(["bin", "obj"], [.dotnet])
        add([".bundle"], [.ruby])
        return makers
    }()

    public static func isKnown(_ name: String) -> Bool { makers[name] != nil }

    /// A known name alone proves nothing: people keep things in folders called `build`. It also takes git ignoring it, or the
    /// project file that makes such folders beside it. And never one with files that git tracks.
    /// - Parameter prefix: the folder's path in the repository, with a slash at the end, or empty at the top.
    public static func find(in folders: [String], stacks: [Stack], prefix: String, git: GitStatus?) -> Set<String> {
        let families = Set(stacks.map(\.family))
        return Set(folders.filter { name in
            guard let makers = makers[name] else { return false }
            if let git {
                if git.trackedGenerated.contains(prefix + name) { return false }
                if git.isIgnored(prefix + name) { return true }
            }
            return !makers.isDisjoint(with: families)
        })
    }

    /// Hidden files that are part of the work.
    public static func isUsefulHidden(_ name: String) -> Bool {
        usefulHidden.contains(name) || usefulPrefixes.contains { name.hasPrefix($0) }
    }

    private static let usefulHidden: Set<String> = [
        ".github", ".gitlab", ".gitignore", ".gitattributes", ".gitmodules", ".gitlab-ci.yml", ".circleci", ".vscode", ".zed", ".cursor", ".idea", ".claude",
        ".devcontainer", ".husky", ".storybook", ".changeset", ".editorconfig", ".npmrc", ".nvmrc", ".node-version", ".yarnrc", ".yarnrc.yml", ".dockerignore",
        ".python-version", ".ruby-version", ".java-version", ".tool-versions", ".mise.toml", ".swift-format", ".swift-version", ".swiftlint.yml", ".swiftformat",
        ".clang-format", ".clang-tidy", ".rspec", ".rubocop.yml", ".flake8", ".pre-commit-config.yaml", ".golangci.yml", ".golangci.yaml", ".justfile", ".mcp.json", ".cargo",
        ".travis.yml", ".browserslistrc", ".babelrc", ".npmignore", ".config", ".air.toml",
    ]
    private static let usefulPrefixes = [".env", ".eslint", ".prettier", ".stylelint", ".markdownlint"]
}

public enum FolderSize {
    /// Blocking. The room it takes on the disk; files with several names count once, as pnpm's do.
    /// `progress` gets the sum so far. Returns nil when cancelled.
    public static func measure(_ path: String, isCancelled: () -> Bool = { false }, progress: (Int64) -> Void = { _ in }) -> Int64? {
        guard let root = strdup(path) else { return nil }
        defer { free(root) }
        var arguments: [UnsafeMutablePointer<CChar>?] = [root, nil]
        guard let walk = fts_open(&arguments, FTS_PHYSICAL | FTS_NOCHDIR | FTS_XDEV, nil) else { return 0 }
        defer { fts_close(walk) }
        var total: Int64 = 0, count = 0
        var linked: Set<UInt64> = []
        while let entry = fts_read(walk) {
            count += 1
            if count % 512 == 0 {
                if isCancelled() { return nil }
                if count % 8192 == 0 { progress(total) }
            }
            let kind = Int32(entry.pointee.fts_info)
            guard kind == FTS_F || kind == FTS_D || kind == FTS_SL || kind == FTS_DEFAULT, let info = entry.pointee.fts_statp?.pointee else { continue }
            if kind == FTS_F, info.st_nlink > 1, !linked.insert(info.st_ino).inserted { continue }
            total += Int64(info.st_blocks) * 512
        }
        return isCancelled() ? nil : total
    }
}
