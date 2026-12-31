import AppKit
import FXCore
import Quartz
import UniformTypeIdentifiers

/// What a file holds: code, rendered Markdown, a diff, or whatever Quick Look can show.
final class PreviewView: NSView {
    enum Content: Sendable {
        case text(PreviewText, isConflicted: Bool)
        case markdown(AttributedString, PreviewText)
        case diff(Diff, spans: [Highlighter.Span], PreviewText.Kind)
        case quickLook(URL)
        case archive(ArchiveListing)
        case picture(Data)
        case message(String, detail: String, symbol: String)
    }

    static let headingHeight: CGFloat = 37
    let heading = PreviewHeading()
    var title: NSTextField { heading.title }
    let mode = {
        let made = NSSegmentedControl(labels: ["Read", "Source"], trackingMode: .selectOne, target: nil, action: nil)
        made.selectedSegmentBezelColor = Theme.accent
        return made
    }()
    let wrap = NSButton()
    let fileComment = NSButton()
    let focus = FocusButton()
    let answerCard = AnswerCard()
    let notice = CutNotice()
    private var noticeHeight: NSLayoutConstraint!
    /// The file on show, for the notice's button.
    private(set) var shownPath: String?
    let code = CodeView()
    let archive = ArchiveView()
    let prose = CodeTextView(usingTextLayoutManager: false)
    private let proseScroll = QuietScrollView()
    private let message = NSTextField(wrappingLabelWithString: "")
    private let symbol = NSImageView()
    private let messageBox = NSStackView()
    private let picture = NSImageView()
    private var quickLook: QLPreviewView?
    private let body = NSView()
    private(set) var content: Content?
    private var shownKey: String?
    /// The one that is really there. While a file is still being read, that is the one before.
    private var keyOnShow: String?
    /// The file asked for is in a list of changes, which asks for it again whenever it has looked.
    private var isListed = false
    private var work: Task<Void, Never>?
    private var showsSource = false
    /// Then all its lines look added, as they would in a difference.
    private var isNew = false
    /// For comments: the lines on show, the folder they count from, and the file in it.
    private var lines: [ReviewComment.Line] = []
    private var subject: (root: String, path: String)?
    /// Discards some of the lines on show. The window does it, and tells `didDiscard` or `couldNotDiscard`.
    var onDiscard: ((LineDiscard.Wish) -> Void)?
    /// The change on show, its file, and the folder it counts from.
    private var source: (change: ChangedFile, path: String, root: String)?
    let discarded = DiscardedBar()
    /// The file that the bar below is about. It stays for one more, when that file has left the list.
    private var discardedPath: String?, bridgesNext = false
    /// In Check the Answers: the comment that this is about, and the rows to look at.
    private var answer: Answer?
    private var answerRows: AnswerRows?
    /// While it is of a branch.
    private var shownLines: ShownLines?
    /// The rows to look at, and the one that the comment is about. They differ when only something beside it changed.
    private typealias AnswerRows = (rows: ClosedRange<Int>, own: Int)
    /// Beside the columns, where the next column already shows what is in a folder.
    private let isColumn: Bool

    /// - Parameter isPanel: the bar shares its line with the close button.
    /// - Parameter isColumn: it begins below the toolbar already.
    init(isPanel: Bool = false, isColumn: Bool = false) {
        self.isColumn = isColumn
        super.init(frame: .zero)
        mode.controlSize = .small
        mode.selectedSegment = 0
        mode.target = self
        mode.action = #selector(modeChanged)
        wrap.image = NSImage(systemSymbolName: Theme.Icon.wrap, accessibilityDescription: "Wrap long lines")
        wrap.setButtonType(.pushOnPushOff)
        wrap.bezelStyle = .accessoryBarAction
        wrap.controlSize = .small
        wrap.toolTip = "Wrap long lines"
        wrap.setAccessibilityLabel("Wrap long lines")
        wrap.target = self
        wrap.action = #selector(wrapChanged)
        fileComment.setButtonType(.momentaryPushIn)
        fileComment.bezelStyle = .accessoryBarAction
        fileComment.controlSize = .small
        fileComment.imagePosition = .imageOnly
        fileComment.toolTip = "Comment on the whole file for your agent"
        fileComment.setAccessibilityLabel("Comment on the whole file")
        fileComment.target = self
        fileComment.action = #selector(commentOnFile)
        fileComment.isHidden = true
        notice.onOpen = { [weak self] in
            guard let path = self?.shownPath, let editor = Launcher.shared.preferred(.editor) else { return }
            Task { if await Launcher.shared.open([FileLocation(path: path)], in: editor) != nil { NSSound.beep() } }
        }
        let bar = NSStackView(views: [heading, fileComment, wrap, mode, focus])
        bar.spacing = 8
        let line = LineView()

        prose.isEditable = false
        prose.setRoom(NSSize(width: 18, height: 16))
        prose.backgroundColor = Theme.page
        prose.autoresizingMask = [.width]
        prose.isVerticallyResizable = true
        prose.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        prose.linkTextAttributes = [.foregroundColor: Theme.blue, .underlineStyle: NSUnderlineStyle.single.rawValue, .cursor: NSCursor.pointingHand]
        prose.setAccessibilityLabel("Preview")
        proseScroll.documentView = prose
        proseScroll.automaticallyAdjustsContentInsets = false

        symbol.symbolConfiguration = .init(pointSize: 28, weight: .light)
        symbol.contentTintColor = Theme.secondary
        message.alignment = .center
        message.isSelectable = false
        messageBox.orientation = .vertical
        messageBox.spacing = 10
        messageBox.setViews([symbol, message], in: .center)

        for view in [bar, line, notice, answerCard, body, discarded] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        // Smaller when it has to be, and never larger than it is.
        picture.imageScaling = .scaleProportionallyDown
        for way in [NSLayoutConstraint.Orientation.horizontal, .vertical] { picture.setContentCompressionResistancePriority(.init(1), for: way); picture.setContentHuggingPriority(.init(1), for: way) }
        picture.setAccessibilityLabel("Picture")
        for view in [code, archive, messageBox, picture] { fill(view) }
        // The code has its line numbers at the divider.
        fill(proseScroll, from: CodeTextView.clearance)
        let end = bar.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12)
        end.priority = .init(999)
        // However much was said, there is code to see.
        let half = answerCard.talk.heightAnchor.constraint(lessThanOrEqualTo: heightAnchor, multiplier: 0.42)
        half.priority = .init(800)
        noticeHeight = notice.heightAnchor.constraint(equalToConstant: 0)
        NSLayoutConstraint.activate([
            notice.topAnchor.constraint(equalTo: line.bottomAnchor), notice.leadingAnchor.constraint(equalTo: leadingAnchor), notice.trailingAnchor.constraint(equalTo: trailingAnchor), noticeHeight,
            heading.heightAnchor.constraint(equalTo: bar.heightAnchor), bar.topAnchor.constraint(equalTo: isPanel || isColumn ? topAnchor : safeAreaLayoutGuide.topAnchor), bar.heightAnchor.constraint(equalToConstant: isPanel ? 32 : Self.headingHeight),
            bar.leadingAnchor.constraint(equalTo: leadingAnchor, constant: isPanel ? 36 : 14), end,
            line.topAnchor.constraint(equalTo: bar.bottomAnchor), line.leadingAnchor.constraint(equalTo: leadingAnchor), line.trailingAnchor.constraint(equalTo: trailingAnchor),
            answerCard.topAnchor.constraint(equalTo: notice.bottomAnchor), answerCard.leadingAnchor.constraint(equalTo: leadingAnchor), answerCard.trailingAnchor.constraint(equalTo: trailingAnchor),
            body.topAnchor.constraint(equalTo: answerCard.bottomAnchor), body.leadingAnchor.constraint(equalTo: leadingAnchor),
            body.trailingAnchor.constraint(equalTo: trailingAnchor), body.bottomAnchor.constraint(equalTo: discarded.topAnchor),
            discarded.leadingAnchor.constraint(equalTo: leadingAnchor), discarded.trailingAnchor.constraint(equalTo: trailingAnchor), discarded.bottomAnchor.constraint(equalTo: bottomAnchor),
            message.widthAnchor.constraint(lessThanOrEqualToConstant: 260), half,
        ])
        NotificationCenter.default.addObserver(self, selector: #selector(markComments), name: Comments.didChange, object: nil)
        show(nil, in: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        Theme.page.setFill()
        bounds.fill()
    }

    private func fill(_ view: NSView, from start: CGFloat = 0) {
        view.translatesAutoresizingMaskIntoConstraints = false
        body.addSubview(view)
        NSLayoutConstraint.activate([
            view.topAnchor.constraint(equalTo: body.topAnchor), view.bottomAnchor.constraint(equalTo: body.bottomAnchor),
            view.leadingAnchor.constraint(equalTo: body.leadingAnchor, constant: start), view.trailingAnchor.constraint(equalTo: body.trailingAnchor),
        ])
    }

    // MARK: Showing

    /// - Parameters:
    ///   - root: the project's, for diffs.
    ///   - reviewed: the folder whose files can be commented on.
    ///   - away: what the comments are about instead, when that isn't in the folder.
    func show(_ item: FileItem?, in root: String?, count: Int = 1, reviewed: String? = nil, away: AwaySubject? = nil) {
        work?.cancel()
        // Until the new file is on show, nobody may comment on the one before under its name.
        var subject: (root: String, path: String)?
        if let item, let reviewed, let path = away == nil ? PathFormats.relative(item.path, to: reviewed) : item.change?.path { subject = (away?.key ?? reviewed, path) }
        if subject?.root != self.subject?.root || subject?.path != self.subject?.path { self.subject = nil }
        leaveDiscarded(for: item?.path)
        guard let item, count == 1 else {
            shownKey = nil
            source = nil
            title.stringValue = ""
            fileComment.isHidden = true
            show(nil, nil, in: nil)
            return display(.message(count > 1 ? "\(count) items selected" : "Nothing selected", detail: "", symbol: Theme.Icon.preview), keepsPlace: false)
        }
        // The same file is another matter in a list of changes, and in another branch or MR.
        // But not in another group of To Review: a file that is put in the place of another one is a deleted one for an instant.
        let isKept = item.change.map { [.newSince, .changedSince, .goneSince].contains($0.section) } == true
        let key = (isKept ? "kept:" : item.key) + item.path + (item.change == nil ? "" : "/change") + (away.map { "/" + $0.key } ?? ""), isSame = shownKey == key
        shownKey = key
        isListed = item.change != nil
        shownPath = item.path
        if isColumn, item.isFolder {
            title.stringValue = SmallFile.displayable(item.name)
            title.toolTip = item.path
            fileComment.isHidden = true
            show(nil, nil, in: nil)
            // A row that isn't from a list tells it a moment later.
            let when = item.modified == .distantPast ? "" : "Changed " + item.modified.formatted(.relative(presentation: .named))
            return display(.message(item.kind, detail: when, symbol: Theme.Icon.folder), keepsPlace: false)
        }
        let answer = item.change?.answer
        if !isSame {
            // Only the source has lines to look at and to comment on, and that is what a list of changes is for. A changed file shows its lines there, too.
            showsSource = answer.map { !$0.comment.isAboutFile } ?? (item.change != nil)
            mode.selectedSegment = showsSource ? 1 : 0
        }
        work = Task {
            let (content, rows, shown) = await withCheckedContinuation { continuation in
                DispatchQueue.global(qos: .userInitiated).async {
                    let content = Self.load(item, root: root)
                    // A comment has the numbers of the file in the folder, which can be another version.
                    let shown = item.change?.branch.flatMap { ShownLines($0, folder: away == nil ? item.path : nil) }
                    continuation.resume(returning: (content, Self.rows(of: item, in: content, reviewed), shown))
                }
            }
            guard !Task.isCancelled else { return }
            title.stringValue = SmallFile.displayable(item.name)
            title.toolTip = item.path
            self.subject = subject
            shownLines = shown
            isNew = item.change?.isWhollyNew == true
            source = item.change.flatMap { change in (change.kept == nil ? root : reviewed).map { (change, item.path, $0) } }
            fileComment.isHidden = subject == nil || item.isFolder
            fileComment.toolTip = away == nil ? "Comment on the whole file for your agent" : "Comment on the whole file"
            show(answer, rows, in: reviewed)
            // Asked for again, it can still be the first time that it is there.
            let isFirst = !isSame || keyOnShow != key
            display(content, keepsPlace: keyOnShow == key)
            keyOnShow = key
            // With a little of what is around them.
            if isFirst, let rows = rows?.rows, !code.isHidden { for row in [rows.upperBound + 4, rows.lowerBound - 3] { _ = code.reveal(min(max(row, 0), lines.count - 1)) } }
        }
    }

    /// Lets go of videos and other things Quick Look keeps running.
    func stop() {
        work?.cancel()
        quickLook?.close()
        quickLook?.removeFromSuperview()
        quickLook = nil
        shownKey = nil
        subject = nil
        source = nil
        discarded.hide()
        show(nil, nil, in: nil)
        code.onLines = nil
        code.whyNotOnLines = nil
    }

    private func show(_ answer: Answer?, _ rows: AnswerRows?, in root: String?) {
        (self.answer, answerRows) = (answer, rows)
        answerCard.show(answer, in: root)
    }

    @objc private func modeChanged() {
        showsSource = mode.selectedSegment == 1
        if let content { display(content, keepsPlace: false) }
    }

    @objc private func wrapChanged() {
        Settings.wrapsCode = wrap.state == .on
        if let content { display(content, keepsPlace: true) }
    }

    private func display(_ new: Content, keepsPlace: Bool) {
        content = new
        if case .message = new { keyOnShow = nil }
        lines = []
        var whyNot: String?
        var shown: NSView = messageBox, isMarkdown = false
        var facts: [String] = [], cut: String?
        switch new {
        case .markdown(let rendered, let source):
            isMarkdown = true
            if showsSource { fallthrough }
            func fill() { prose.textStorage?.setAttributedString(Markdown.render(rendered)) }
            if keepsPlace { prose.keepPlace(fill) } else {
                fill()
                proseScroll.contentView.scroll(to: .zero)
            }
            facts = source.notes
            shown = proseScroll
        case .text:
            let source: PreviewText, isConflicted: Bool
            switch new {
            case .text(let text, let conflict): (source, isConflicted) = (text, conflict)
            case .markdown(_, let text): (source, isConflicted) = (text, false)
            default: return
            }
            var lines = (1...source.lineCount).map { CodeView.Line(number: "\($0)", tint: isNew ? Theme.added : nil, sign: isNew ? "+" : nil) }
            if isConflicted {
                for (index, line) in source.text.split(separator: "\n", omittingEmptySubsequences: false).enumerated()
                where ["<<<<<<< ", "=======", ">>>>>>> ", "||||||| "].contains(where: line.hasPrefix) { lines[index].tint = Theme.red.withAlphaComponent(0.16) }
            }
            // A comment names lines of the file, and the agent looks for them there.
            if source.hasOwnLines { self.lines = ReviewComment.Line.all(in: source.text) } else { whyNot = "These aren’t the line numbers of the file. Use Comment on File instead (⌃⌘C)" }
            code.show(source.text, spans: source.spans, lines: lines, keepsPlace: keepsPlace)
            facts = isNew ? ["New", "+\(source.lineCount.formatted())"] + source.notes : [source.language.name, source.lineCount == 1 ? "1 line" : "\(source.lineCount.formatted()) lines"] + source.notes
            cut = source.part.map { "Only the first \($0.shown.formatted(.byteCount(style: .file))) of \($0.of.formatted(.byteCount(style: .file))) is shown" }
            shown = code
        case .diff(let diff, let spans, let kind):
            let lines = diff.lines.map { line in
                CodeView.Line(
                    old: line.old.map(String.init), number: line.new.map(String.init),
                    tint: line.kind == .added ? Theme.added : line.kind == .removed ? Theme.removed
                        : line.kind == .hunk ? Theme.wash : nil,
                    sign: line.kind == .added ? "+" : line.kind == .removed ? "−" : nil
                )
            }
            self.lines = diff.lines.map { .init(old: $0.old, new: $0.new, text: $0.text) }
            code.show(diff.lines.map(\.shown).joined(separator: "\n"), spans: spans, lines: lines, keepsPlace: keepsPlace, isGone: !diff.lines.contains { $0.new != nil }, changes: diff.changes, onDiscard: canDiscard(diff) ? { [weak self] in self?.discard($0) } : nil)
            facts = [kind.title, "+\(diff.added.formatted())  −\(diff.removed.formatted())"]
            if diff.isTruncated { cut = "Only the beginning of the difference is shown" }
            shown = code
        case .archive(let listing):
            archive.show(listing, keepsPlace: keepsPlace)
            facts = [listing.kind, listing.files == 1 ? "1 file" : "\(listing.files.formatted())\(listing.isCut ? " or more" : "") files"]
            if let size = listing.size { facts.append("\(size.formatted(.byteCount(style: .file))) unpacked") }
            if listing.needsPassword { facts.append("Has a password") }
            shown = archive
        case .quickLook(let url):
            if quickLook == nil, let made = QLPreviewView(frame: body.bounds, style: .compact) {
                made.shouldCloseWithWindow = false
                quickLook = made
                // Quick Look can bring a pointer for text, too.
                fill(made, from: CodeTextView.clearance)
            }
            quickLook?.previewItem = url as NSURL
            shown = quickLook ?? messageBox
        case .picture(let data):
            let image = NSImage(data: data)
            picture.image = image
            facts = [PreviewText.Kind.branch, Int64(data.count).formatted(.byteCount(style: .file))]
            shown = picture
        case .message(let text, let more, let name):
            let styled = NSMutableAttributedString(string: text, attributes: [.font: Theme.font(13, .medium), .foregroundColor: Theme.secondary])
            if !more.isEmpty { styled.append(NSAttributedString(string: "\n" + more, attributes: [.font: Theme.font(12), .foregroundColor: Theme.secondary])) }
            let middle = NSMutableParagraphStyle()
            middle.alignment = .center
            styled.addAttribute(.paragraphStyle, value: middle, range: NSRange(location: 0, length: styled.length))
            message.attributedStringValue = styled
            symbol.image = NSImage(systemSymbolName: name, accessibilityDescription: nil)
        }
        if case .quickLook = new {} else { quickLook?.previewItem = nil }
        if case .picture = new {} else { picture.image = nil }
        for view in [code, proseScroll, archive, messageBox, picture, quickLook].compactMap(\.self) { view.isHidden = view !== shown }
        mode.isHidden = !isMarkdown
        wrap.isHidden = shown !== code
        wrap.state = Settings.wrapsCode ? .on : .off
        wrap.bezelColor = Settings.wrapsCode ? Theme.accent : nil
        wrap.contentTintColor = Settings.wrapsCode ? nil : Theme.accentLine // White when lit: see `FocusButton`.
        notice.show(cut)
        noticeHeight.constant = cut == nil ? 0 : CutNotice.height
        heading.facts = facts
        code.whyNotOnLines = subject == nil ? nil : whyNot
        code.onLines = shown === code && subject != nil && whyNot == nil ? { [weak self] in self?.comment(on: $0, at: $1) } : nil
        markComments()
    }

    // MARK: Comments

    private var comments: [ReviewComment] { subject.map { subject in Comments.shared.of(subject.root).all.filter { $0.path == subject.path } } ?? [] }

    @objc private func markComments() {
        let all = comments
        code.marked = Set(all.filter { $0.number == nil }.compactMap(place))
        code.asked = Set(all.filter { $0.number != nil }.compactMap(place))
        let there = all.first(where: \.isAboutFile)
        fileComment.image = NSImage(systemSymbolName: there == nil ? Theme.Icon.addComment : there?.number == nil ? Theme.Icon.comment : Theme.Icon.askedComment, accessibilityDescription: "Comment on the whole file")
        fileComment.contentTintColor = Theme.accentLine
    }

    /// The row on show that a comment belongs to. The lines of the one in question may say something else by now.
    private func place(of comment: ReviewComment) -> Int? {
        if comment.id == answer?.comment.id, let own = answerRows?.own, own < lines.count { return own }
        return shownLines.map { $0.place(of: comment, in: lines) } ?? comment.place(in: lines)
    }

    @objc func commentOnFile() {
        guard let subject else { return }
        if let there = comments.first(where: \.isAboutFile), answerCard.shows(there.id) { return answerCard.write() }
        Comments.shared.edit(file: subject.path, in: subject.root, at: fileComment.bounds, of: fileComment)
    }

    var canComment: Bool { code.onLines != nil && lines.contains { $0.new != nil || $0.old != nil } }

    /// From the keyboard: about the selected text, or else the first line that changed.
    func comment() {
        guard canComment else { return }
        let changed = lines.firstIndex { ($0.new == nil) != ($0.old == nil) } ?? 0
        let chosen = code.selectedLines ?? changed...changed
        let place = code.reveal(chosen.lowerBound)
        comment(on: chosen, at: place)
    }

    private func comment(on chosen: ClosedRange<Int>, at place: NSRect) {
        guard let subject, chosen.upperBound < lines.count else { return }
        let about = Array(lines[chosen]), there = comments.first { self.place(of: $0).map(chosen.contains) == true }
        guard let sample = there ?? ReviewComment(path: subject.path, lines: about, text: "x") else { return NSSound.beep() }
        let words = (sample.isAboutRemoved ? "Removed line" : "Line") + (sample.first == sample.last ? " \(sample.first)" : "s \(sample.first)–\(sample.last)")
        if let there, there.number != nil {
            return answerCard.shows(there.id) ? answerCard.write() : CommentEditor.reply(to: there, in: subject.root, at: place, of: code.numbers, discard: discarding(chosen))
        }
        CommentEditor.show(there, about: words, isAway: AwaySubject(subject.root) != nil, at: place, of: code.numbers, discard: discarding(chosen)) { [shownLines] in Self.save($0, isQuestion: $1, about, shownLines, subject, instead: there?.id) }
    }

    // MARK: Discarding lines

    private func canDiscard(_ diff: Diff) -> Bool { onDiscard != nil && source.map { LineDiscard.isPossible($0.change, diff) } == true }

    /// For the bubble, when some of these lines changed.
    private func discarding(_ chosen: ClosedRange<Int>) -> (title: String, run: () -> Void)? {
        guard case .diff(let diff, _, _)? = content, canDiscard(diff) else { return nil }
        let count = diff.changedLines(in: chosen)
        return count == 0 ? nil : (count == 1 ? "Discard Line" : "Discard Lines", { [weak self] in self?.discard(chosen) })
    }

    /// Why the selected lines can't be discarded, or nil when they can.
    var discardObstacle: String? {
        if isNew, !code.isHidden { return "The whole file is new. Use Discard Change instead" }
        guard !code.isHidden, case .diff(let diff, _, _)? = content, let source else { return "Show the difference of a changed file first" }
        if source.change.section == .staged { return "It is staged in git, which FXer doesn’t change" }
        guard canDiscard(diff), !code.arrows.isHidden else { return "Not line by line here" }
        guard let chosen = code.selectedLines else { return "Select some lines in the preview first" }
        return diff.changedLines(in: chosen) == 0 ? "None of the selected lines changed" : nil
    }

    func discardSelected() { if discardObstacle == nil, let chosen = code.selectedLines { discard(chosen) } }

    private func discard(_ rows: ClosedRange<Int>) {
        guard case .diff(let diff, _, _)? = content, let source, canDiscard(diff), !code.arrows.isHidden else { return }
        // A second click would be about lines that are gone.
        code.holdArrows(true)
        onDiscard?(LineDiscard.Wish(source.change, at: source.path, in: source.root, diff, rows: rows))
    }

    func didDiscard(_ wish: LineDiscard.Wish, isLast: @escaping () -> Bool, onUndo: @escaping () -> Void) {
        (discardedPath, bridgesNext) = (wish.path, wish.isAll)
        let count = wish.diff.changedLines(in: wish.rows)
        discarded.show(wish.diff.changes.contains(wish.rows) ? "Change discarded" : count == 1 ? "1 line discarded" : "\(count) lines discarded", isLast: isLast, onUndo: onUndo)
    }

    /// The difference on show may be from before that, and its arrows about lines that have moved. So they wait for the new one, which every list of changes shows after looking again.
    func filesDidChange() {
        guard shownKey != nil else { return }
        // Also one that is on its way may be from before. In a folder nobody would ask for it again when its rows are the same.
        if isListed { work?.cancel() }
        code.holdArrows(true)
    }

    /// - Parameter why: nil when it was said elsewhere.
    func couldNotDiscard(_ wish: LineDiscard.Wish, _ why: String?) {
        code.holdArrows(false)
        guard let why else { return }
        (discardedPath, bridgesNext) = (wish.path, false)
        discarded.show(why)
    }

    /// The bar goes with its file, unless that left because nothing was left to discard.
    private func leaveDiscarded(for path: String?) {
        guard let path, let old = discardedPath, path != old else { return }
        if bridgesNext { (discardedPath, bridgesNext) = (path, false) } else { discardedPath = nil; discarded.hide() }
    }

    private static func save(_ text: String, isQuestion: Bool, _ about: [ReviewComment.Line], _ shown: ShownLines?, _ subject: (root: String, path: String), instead: UUID?) {
        let (about, blob) = shown?.noted(about) ?? (about, nil)
        Comments.shared.change(subject.root) { comments in
            if let instead { comments.change(instead, to: text, isQuestion: isQuestion) } else if let new = ReviewComment(path: subject.path, lines: about, text: text, isQuestion: isQuestion, blob: blob) { comments.add(new) }
        }
    }

    #if DEBUG || FXER_TOOLS
    /// As if typed into the bubble, which a hidden window can't show.
    func commentForTest(_ text: String, isQuestion: Bool = false, on chosen: ClosedRange<Int>) { if let subject { Self.save(text, isQuestion: isQuestion, Array(lines[chosen]), shownLines, subject, instead: nil) } }
    /// Each on a line of its own, among those that are new.
    func commentForTest(onNew texts: [String]) {
        let rows = lines.indices.filter { lines[$0].new != nil && lines[$0].old == nil }
        for (index, text) in texts.enumerated() where !rows.isEmpty { let row = rows[index * rows.count / texts.count]; commentForTest(text, on: row...row) }
    }
    /// The button in that bubble: what it says. Presses it, too.
    func discardForTest(_ chosen: ClosedRange<Int>, presses: Bool = true) -> String? {
        let button = discarding(chosen)
        if presses { button?.run() }
        return button?.title
    }
    #endif

    // MARK: Loading

    /// Where a comment is in what is on show.
    private nonisolated static func rows(of item: FileItem, in content: Content, _ root: String?) -> AnswerRows? {
        guard let change = item.change, let comment = change.answer?.comment, let root, !comment.isAboutFile else { return nil }
        let place = Answer.place(of: comment, change.kept == nil ? .same : .changed(change), in: root)
        switch content {
        case .diff(let diff, _, _):
            guard let rows = place.rows else { return nil }
            let own = place.state == .nearby ? diff.lines.firstIndex { $0.new != nil && $0.new == place.line } : nil
            return (rows, own ?? rows.lowerBound)
        case .text(let text, _), .markdown(_, let text):
            guard text.hasOwnLines else { return nil }
            let line = place.line.map { $0 - 1 } ?? comment.place(in: ReviewComment.Line.all(in: text.text))
            return line.flatMap { $0 < text.lineCount ? ($0...min($0 + comment.last - comment.first, text.lineCount - 1), $0) : nil }
        default: return nil
        }
    }

    private nonisolated static func load(_ item: FileItem, root: String?) -> Content {
        let path = item.path
        let isOfBranch = item.change?.section.isOfBranch == true, isGit = isOfBranch || item.change?.section == .staged || item.change?.section == .notStaged
        // A comment whose lines are the same is shown in the file itself.
        let isSinceLooked = switch item.change?.section {
        case .changedSince, .goneSince: true
        case .sinceRound: item.change?.kind != .added
        case .asked: item.change?.kept?.copy != nil && item.change?.answer?.state.isChange == true
        default: false
        }
        if isSinceLooked, item.change?.kept?.copy == nil { return .message("No difference to show", detail: "FXer has no earlier copy of this file.", symbol: Theme.Icon.unknown) }
        if let change = item.change, isSinceLooked || (isGit && root != nil) {
            guard let diff = isSinceLooked ? Diff.load(from: change.kept?.copy ?? "", to: item.isDeleted || item.isMissingNow ? nil : path) : Diff.load(change, in: root ?? "/") else { return .message("No difference to show", detail: "Git gave no answer.", symbol: Theme.Icon.unknown) }
            if !diff.lines.isEmpty {
                let language = Language.of(fileName: item.name)
                let spans = diff.lines.count > Diff.colouredLines ? [] : Highlighter.spans(in: diff, language: language)
                return .diff(diff, spans: spans, PreviewText.Kind(change.section))
            }
            if let original = change.original { return .message("Moved, not changed", detail: "It was \(SmallFile.displayable(original)).", symbol: Theme.Icon.moved) }
            if item.isDeleted { return .message("Deleted", detail: "It was not a text file.", symbol: Theme.Icon.trash) }
            if !diff.isBinary { return .message("Same content", detail: "Only its permissions or its kind changed, or it is new and empty.", symbol: Theme.Icon.sameContent) }
        }
        // The file on the disk can be another version than this one.
        if isOfBranch, let file = item.change?.branch { return load(file, named: item.name) }
        if item.isDeleted { return .message("Deleted", detail: "", symbol: Theme.Icon.trash) }
        if item.isBrokenLink { return .message("The link leads nowhere", detail: SmallFile.displayable(item.linkTarget ?? ""), symbol: Theme.Icon.link) }
        var info = stat()
        if stat(path, &info) != 0 { return .message("It is no longer there", detail: "", symbol: Theme.Icon.missingFolder) }
        if info.st_flags & UInt32(SF_DATALESS) != 0 { return .message("Only in iCloud", detail: "Open it to download it.", symbol: Theme.Icon.inCloud) }
        let kind = info.st_mode & S_IFMT
        if kind != S_IFREG, kind != S_IFDIR { return .message("Not a file with content", detail: "", symbol: Theme.Icon.special) }
        let url = URL(filePath: path)
        if kind == S_IFREG, ArchiveFormat.looksLikeOne(item.name), let listing = ArchiveListing.read(path) { return .archive(listing) }
        guard kind == S_IFREG, isText(item.name) else { return .quickLook(url) }
        // As it is in the file, so that each line can be commented on.
        switch PreviewText.load(path, laysOut: item.change?.isWhollyNew != true) {
        case .success(let text):
            if text.language.name == "Markdown", text.notes.isEmpty, text.part == nil, let parsed = Markdown.parse(text.text) { return .markdown(parsed, text) }
            return .text(text, isConflicted: item.change?.kind == .conflicted)
        case .failure(.unreadable): return .message("It can’t be read", detail: "You may not have permission.", symbol: Theme.Icon.locked)
        case .failure: return .quickLook(url)
        }
    }

    /// What git has no lines for, as the branch has it.
    private nonisolated static func load(_ file: BranchFile, named name: String) -> Content {
        guard let data = file.contents() else { return .message("Not a file with lines", detail: "It is a part of another repository, or too large to show here.", symbol: Theme.Icon.special) }
        if let type = UTType(filenameExtension: (name as NSString).pathExtension), type.conforms(to: .image), NSImage(data: data) != nil { return .picture(data) }
        return .message("Not a text file", detail: Int64(data.count).formatted(.byteCount(style: .file)), symbol: Theme.Icon.document)
    }

    /// Everything that may be text is tried as text. Pictures and the like never are, though some (SVG) could be.
    private nonisolated static func isText(_ name: String) -> Bool {
        // First, because macOS takes `.ts` for a video.
        if Language.of(fileName: name) != .plain { return true }
        guard let type = UTType(filenameExtension: (name as NSString).pathExtension) else { return true }
        let others: [UTType] = [.image, .audiovisualContent, .pdf, .archive, .rtf, .font, .spreadsheet, .presentation, .diskImage, .internetLocation]
        return !others.contains(where: type.conforms)
    }
}

/// Above a file that is not all there, so that nobody takes the end of what is shown for the end of the file.
final class CutNotice: NSView {
    static let height: CGFloat = 42
    var onOpen: (() -> Void)?
    let label = NSTextField(wrappingLabelWithString: "")
    let button = NSButton(title: "Open", target: nil, action: nil)

    init() {
        super.init(frame: .zero)
        clipsToBounds = true
        label.font = Theme.font(12, .semibold)
        label.textColor = Theme.orange
        label.maximumNumberOfLines = 2
        label.isSelectable = false
        // Below the 260 with which the preview keeps its width, or long words hold it wide.
        label.setContentCompressionResistancePriority(.init(200), for: .horizontal)
        button.controlSize = .small
        button.target = self
        button.action = #selector(open)
        let icon = NSImageView(image: NSImage(systemSymbolName: Theme.Icon.cut, accessibilityDescription: nil)!)
        icon.contentTintColor = Theme.orange
        icon.setAccessibilityElement(false)
        icon.setContentHuggingPriority(.required, for: .horizontal)
        for view in [icon, label, button] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
            view.centerYAnchor.constraint(equalTo: topAnchor, constant: Self.height / 2).isActive = true
        }
        let end = button.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12)
        end.priority = .init(999)
        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14), label.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 8),
            button.leadingAnchor.constraint(greaterThanOrEqualTo: label.trailingAnchor, constant: 10), end,
        ])
        isHidden = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func show(_ text: String?) {
        isHidden = text == nil
        guard let text else { return }
        label.stringValue = text
        let editor = Launcher.shared.preferred(.editor)
        button.isHidden = editor == nil
        button.title = "Open in \(editor?.known.name ?? "Editor")"
    }

    override func draw(_ dirtyRect: NSRect) {
        Theme.notice.setFill()
        bounds.fill()
    }

    @objc private func open() { onOpen?() }
}

nonisolated extension PreviewText {
    /// Which comparison a diff shows.
    struct Kind: Sendable {
        let title: String
        /// Short, because the numbers beside it matter more.
        static let branch = "Branch"
        init(_ section: ChangeSection) {
            title = switch section {
            case .onBranch: Self.branch
            case .inMergeRequest: "MR"
            case .inPullRequest: "PR"
            default: section.title
            }
        }
    }
}

/// The preview that Space opens. The list keeps the keyboard, so arrow keys keep moving through it.
final class PreviewPanel: NSPanel {
    let preview = PreviewView(isPanel: true)
    private(set) lazy var edges = EdgeResizer(self)

    init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 780, height: 580), styleMask: [.titled, .closable, .resizable, .nonactivatingPanel, .fullSizeContentView], backing: .buffered, defer: true)
        title = "Preview"
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        isMovableByWindowBackground = true
        isFloatingPanel = true
        hidesOnDeactivate = true
        becomesKeyOnlyIfNeeded = true
        isReleasedWhenClosed = false
        animationBehavior = .utilityWindow
        minSize = NSSize(width: 360, height: 240)
        contentView = preview
        edges.attach()
        for kind in [NSWindow.ButtonType.miniaturizeButton, .zoomButton] { standardWindowButton(kind)?.isHidden = true }
    }

    func show(over window: NSWindow) {
        let area = window.screen?.visibleFrame ?? window.frame
        var place = frame
        place.origin = NSPoint(x: window.frame.midX - place.width / 2, y: window.frame.midY - place.height / 2)
        place.origin.x = min(max(place.minX, area.minX), area.maxX - place.width)
        place.origin.y = min(max(place.minY, area.minY), area.maxY - place.height)
        setFrame(place, display: false)
        orderFront(nil)
    }

    override func close() {
        super.close()
        preview.stop()
    }

    /// After a click in its text it has the keyboard, and the same keys should still close it.
    override func sendEvent(_ event: NSEvent) {
        if edges.handle(event) { return }
        // In a reply, both belong to the text.
        let isTyping = (firstResponder as? NSTextView)?.isFieldEditor == true
        if !isTyping, event.type == .keyDown, event.modifierFlags.isDisjoint(with: [.command, .option, .control]), ["\u{1b}", " "].contains(event.charactersIgnoringModifiers ?? "") { return close() }
        super.sendEvent(event)
    }
}
