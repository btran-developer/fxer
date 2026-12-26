/// One of several apps or agents, as somebody chose it. What was chosen stays the choice while it can't be found: it may be back tomorrow.
public struct Choice: Equatable, Sendable {
    public struct Option: Equatable, Sendable, Identifiable {
        public let id: String, name: String

        public init(id: String, name: String) { (self.id, self.name) = (id, name) }
    }

    /// Those that are there, best first.
    public let found: [Option]
    public let chosen: Option?

    public init(found: [Option], chosen: Option?) { (self.found, self.chosen) = (found, chosen) }

    /// The chosen one, or else what stands in for it.
    public var used: Option? { found.first { $0.id == chosen?.id } ?? found.first }

    public var isMissing: Bool { chosen.map { one in !found.contains { $0.id == one.id } } ?? false }

    /// What to pick from: the chosen one is on the list also when it is missing.
    public var options: [Option] { isMissing ? [chosen!] + found : found }

    /// What is picked now, or empty when there is nothing.
    public var picked: String { (chosen ?? used)?.id ?? "" }

    /// Said below the choice when something else is used than what was chosen.
    public var words: String? {
        guard isMissing, let chosen else { return nil }
        return used.map { "\(chosen.name) wasn’t found, so \($0.name) is used until it is back." } ?? "\(chosen.name) wasn’t found."
    }
}
