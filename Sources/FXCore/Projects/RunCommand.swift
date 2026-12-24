import Foundation

/// Something a project can do: `npm run dev`. Shown before it runs, and run only when chosen.
public struct RunCommand: Sendable, Hashable {
    /// Word by word. The names in here come from the project's files and are not to be trusted.
    public let arguments: [String]
    public let folder: String
    /// What it stands for, from the project's file: `vite --port 3000`.
    public let detail: String
    /// Where it was found: `package.json`.
    public let source: String

    init(_ arguments: [String], in folder: String, detail: String = "", source: String) {
        self.arguments = arguments
        self.folder = folder
        self.detail = SmallFile.displayable(detail, limit: 90)
        self.source = source
    }

    /// Exactly what a shell would be given.
    public var line: String { arguments.map(PathFormats.quote).joined(separator: " ") }

    /// The same, for menus.
    public var title: String { SmallFile.displayable(line) }

    /// Quoting makes any name one word, but a name can still be an option to the tool,
    /// or look like something it is not. Those are listed and not run.
    public var isSafe: Bool {
        arguments.allSatisfy { word in
            !word.isEmpty && word.unicodeScalars.count <= 200 && !word.unicodeScalars.contains(where: SmallFile.isTricky)
        } && !(arguments.last ?? "-").hasPrefix("-")
    }

    static func all(in folder: String, stacks: [Stack]) -> [RunCommand] {
        let names = Set(TreeWalker.entries(of: folder).map(\.name))
        func usual(_ lines: [String], _ source: String) -> [RunCommand] {
            lines.map { RunCommand($0.split(separator: " ").map(String.init), in: folder, source: source) }
        }
        return stacks.flatMap { stack -> [RunCommand] in
            switch stack.family {
            case .node:
                return scripts(inPackageFile: SmallFile.text(folder + "/package.json") ?? "").map { name, body in
                    RunCommand([stack.tool ?? "npm", "run", name], in: folder, detail: body, source: "package.json")
                }
            case .make:
                let file = ["GNUmakefile", "makefile", "Makefile"].first(where: names.contains) ?? "Makefile"
                return targets(inMakefile: SmallFile.text(folder + "/" + file) ?? "").map { RunCommand(["make", $0], in: folder, source: file) }
            case .just:
                let file = ["justfile", "Justfile", ".justfile"].first(where: names.contains) ?? "justfile"
                return recipes(inJustfile: SmallFile.text(folder + "/" + file) ?? "").map { RunCommand(["just", $0], in: folder, source: file) }
            case .swift:
                return names.contains("Package.swift") ? usual(["swift build", "swift run", "swift test"], "Swift") : []
            case .rust: return usual(["cargo build", "cargo run", "cargo test"], "Cargo")
            case .go: return usual((names.contains("main.go") ? ["go run ."] : []) + ["go build ./...", "go test ./..."], "Go")
            case .java:
                if stack.tool == "Maven" { return usual((names.contains("mvnw") ? ["./mvnw"] : ["mvn"]).flatMap { [$0 + " package", $0 + " test"] }, "Maven") }
                return usual((names.contains("gradlew") ? ["./gradlew"] : ["gradle"]).flatMap { [$0 + " build", $0 + " test"] }, "Gradle")
            case .python: return names.contains("manage.py") ? usual(["python3 manage.py runserver", "python3 manage.py test"], "Django") : []
            case .ruby: return names.contains("Rakefile") ? usual(["bundle exec rake"], "Ruby") : []
            case .dotnet: return usual(["dotnet build", "dotnet run", "dotnet test"], ".NET")
            case .docker: return usual(["docker compose up", "docker compose down"], "Docker Compose")
            }
        }
    }

    /// In the order they are written, which is the order their author finds useful.
    static func scripts(inPackageFile text: String) -> [(name: String, body: String)] {
        guard let object = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any],
              let scripts = object["scripts"] as? [String: Any] else { return [] }
        // JSON objects have no order, so go by where each name is written.
        let from = text.range(of: "\"scripts\"")?.upperBound ?? text.startIndex
        struct Found { let name: String, body: String, place: String.Index }
        var found: [Found] = []
        for (name, body) in scripts {
            guard let body = body as? String else { continue }
            found.append(Found(name: name, body: body, place: text.range(of: "\"\(name)\"", range: from..<text.endIndex)?.lowerBound ?? text.endIndex))
        }
        found.sort { (a: Found, b: Found) -> Bool in a.place != b.place ? a.place < b.place : a.name < b.name }
        return found.prefix(60).map { ($0.name, $0.body) }
    }

    /// Plain names only: make reads `A=b` as a setting, and `%` as a pattern.
    static func targets(inMakefile text: String) -> [String] {
        var found: [String] = []
        for line in text.split(whereSeparator: \.isNewline) {
            guard let match = line.firstMatch(of: /^([A-Za-z0-9_][A-Za-z0-9_.\/ -]*?)\s*::?(?![:=])/) else { continue }
            for name in match.1.split(separator: " ") where !name.hasPrefix("-") && !found.contains(String(name)) && !name.contains(".") { found.append(String(name)) }
        }
        return Array(found.prefix(60))
    }

    /// Recipes that need no arguments and are not private.
    static func recipes(inJustfile text: String) -> [String] {
        var found: [String] = [], isPrivate = false
        for line in text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
            if line.hasPrefix("[") { isPrivate = isPrivate || line.contains("private"); continue }
            defer { if !line.isEmpty, !line.hasPrefix("#") { isPrivate = false } }
            guard let match = line.firstMatch(of: /^@?([A-Za-z][A-Za-z0-9_-]*)((?:\s+[^:]*)?):(?!=)/) else { continue }
            let needsArgument = match.2.split(separator: " ").contains { !$0.contains("=") && !$0.hasPrefix("*") }
            if !isPrivate, !needsArgument, !["alias", "set", "export", "import", "mod"].contains(String(match.1)) { found.append(String(match.1)) }
        }
        return Array(found.prefix(60))
    }
}
