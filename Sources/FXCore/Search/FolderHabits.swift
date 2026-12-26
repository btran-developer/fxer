import Foundation

/// Which folders someone goes to, by how often and how lately. Stays on this Mac.
public struct FolderHabits: Codable, Sendable, Equatable {
    struct Habit: Codable, Sendable, Equatable {
        var visits: Double
        var last: Date
    }

    private(set) var habits: [String: Habit] = [:]
    private static let halfLife: TimeInterval = 7 * 86_400

    public init() {}

    public mutating func visit(_ path: String, at now: Date = .now) {
        habits[path] = Habit(visits: weight(path, now) + 1, last: now)
        if habits.count > 300, let least = habits.min(by: { weight($0.key, now) < weight($1.key, now) }) { habits[least.key] = nil }
    }

    public mutating func forget(_ path: String) { habits[path] = nil }

    /// When something in each of these folders was last on show. Of folders in one another, only the inner one counts.
    public func lastVisits(in folders: [String]) -> [String: Date] {
        let known = Set(folders)
        var found: [String: Date] = [:]
        for (path, habit) in habits {
            guard let folder = sequence(first: path, next: { PathTools.parent(of: $0) }).first(where: known.contains) else { continue }
            found[folder] = max(found[folder] ?? .distantPast, habit.last)
        }
        return found
    }

    /// Each visit counts half as much after a week.
    private func weight(_ path: String, _ now: Date) -> Double {
        guard let habit = habits[path] else { return 0 }
        return habit.visits * pow(0.5, max(0, now.timeIntervalSince(habit.last)) / Self.halfLife)
    }

    public func ranked(at now: Date = .now) -> [String] {
        habits.keys.map { ($0, weight($0, now)) }.sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0 < $1.0 }.map(\.0)
    }

    /// Folders whose name matches, favourites first among about equal matches.
    public func search(_ query: String, limit: Int = 5, at now: Date = .now) -> [String] {
        let paths = ranked(at: now), letters = query.utf8.count
        return FuzzyIndex(paths).search(query, limit: 40)
            // These are listed above everything else, so a loose match would be in the way. Over the way to a folder there are
            // many letters, and some fit by accident: there, nearly all of them must begin a name or stand together.
            .filter { $0.score % FuzzyIndex.inName >= letters * ($0.score >= FuzzyIndex.inName ? 18 : 26) }
            .map { (paths[$0.index], Double($0.score) + 25 * log2(1 + weight(paths[$0.index], now))) }
            .sorted { $0.1 > $1.1 }.prefix(limit).map(\.0)
    }
}
