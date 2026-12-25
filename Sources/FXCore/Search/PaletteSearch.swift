import Foundation

/// What Cmd-K finds for a text: places typed as paths, folders you use, files of the project, commands, and pages of the manual.
public struct PaletteSearch: Sendable {
    public struct Place: Sendable, Equatable {
        public let location: FileLocation
        public let isFolder: Bool

        public init(location: FileLocation, isFolder: Bool) {
            self.location = location
            self.isFolder = isFolder
        }
    }

    public struct Results: Sendable, Equatable {
        /// What the text says as a path, then what it could be completed to.
        public var places: [Place] = []
        /// The path that was typed, when nothing is there.
        public var missing: String?
        public var folders: [String] = []
        public var files: [Place] = []
        public var commands: [Int] = []
        /// Places in the manual's `topics`.
        public var manual: [Int] = []
        /// The text asks how something is done, so the manual's answer comes first.
        public var isQuestion = false
        public init() {}
    }

    private let folder: String
    private let habits: FolderHabits
    private let index: FileIndex?
    private let commands: FuzzyIndex
    private let home: String
    private let manual: Manual?

    public init(folder: String, habits: FolderHabits, index: FileIndex?, commands: [String], manual: Manual? = nil, home: String = NSHomeDirectory()) {
        self.folder = folder
        self.habits = habits
        self.index = index
        self.commands = FuzzyIndex(commands)
        self.home = home
        self.manual = manual
    }

    /// Blocking: may look at the disk.
    public func run(_ text: String, isCancelled: @Sendable () -> Bool = { false }) -> Results {
        var results = Results()
        let query = text.trimmingCharacters(in: .whitespaces)
        if query.isEmpty {
            results.folders = Array(habits.ranked().filter { $0 != folder }.prefix(6))
            results.commands = Array(commands.names.indices)
            return results
        }
        // Commands only, a habit from code editors.
        if query.hasPrefix(">") {
            let rest = query.dropFirst().trimmingCharacters(in: .whitespaces)
            results.commands = rest.isEmpty ? Array(commands.names.indices) : commands.search(rest, limit: 100).map(\.index)
            return results
        }

        if query.hasPrefix("?") {
            let rest = query.dropFirst().trimmingCharacters(in: .whitespaces)
            if let manual { results.manual = rest.isEmpty ? Array(manual.topics.indices) : manual.search(rest, inText: true) }
            return results
        }

        var fileQuery = query, line: Int?, column: Int?
        if FileLocation.looksLikePath(query) {
            // Compilers print paths from the project's root, whichever folder is on show.
            let bases = [folder] + (index.map { [$0.root] } ?? []).filter { $0 != folder }
            let readings = bases.flatMap { FileLocation.readings(of: query, relativeTo: $0, home: home) }
            if let found = readings.first(where: { Disk.exists($0.path) }) { results.places = [place(found)] }
            if isCancelled() { return results }
            let known = Set(results.places.map(\.location.path))
            results.places += completions(of: query).filter { !known.contains($0.location.path) }

            let isAbsolute = "/~\"'".contains(query.first!) || query.lowercased().hasPrefix("file://")
            if results.places.isEmpty { results.missing = readings.first { $0.line != nil }?.path ?? readings.first?.path }
            if isAbsolute { return results }
            if let match = query.wholeMatch(of: /(.+?):(\d{1,9})(?::(\d{1,9}))?:?/) {
                fileQuery = String(match.1)
                line = Int(match.2)
                column = match.3.flatMap { Int($0) }
            }
        }

        results.folders = habits.search(fileQuery, limit: 5).filter { $0 != folder }.prefix(4).map(\.self)
        results.commands = commands.search(query, limit: 20).map(\.index)
        // `what changed` is the beginning of a command and not a question.
        results.isQuestion = Manual.isQuestion(query) && !commands.names.contains { $0.lowercased().hasPrefix(query.lowercased()) }
        // Two letters begin too many words.
        if let manual, query.count > 2 { results.manual = manual.search(query, inText: results.isQuestion, limit: 3) }
        let taken = Set(results.folders + results.places.map(\.location.path))
        results.files = (index?.search(fileQuery, limit: 60, isCancelled: isCancelled) ?? []).lazy
            .filter { !taken.contains($0.path) }.prefix(results.commands.isEmpty && results.manual.isEmpty ? 40 : 8)
            .map { Place(location: FileLocation(path: $0.path, line: $0.isFolder ? nil : line, column: $0.isFolder ? nil : column), isFolder: $0.isFolder) }
        if !results.files.isEmpty { results.missing = nil }
        // Better a page that only mentions it than nothing at all.
        if let manual, query.count > 2, results.manual.isEmpty, results.files.isEmpty, results.folders.isEmpty, results.places.isEmpty, results.missing == nil, results.commands.isEmpty {
            results.manual = manual.search(query, inText: true, limit: 5)
        }
        return results
    }

    private func place(_ location: FileLocation) -> Place {
        let isFolder = FolderReader.item(at: location.path)?.isFolder ?? (location.path == "/")
        return Place(location: isFolder ? FileLocation(path: location.path) : location, isFolder: isFolder)
    }

    /// Like Tab in a shell: what begins with the last part of the path.
    private func completions(of query: String) -> [Place] {
        guard !query.hasPrefix("\""), !query.hasPrefix("'"), query != "~", query != "..",
              let path = PathTools.parse(query, relativeTo: folder, home: home) else { return [] }
        let isInside = query.hasSuffix("/")
        guard let parent = isInside ? path : PathTools.parent(of: path) else { return [] }
        let start = isInside ? "" : PathTools.name(of: path).lowercased()
        return TreeWalker.entries(of: parent)
            .filter { $0.name.lowercased().hasPrefix(start) && (start.hasPrefix(".") || !$0.name.hasPrefix(".")) }
            .sorted { $0.isFolder != $1.isFolder ? $0.isFolder : NaturalOrder.compare(.init($0.name), .init($1.name)) == .orderedAscending }
            .prefix(8).map { place(FileLocation(path: Disk.join(parent, $0.name))) }
    }
}
