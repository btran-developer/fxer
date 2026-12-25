import Foundation

/// Emptying the Trash: the one thing FXer does that can't be undone.
///
/// FXer deletes nothing itself. It asks Finder, which empties the Trash of every disk and of iCloud, and which macOS
/// lets do it. That takes one permission, to control Finder, which macOS asks for the first time. Reading the Trash
/// without Finder would take Full Disk Access, which opens everything on the Mac: far more than this is worth.
///
/// The way through is always the same, and the types leave no other: `look`, a `Question` that a person answers with
/// yes, and `empty` with that `Consent`.
public struct EmptyTrash: Sendable {
    public struct Contents: Sendable, Equatable {
        public let count: Int
        /// What is known. Finder doesn't always know the size of a folder.
        public let size: Int64
        public let isSizeComplete: Bool
        /// Finder is set to ask as well, so there will be a second question.
        public let finderAsksToo: Bool
        /// The size of each item as Finder wrote it, by its address. Nil when there are too many, or Finder didn't say.
        var items: [String: String]? = nil

        /// Whether anything is in here that was not in `agreed`. Items that are gone are no reason to ask again.
        func hasMore(than agreed: Contents) -> Bool {
            guard let items, let known = agreed.items else {
                // Fewer could still be others, so without the items any difference counts.
                return count != agreed.count || size != agreed.size || isSizeComplete != agreed.isSizeComplete
            }
            let unknown = "missing value"
            return items.contains { place, size in
                guard let before = known[place] else { return true }
                // Finder may have worked out the size of a folder meanwhile.
                return before != size && before != unknown && size != unknown
            }
        }
    }

    public struct Question: Sendable, Equatable {
        public enum Button: Sendable, Equatable { case cancel, empty }

        public let contents: Contents
        /// It was answered already, but the Trash is not as it was then.
        var isAgain = false
        public let title = "Empty the Trash?"
        /// Return and Escape both do this. Emptying takes a click, or Tab and Space.
        public let defaultButton = Button.cancel
        public let emptyTitle = "Empty Trash"

        public var message: String {
            let items = contents.count == 1 ? "1 item" : "\(contents.count.formatted()) items"
            let size = contents.size.formatted(.byteCount(style: .file))
            let amount = contents.size == 0 && !contents.isSizeComplete ? "" : contents.isSizeComplete ? " (\(size))" : " (at least \(size))"
            return (isAgain ? "Something else is in the Trash now. " : "") + "\(items)\(amount) will be deleted for good. This can’t be undone, and Undo can’t bring back what you put in the Trash."
                + (contents.finderAsksToo ? " Finder will ask once more." : "")
        }

        /// Only from the answer of a person, never from a shortcut or a setting.
        public func answered(_ button: Button) -> Consent? { button == .empty ? Consent(contents: contents) : nil }
    }

    /// Proof that somebody was asked, and about what.
    public struct Consent: Sendable, Equatable { let contents: Contents }

    public enum Outcome: Sendable, Equatable {
        case empty
        /// Some stayed, for example because they are locked or in use. The first few by name.
        case stayed(count: Int, names: [String])

        public var message: String? {
            guard case .stayed(let count, let names) = self else { return nil }
            let list = names.map { "“\($0)”" }.joined(separator: ", ")
            return "\(count == 1 ? "1 item is" : "\(count.formatted()) items are") still in the Trash: \(list)\(count > names.count ? " and more" : ""). They may be locked or in use."
        }
    }

    public enum Failure: Error, Equatable, Sendable {
        /// macOS, or the person, did not let FXer control Finder.
        case notAllowed
        case cancelled
        /// More is in there now than was agreed to. Ask again, with these numbers.
        case changed(Contents)
        case failed(String)

        public var message: String {
            switch self {
            case .notAllowed: "FXer may not ask Finder to empty the Trash. You can allow it in System Settings, under Privacy & Security ▸ Automation ▸ FXer ▸ Finder. Or empty the Trash in Finder."
            case .cancelled: "Cancelled. Nothing was deleted."
            case .changed: "Something else was put in the Trash meanwhile. Nothing was deleted."
            case .failed(let why): "Finder did not empty the Trash: \(why)"
            }
        }
    }

    public struct Reply: Sendable {
        let status: Int32, output: String, errors: String
        package init(status: Int32, output: String, errors: String) { (self.status, self.output, self.errors) = (status, output, errors) }
    }

    /// Gives Finder one of the scripts below. Tests bring a pretend Finder, and nothing else ever reaches the real one from there.
    let finder: @Sendable (String) throws -> Reply

    package init(finder: @escaping @Sendable (String) throws -> Reply) { self.finder = finder }

    public static let system = EmptyTrash(finder: askFinder)

    /// Blocking. The first time, macOS asks for permission here, so only call it when somebody chose Empty Trash.
    public func look() throws -> Contents {
        let lines = try ask(Self.lookScript).split(separator: "\n", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
        guard lines.count >= 4, let count = Int(lines[0]), let unknown = Int(lines[3]),
              // Large numbers come in the way of the country: `1,2E+9`.
              let kilobytes = Double(lines[2].replacing(",", with: ".")), kilobytes.isFinite, kilobytes >= 0, kilobytes < 1e15 else { throw Failure.failed("its answer made no sense.") }
        // Then the sizes, one a line, and as many addresses.
        let details = lines.dropFirst(4).filter { !$0.isEmpty }
        let items = details.count == count * 2 ? Dictionary(zip(details.suffix(count), details.prefix(count)), uniquingKeysWith: { $0 + " " + $1 }) : nil
        return Contents(count: count, size: Int64((kilobytes * 1024).rounded()), isSizeComplete: unknown == 0, finderAsksToo: lines[1] == "true", items: items?.count == count ? items : nil)
    }

    /// Nil when there is nothing to ask about.
    public func question(about contents: Contents, again: Bool = false) -> Question? { contents.count > 0 ? Question(contents: contents, isAgain: again) : nil }

    /// Blocking, for as long as Finder takes. Can't be stopped once it has begun: Finder would go on.
    public func empty(_ consent: Consent) throws -> Outcome {
        let now = try look()
        if now.count == 0 { return .empty }
        if now.hasMore(than: consent.contents) { throw Failure.changed(now) }
        _ = try ask(Self.emptyScript)
        // What Finder says is one thing. What is still there is another.
        let left = try ask(Self.namesScript).split(separator: "\n", omittingEmptySubsequences: true).map(String.init)
        guard let count = left.first.flatMap({ Int($0) }) else { throw Failure.failed("it does not say what is left.") }
        return count == 0 ? .empty : .stayed(count: count, names: left.dropFirst().map { SmallFile.displayable($0, limit: 80) })
    }

    private func ask(_ script: String) throws -> String {
        let reply = try finder(script)
        if reply.status == 0 { return reply.output }
        if reply.errors.contains("(-1743)") || reply.errors.contains("(-1744)") { throw Failure.notAllowed }
        if reply.errors.contains("(-128)") { throw Failure.cancelled }
        throw Failure.failed(SmallFile.displayable(reply.errors.trimmingCharacters(in: .whitespacesAndNewlines), limit: 200))
    }

    // MARK: The scripts

    // Fixed texts: no name of a file ever becomes part of one.

    package static let lookScript = """
    tell application "Finder"
        with timeout of 120 seconds
            set found to count items of trash
            set asks to warns before emptying of trash
            set total to 0
            set unknown to 0
            set details to ""
            if found > 0 then
                try
                    if found > 3000 then error "too many"
                    set sizes to size of items of trash
                    if class of sizes is not list then set sizes to {sizes}
                    repeat with one in sizes
                        if contents of one is missing value then
                            set unknown to unknown + 1
                        else
                            set total to total + one
                        end if
                    end repeat
                on error
                    set unknown to found
                end try
                try
                    if found > 3000 then error "too many"
                    set places to URL of items of trash
                    if class of places is not list then set places to {places}
                    set AppleScript's text item delimiters to linefeed
                    set details to linefeed & (sizes as text) & linefeed & (places as text)
                end try
            end if
        end timeout
    end tell
    set kilobytes to total / 1024
    return (found as text) & linefeed & (asks as text) & linefeed & (kilobytes as text) & linefeed & (unknown as text) & details
    """

    package static let emptyScript = """
    tell application "Finder"
        with timeout of 86400 seconds
            empty trash
        end timeout
    end tell
    """

    package static let namesScript = """
    set answer to ""
    tell application "Finder"
        with timeout of 120 seconds
            set found to count items of trash
            set answer to (found as text)
            set shown to found
            if shown > 5 then set shown to 5
            repeat with place from 1 to shown
                set answer to answer & linefeed & (name of item place of trash)
            end repeat
        end timeout
    end tell
    return answer
    """

    private static func askFinder(_ script: String) throws -> Reply {
        do {
            let output = try Disk.unnamedFile()
            defer { close(output) }
            let result = try ToolRun.run("/usr/bin/osascript", ["-e", script], output: output, control: OperationControl())
            return Reply(status: result.status, output: Disk.text(of: output), errors: result.errors)
        } catch let error as OperationError { throw Failure.failed(error.message) }
    }
}
