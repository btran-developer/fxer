import Foundation

/// A merge request of GitLab or a pull request of GitHub.
public enum ForgeKind: String, Sendable, Codable {
    case merge, pull

    public var word: String { self == .merge ? "MR" : "PR" }
    public var section: ChangeSection { self == .merge ? .inMergeRequest : .inPullRequest }
    /// Where the server keeps its last commit.
    func reference(_ number: Int) -> String { self == .merge ? "refs/merge-requests/\(number)/head" : "refs/pull/\(number)/head" }
}

/// What somebody typed or pasted into the list of branches, when it isn't a branch.
public enum ForgeText: Equatable, Sendable {
    /// `128`, `#128` or `!128`.
    case number(Int)
    case link(host: String, path: String, kind: ForgeKind, number: Int)

    /// Nil for any other text. A link can end in anything, such as `/files` or `#note_12`.
    public init?(_ text: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let match = text.wholeMatch(of: /[#!]?([0-9]{1,9})/), let number = Int(match.1), number > 0 {
            self = .number(number)
        } else if let match = text.wholeMatch(of: /(?i)(?:https?:\/\/)?(?:[^\/@\s]*@)?([a-z0-9][a-z0-9.-]*)(?::[0-9]{1,5})?\/([^\s?#]+?)\/(?:(pull|pulls)|(?:-\/)?merge_requests)\/([0-9]{1,9})(?:[\/?#]\S*)?/), let number = Int(match.4), number > 0 {
            let path = match.2.split(separator: "/", omittingEmptySubsequences: false)
            guard path.count >= 2, match.1.contains(".") || match.1.lowercased() == "localhost", path.allSatisfy({ $0.wholeMatch(of: /[A-Za-z0-9._~-]+/) != nil && $0 != "." && $0 != ".." }) else { return nil }
            self = .link(host: match.1.lowercased(), path: match.2.hasSuffix(".git") ? String(match.2.dropLast(4)) : String(match.2), kind: match.3 == nil ? .merge : .pull, number: number)
        } else {
            return nil
        }
    }
}

/// One to fetch: which, and from where.
public struct ForgeWish: Equatable, Sendable {
    public let number: Int
    /// What it is most likely. The server's answer decides.
    public let kind: ForgeKind
    /// The remote's name in the project.
    public let remote: String
    /// The branch that it goes into, if somebody chose one. Otherwise the server's main branch.
    public var into: String?

    public var title: String { "\(kind.word) \(number)" }

    public init(number: Int, kind: ForgeKind, remote: String, into: String? = nil) { (self.number, self.kind, self.remote, self.into) = (number, kind, remote, into) }

    /// What fetching leaves alone.
    /// - Parameter here: the branch that somebody is on.
    public static func staying(on here: String?) -> String { (here.map { "You stay on \(SmallFile.displayable($0)). " } ?? "") + "Your branches and files stay as they are." }

    /// Why there is none, in words for the person.
    public struct Refusal: Error, Equatable, Sendable { public let text: String }
}

/// The remotes of a project, as names and places. No address leaves here.
public struct ForgeRemotes: Equatable, Sendable {
    struct Remote: Equatable, Sendable { let name: String, place: RemoteAddress? }
    var all: [Remote]
    public static let none = ForgeRemotes(all: [])

    /// Blocking.
    public static func load(_ root: String) -> ForgeRemotes {
        guard let settings = RemoteSettings.read(Git(in: root, timeout: 20)) else { return .none }
        return ForgeRemotes(all: settings.remotes.map { Remote(name: $0.name, place: settings.place(of: $0.name)) })
    }

    /// For a number alone: upstream has the requests when origin is somebody's own copy.
    private var usual: Remote? { all.first { $0.name == "upstream" } ?? all.first { $0.name == "origin" } ?? all.first }

    public func wish(_ text: ForgeText) -> Result<ForgeWish, ForgeWish.Refusal> {
        guard let usual else { return .failure(.init(text: "This project has no remote to fetch from")) }
        switch text {
        case .number(let number):
            guard let place = usual.place else { return .failure(.init(text: "FXer fetches only by https or ssh, and \(usual.name) is reached another way")) }
            return .success(ForgeWish(number: number, kind: place.isGitHub ? .pull : .merge, remote: usual.name))
        case .link(let host, let path, let kind, let number):
            // The one that is used for a number first, when several are the same.
            if let found = ([usual] + all).first(where: { $0.place?.isMeant(by: host, path) == true }) { return .success(ForgeWish(number: number, kind: kind, remote: found.name)) }
            let own = Array(Set(all.compactMap(\.place?.path))).sorted()
            return .failure(.init(text: "This link is to \(path)" + (own.isEmpty ? ", and not to this project" : ", and this project is \(own.formatted(.list(type: .or).locale(Locale(identifier: "en_US"))))")))
        }
    }
}

/// One that was fetched, as FXer remembers it.
public struct ForgeRequest: Codable, Hashable, Sendable {
    public let kind: ForgeKind
    public let number: Int
    public var remote: String
    /// The server and the project there. No address and no sign-in.
    let repository: String
    /// The branch that it goes into, as the remote calls it.
    public var into: String
    public var fetched: Date
    public var opened: Date
    /// Who wrote most of it.
    public var author: String?

    public var title: String { "\(kind.word) \(number)" }
    public var wish: ForgeWish { ForgeWish(number: number, kind: kind, remote: remote, into: into) }
    /// The same one, whatever was found out about it since.
    public func isSame(_ other: ForgeRequest) -> Bool { key == other.key }
    /// A name for it that stays the same.
    public var key: String { "\(kind.rawValue)-\(number)-\(Self.mark(repository))" }

    var head: String { "refs/reviews/\(key)/head" }
    var goal: String { "refs/reviews/\(key)/into" }

    /// For a name that git takes, whatever the server is called.
    private static func mark(_ text: String) -> String { String(text.utf8.reduce(0xcbf2_9ce4_8422_2325 as UInt64) { ($0 ^ UInt64($1)) &* 0x100_0000_01b3 }, radix: 16) }
}
