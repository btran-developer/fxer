/// What a project is made with, told from the files in its folder.
public struct Stack: Sendable, Hashable {
    public enum Family: String, Sendable, CaseIterable {
        case swift, rust, go, node, python, java, ruby, dotnet, docker, make, just
    }

    public let family: Family
    /// `pnpm`, `Gradle`
    public let tool: String?

    public init(_ family: Family, tool: String? = nil) {
        self.family = family
        self.tool = tool
    }

    public var title: String {
        let name = switch family {
        case .swift: "Swift"
        case .rust: "Rust"
        case .go: "Go"
        case .node: "Node"
        case .python: "Python"
        case .java: "Java"
        case .ruby: "Ruby"
        case .dotnet: ".NET"
        case .docker: "Docker"
        case .make: "Make"
        case .just: "just"
        }
        return tool.map { "\(name) · \($0)" } ?? name
    }

    /// Two letters for the small mark on a folder. Tools that only help other stacks have none.
    public var mark: String? {
        switch family {
        case .swift: "Sw"
        case .rust: "Rs"
        case .go: "Go"
        case .node: "JS"
        case .python: "Py"
        case .java: "Jv"
        case .ruby: "Rb"
        case .dotnet: "C#"
        case .docker, .make, .just: nil
        }
    }

    private static let markers: [String: Family] = [
        "Package.swift": .swift, "Cargo.toml": .rust, "go.mod": .go, "package.json": .node,
        "pyproject.toml": .python, "requirements.txt": .python, "setup.py": .python, "Pipfile": .python,
        "pom.xml": .java, "build.gradle": .java, "build.gradle.kts": .java, "Gemfile": .ruby,
        "docker-compose.yml": .docker, "docker-compose.yaml": .docker, "compose.yml": .docker, "compose.yaml": .docker,
        "Makefile": .make, "makefile": .make, "GNUmakefile": .make, "justfile": .just, "Justfile": .just, ".justfile": .just,
    ]
    static let lockfiles = [
        ("pnpm-lock.yaml", "pnpm"), ("yarn.lock", "yarn"), ("bun.lock", "bun"), ("bun.lockb", "bun"), ("package-lock.json", "npm"),
    ]

    /// The most telling first.
    public static func detect(in names: some Sequence<String>) -> [Stack] {
        var found: Set<Family> = [], tools: [Family: String] = [:], lock: Int?
        for name in names {
            if let family = markers[name] {
                found.insert(family)
                if name == "pom.xml" { tools[.java] = "Maven" }
                if name.hasPrefix("build.gradle") { tools[.java] = "Gradle" }
            } else if name.hasSuffix(".xcodeproj") {
                found.insert(.swift)
            } else if name.hasSuffix(".csproj") || name.hasSuffix(".sln") || name.hasSuffix(".fsproj") || name.hasSuffix(".slnx") {
                found.insert(.dotnet)
            } else if let index = lockfiles.firstIndex(where: { $0.0 == name }) {
                lock = min(lock ?? index, index)
            }
        }
        if let lock { tools[.node] = lockfiles[lock].1 }
        return Family.allCases.filter(found.contains).map { Stack($0, tool: tools[$0]) }
    }

    /// For the mark on a folder: its own project files first. In a repository also those one level down, where
    /// `backend` and `frontend` keep theirs.
    public static func overview(of folder: String) -> [Stack] {
        let entries = TreeWalker.entries(of: folder)
        var found = detect(in: entries.lazy.map(\.name))
        guard entries.contains(where: { $0.name == ".git" }) else { return found }
        let inner = entries.lazy.filter { $0.isFolder && !$0.name.hasPrefix(".") && !QuietFolders.isKnown($0.name) }.prefix(40)
        for child in inner {
            for stack in detect(at: Disk.join(folder, child.name)) where !found.contains(where: { $0.family == stack.family }) { found.append(stack) }
        }
        return found
    }

    /// Reads only names, so it is cheap enough to ask for every folder on screen.
    public static func detect(at folder: String) -> [Stack] { detect(in: TreeWalker.entries(of: folder).map(\.name)) }
}
