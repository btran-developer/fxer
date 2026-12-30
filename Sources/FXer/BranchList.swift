import AppKit
import FXCore

/// Every branch, here and as last fetched, the latest first, to search by typing. For the branch to look at, and for the one that it goes into.
final class BranchList: SearchPanel {
    enum Purpose { case branch, target }
    /// What each branch is besides its name.
    struct Places {
        /// The one checked out in this folder.
        var here: String?
        /// The worktrees that have others, by the branch's reference.
        var elsewhere: [String: String] = [:]
        /// The one on show already.
        var shown: String?
        var fetched: Date?
    }
    enum Row: Equatable { case heading(String), branch(Branch) }

    var onPick: ((Branch) -> Void)?
    private(set) var purpose = Purpose.branch
    private var all = Branches.none, places = Places()
    /// Until git has told them.
    private(set) var isReading = false
    private(set) var rows: [Row] = []

    init() { super.init("Branches", placeholder: "Branch", hints: "↩ Review    esc Close") }

    /// The list comes a moment later, by `fill`.
    func show(_ purpose: Purpose, over window: NSWindow) {
        begin(purpose)
        show(over: window)
    }

    /// Without the window, which a test doesn't show.
    func begin(_ purpose: Purpose) {
        self.purpose = purpose
        ask(purpose == .branch ? "Branch" : "Branch that it goes into")
        hints.stringValue = purpose == .branch ? "↩ Review    esc Close" : "↩ Choose    esc Close"
        (all, places, isReading) = (.none, Places(), true)
        field.stringValue = ""
        search()
    }

    /// - Parameter branches: nil when git gave no answer.
    func fill(_ branches: Branches?, _ places: Places) {
        (all, self.places, isReading) = (branches ?? .none, places, false)
        search()
        if branches == nil { status.stringValue = "Git gave no answer" }
    }

    /// Every word somewhere in the name, or in that of the one who wrote the last commit.
    override func search() {
        let words = field.stringValue.split(separator: " ")
        func found(_ branches: [Branch]) -> [Row] {
            branches.filter { branch in
                words.allSatisfy { word in [branch.title, branch.author].contains { $0.range(of: word, options: [.caseInsensitive, .diacriticInsensitive]) != nil } }
            }.map(Row.branch)
        }
        rows = []
        // One that was removed can have left branches behind.
        let known = all.remotes + Set(all.all.compactMap(\Branch.remote)).subtracting(all.remotes).sorted()
        for (title, branches) in [("On This Mac", all.local)] + known.map({ ("On " + SmallFile.displayable($0), all.of($0)) }) {
            let found = found(branches)
            if !found.isEmpty { rows += [.heading(title)] + found }
        }
        status.stringValue = isReading ? "Reading the branches…" : !all.all.isEmpty && rows.isEmpty ? "No branch is called that" : Self.age(places.fetched, hasRemote: !all.remotes.isEmpty)
        // Return goes to another one than what is on show.
        reload(selecting: rows.firstIndex { if case .branch(let branch) = $0 { branch.reference != places.shown } else { false } } ?? rows.indices.last)
    }

    /// How old the branches of a remote are.
    static func age(_ fetched: Date?, hasRemote: Bool) -> String {
        guard hasRemote else { return "Only branches of this Mac: there is no remote" }
        return fetched.map { "As of the last fetch, " + $0.formatted(.relative(presentation: .named)) } ?? "As of when it was cloned"
    }

    // MARK: Rows

    override var rowCount: Int { rows.count }
    override func isSelectable(_ row: Int) -> Bool { if case .heading = rows[row] { false } else { true } }
    override func height(ofRow row: Int) -> CGFloat { isSelectable(row) ? 32 : 26 }

    override func choose(_ row: Int) {
        guard case .branch(let branch) = rows[row] else { return }
        close()
        onPick?(branch)
    }

    override func view(ofRow row: Int) -> NSView? {
        switch rows[row] {
        case .heading(let title):
            let cell = table.makeView(withIdentifier: PaletteHeaderCell.id, owner: nil) as? PaletteHeaderCell ?? PaletteHeaderCell()
            cell.label.stringValue = title
            return cell
        case .branch(let branch):
            let cell = cell, name = SmallFile.displayable(branch.title), when = branch.date.formatted(.relative(presentation: .named))
            let place = branch.reference == places.here ? "you are here" : places.elsewhere[branch.reference].map { "in the worktree " + SmallFile.displayable($0) } ?? ""
            let author = SmallFile.displayable(branch.author)
            cell.show(name, detail: place, trailing: branch.remote == nil || author.isEmpty ? when : PathFormats.shortened(author, to: 28) + "  ·  " + when, isTicked: branch.reference == places.shown,
                      help: name + "\nLast commit \(when) by \(author)" + (place.isEmpty ? "" : "\n" + place.prefix(1).uppercased() + place.dropFirst()))
            return cell
        }
    }
}
