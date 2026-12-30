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
        /// Where merge requests can come from, and those that are here already.
        var remotes = ForgeRemotes.none
        var requests: [ForgeRequest] = []
        /// The remote that a merge request is on, whose branches are all that it can go into.
        var only: String?
        /// The branch that somebody is on, and the server's main one.
        var name: String?, main: String?
    }
    enum Row: Equatable {
        case heading(String), branch(Branch)
        /// Not here yet, and what would happen. Only this one goes online.
        case fetch(ForgeWish), words(String)
        case request(ForgeRequest)
    }
    enum Choice { case branch(Branch), request(ForgeRequest), fetch(ForgeWish) }

    var onPick: ((Choice) -> Void)?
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
        ask(purpose == .branch ? "Branch, or an MR’s number or link" : "Branch that it goes into")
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

    /// Every word somewhere in the name, or in that of the one who wrote the last commit. A number or a link means a merge request.
    override func search() {
        let text = field.stringValue, words = text.split(separator: " ")
        func has(_ names: [String]) -> Bool { words.allSatisfy { word in names.contains { $0.range(of: word, options: [.caseInsensitive, .diacriticInsensitive]) != nil } } }
        rows = []
        var asked: ForgeText?, refusal: String?
        if purpose == .branch, !isReading, let meant = ForgeText(text) {
            asked = meant
            switch places.remotes.wish(meant) {
            case .success(let wish):
                rows += [.fetch(wish), .words("Git gets it with the sign-in it already has on this Mac."), .words(ForgeWish.staying(on: places.name))]
                // Already here, to see it without the network.
                rows += places.requests.filter { $0.number == wish.number && $0.remote == wish.remote }.map(Row.request)
            case .failure(let reason): refusal = reason.text
            }
        }
        if case .link = asked {} else {
            let requests = purpose == .branch ? places.requests.filter { !rows.contains(.request($0)) && has([$0.title, $0.author ?? ""]) } : []
            // One that was removed can have left branches behind.
            let known = all.remotes + Set(all.all.compactMap(\Branch.remote)).subtracting(all.remotes).sorted()
            for (title, found) in [("On This Mac", all.local.map(Row.branch)), ("Fetched", requests.map(Row.request))] + known.map({ ("On " + SmallFile.displayable($0), all.of($0).map(Row.branch)) }) {
                let left = found.filter { if case .branch(let branch) = $0 { has([branch.title, branch.author]) && (places.only == nil || branch.remote == places.only) } else { true } }
                if !left.isEmpty { rows += [.heading(title)] + left }
            }
        }
        status.stringValue = isReading ? "Reading the branches…" : refusal ?? (!all.all.isEmpty && rows.isEmpty ? "No branch is called that" : Self.age(places.fetched, hasRemote: !all.remotes.isEmpty))
        status.toolTip = status.stringValue
        // Return goes to another one than what is on show.
        reload(selecting: rows.indices.first { isSelectable($0) && !isShown(rows[$0]) } ?? rows.indices.last { isSelectable($0) })
        showHints()
    }

    private func isShown(_ row: Row) -> Bool {
        switch row {
        case .branch(let branch): branch.reference == places.shown
        case .request(let request): request.key == places.shown
        default: false
        }
    }

    /// What the keys do with the row that is chosen.
    private func showHints() {
        let row = rows.indices.contains(table.selectedRow) ? rows[table.selectedRow] : nil
        hints.stringValue = switch row {
        case _ where purpose == .target: "↩ Choose    esc Close"
        case .fetch: "↩ Fetch and Review    esc Close"
        case .request: "↩ Review    ⌘R Fetch Again    esc Close"
        default: "↩ Review    esc Close"
        }
    }

    func tableViewSelectionDidChange(_ notification: Notification) { showHints() }

    /// ⌘R fetches a merge request again, before the menu bar takes it for something else.
    override func takesKey(_ event: NSEvent) -> Bool {
        guard event.modifierFlags.intersection([.command, .shift, .option, .control]) == .command, event.charactersIgnoringModifiers == "r" else { return false }
        guard rows.indices.contains(table.selectedRow) else { return true }
        switch rows[table.selectedRow] {
        case .fetch(let wish): finish(.fetch(wish))
        case .request(let request): finish(.fetch(request.wish))
        default: NSSound.beep()
        }
        return true
    }

    private func finish(_ choice: Choice) {
        close()
        onPick?(choice)
    }

    /// How old the branches of a remote are.
    static func age(_ fetched: Date?, hasRemote: Bool) -> String {
        guard hasRemote else { return "Only branches of this Mac: there is no remote" }
        return fetched.map { "As of the last fetch, " + $0.formatted(.relative(presentation: .named)) } ?? "As of when it was cloned"
    }

    // MARK: Rows

    override var rowCount: Int { rows.count }
    override func isSelectable(_ row: Int) -> Bool { switch rows[row] { case .heading, .words: false; default: true } }
    override func height(ofRow row: Int) -> CGFloat { switch rows[row] { case .heading: 26; case .words: 20; default: 32 } }

    override func choose(_ row: Int) {
        switch rows[row] {
        case .branch(let branch): finish(.branch(branch))
        case .request(let request): finish(.request(request))
        case .fetch(let wish): finish(.fetch(wish))
        case .heading, .words: break
        }
    }

    override func view(ofRow row: Int) -> NSView? {
        switch rows[row] {
        case .heading(let title):
            let cell = table.makeView(withIdentifier: PaletteHeaderCell.id, owner: nil) as? PaletteHeaderCell ?? PaletteHeaderCell()
            cell.label.stringValue = title
            return cell
        case .words(let text):
            let cell = table.makeView(withIdentifier: PaletteWordsCell.id, owner: nil) as? PaletteWordsCell ?? PaletteWordsCell()
            cell.label.stringValue = text
            cell.toolTip = text
            return cell
        case .fetch(let wish):
            let cell = cell, from = "from " + SmallFile.displayable(wish.remote), into = places.main.map { "into " + SmallFile.displayable($0) } ?? ""
            cell.show("Fetch and review \(wish.title)", detail: from, trailing: into, isTicked: false, help: "Fetch and review \(wish.title) \(from) \(into)")
            return cell
        case .request(let request):
            let cell = cell, when = request.fetched.formatted(.relative(presentation: .named)), author = SmallFile.displayable(request.author ?? "")
            cell.show(request.title, detail: "from " + SmallFile.displayable(request.remote), trailing: (author.isEmpty ? "" : PathFormats.shortened(author, to: 28) + "  ·  ") + "fetched " + when, isTicked: request.key == places.shown,
                      help: "\(request.title) as fetched \(when)")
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
