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
        case message(String, detail: String, symbol: String)
    }

    let title = NSTextField(labelWithString: "")
    let detail = NSTextField(labelWithString: "")
    let mode = NSSegmentedControl(labels: ["Read", "Source"], trackingMode: .selectOne, target: nil, action: nil)
    let code = CodeView()
    let prose = CodeTextView(usingTextLayoutManager: false)
    private let proseScroll = NSScrollView()
    private let message = NSTextField(wrappingLabelWithString: "")
    private let symbol = NSImageView()
    private let messageBox = NSStackView()
    private var quickLook: QLPreviewView?
    private let body = NSView()
    private(set) var content: Content?
    private var shownKey: String?
    private var work: Task<Void, Never>?
    private var showsSource = false

    /// - Parameter isPanel: the bar shares its line with the close button.
    /// - Parameter isColumn: it begins below the toolbar already.
    init(isPanel: Bool = false, isColumn: Bool = false) {
        super.init(frame: .zero)
        title.font = .systemFont(ofSize: 12.5, weight: .semibold)
        title.lineBreakMode = .byTruncatingMiddle
        title.setContentCompressionResistancePriority(.init(400), for: .horizontal)
        detail.font = .systemFont(ofSize: 11.5)
        detail.textColor = .secondaryLabelColor
        detail.lineBreakMode = .byTruncatingTail
        detail.setContentCompressionResistancePriority(.init(300), for: .horizontal)
        mode.controlSize = .small
        mode.selectedSegment = 0
        mode.target = self
        mode.action = #selector(modeChanged)
        let gap = NSView()
        gap.setContentHuggingPriority(.init(1), for: .horizontal)
        let bar = NSStackView(views: [title, detail, gap, mode])
        bar.spacing = 8
        let line = NSBox()
        line.boxType = .separator

        prose.isEditable = false
        prose.textContainerInset = NSSize(width: 18, height: 16)
        prose.backgroundColor = .textBackgroundColor
        prose.autoresizingMask = [.width]
        prose.isVerticallyResizable = true
        prose.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        prose.linkTextAttributes = [.foregroundColor: ProjectStyle.blue, .underlineStyle: NSUnderlineStyle.single.rawValue, .cursor: NSCursor.pointingHand]
        prose.setAccessibilityLabel("Preview")
        proseScroll.documentView = prose
        proseScroll.hasVerticalScroller = true
        proseScroll.autohidesScrollers = true
        proseScroll.automaticallyAdjustsContentInsets = false

        symbol.symbolConfiguration = .init(pointSize: 28, weight: .light)
        symbol.contentTintColor = .secondaryLabelColor
        message.alignment = .center
        message.isSelectable = false
        messageBox.orientation = .vertical
        messageBox.spacing = 10
        messageBox.setViews([symbol, message], in: .center)

        for view in [bar, line, body] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        for view in [code, proseScroll, messageBox] { fill(view) }
        let end = bar.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12)
        end.priority = .init(999)
        NSLayoutConstraint.activate([
            bar.topAnchor.constraint(equalTo: isPanel || isColumn ? topAnchor : safeAreaLayoutGuide.topAnchor), bar.heightAnchor.constraint(equalToConstant: isPanel ? 32 : 37),
            bar.leadingAnchor.constraint(equalTo: leadingAnchor, constant: isPanel ? 36 : 14), end,
            line.topAnchor.constraint(equalTo: bar.bottomAnchor), line.leadingAnchor.constraint(equalTo: leadingAnchor), line.trailingAnchor.constraint(equalTo: trailingAnchor),
            body.topAnchor.constraint(equalTo: line.bottomAnchor), body.leadingAnchor.constraint(equalTo: leadingAnchor),
            body.trailingAnchor.constraint(equalTo: trailingAnchor), body.bottomAnchor.constraint(equalTo: bottomAnchor),
            message.widthAnchor.constraint(lessThanOrEqualToConstant: 260),
        ])
        show(nil, in: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.textBackgroundColor.setFill()
        bounds.fill()
    }

    private func fill(_ view: NSView) {
        view.translatesAutoresizingMaskIntoConstraints = false
        body.addSubview(view)
        NSLayoutConstraint.activate([
            view.topAnchor.constraint(equalTo: body.topAnchor), view.bottomAnchor.constraint(equalTo: body.bottomAnchor),
            view.leadingAnchor.constraint(equalTo: body.leadingAnchor), view.trailingAnchor.constraint(equalTo: body.trailingAnchor),
        ])
    }

    // MARK: Showing

    /// - Parameter root: the project's, for diffs.
    func show(_ item: FileItem?, in root: String?, count: Int = 1) {
        work?.cancel()
        guard let item, count == 1 else {
            shownKey = nil
            title.stringValue = ""
            return display(.message(count > 1 ? "\(count) items selected" : "Nothing selected", detail: "", symbol: "sidebar.trailing"), keepsPlace: false)
        }
        let isSame = shownKey == item.key + item.path
        shownKey = item.key + item.path
        if !isSame { showsSource = false; mode.selectedSegment = 0 }
        work = Task {
            let content = await withCheckedContinuation { continuation in
                DispatchQueue.global(qos: .userInitiated).async { continuation.resume(returning: Self.load(item, root: root)) }
            }
            guard !Task.isCancelled else { return }
            title.stringValue = SmallFile.displayable(item.name)
            title.toolTip = item.path
            display(content, keepsPlace: isSame)
        }
    }

    /// Lets go of videos and other things Quick Look keeps running.
    func stop() {
        work?.cancel()
        quickLook?.close()
        quickLook?.removeFromSuperview()
        quickLook = nil
        shownKey = nil
    }

    @objc private func modeChanged() {
        showsSource = mode.selectedSegment == 1
        if let content { display(content, keepsPlace: false) }
    }

    private func display(_ new: Content, keepsPlace: Bool) {
        content = new
        var shown: NSView = messageBox, isMarkdown = false
        var facts: [String] = []
        switch new {
        case .markdown(let rendered, let source):
            isMarkdown = true
            if showsSource { fallthrough }
            prose.textStorage?.setAttributedString(Markdown.render(rendered))
            if !keepsPlace { proseScroll.contentView.scroll(to: .zero) }
            facts = source.notes
            shown = proseScroll
        case .text:
            let source: PreviewText, isConflicted: Bool
            switch new {
            case .text(let text, let conflict): (source, isConflicted) = (text, conflict)
            case .markdown(_, let text): (source, isConflicted) = (text, false)
            default: return
            }
            var lines = (1...source.lineCount).map { CodeView.Line(number: "\($0)") }
            if isConflicted {
                for (index, line) in source.text.split(separator: "\n", omittingEmptySubsequences: false).enumerated()
                where ["<<<<<<< ", "=======", ">>>>>>> ", "||||||| "].contains(where: line.hasPrefix) { lines[index].tint = ProjectStyle.red.withAlphaComponent(0.16) }
            }
            code.show(source.text, spans: source.spans, lines: lines, keepsPlace: keepsPlace)
            facts = [source.language.name, source.lineCount == 1 ? "1 line" : "\(source.lineCount.formatted()) lines"] + source.notes
            shown = code
        case .diff(let diff, let spans, let kind):
            let lines = diff.lines.map { line in
                CodeView.Line(
                    old: line.old.map(String.init), number: line.new.map(String.init),
                    tint: line.kind == .added ? ProjectStyle.green.withAlphaComponent(0.13) : line.kind == .removed ? ProjectStyle.red.withAlphaComponent(0.12)
                        : line.kind == .hunk ? NSColor.quaternarySystemFill : nil,
                    sign: line.kind == .added ? "+" : line.kind == .removed ? "−" : nil
                )
            }
            code.show(diff.lines.map(\.shown).joined(separator: "\n"), spans: spans, lines: lines, keepsPlace: keepsPlace)
            facts = [kind.title, "+\(diff.added.formatted())  −\(diff.removed.formatted())"] + (diff.isTruncated ? ["Only the beginning"] : [])
            shown = code
        case .quickLook(let url):
            if quickLook == nil, let made = QLPreviewView(frame: body.bounds, style: .compact) {
                made.shouldCloseWithWindow = false
                quickLook = made
                fill(made)
            }
            quickLook?.previewItem = url as NSURL
            shown = quickLook ?? messageBox
        case .message(let text, let more, let name):
            let styled = NSMutableAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: 13, weight: .medium), .foregroundColor: NSColor.secondaryLabelColor])
            if !more.isEmpty { styled.append(NSAttributedString(string: "\n" + more, attributes: [.font: NSFont.systemFont(ofSize: 12), .foregroundColor: NSColor.secondaryLabelColor])) }
            message.attributedStringValue = styled
            message.alignment = .center
            symbol.image = NSImage(systemSymbolName: name, accessibilityDescription: nil)
        }
        if case .quickLook = new {} else { quickLook?.previewItem = nil }
        for view in [code, proseScroll, messageBox, quickLook].compactMap(\.self) { view.isHidden = view !== shown }
        mode.isHidden = !isMarkdown
        detail.stringValue = facts.joined(separator: "  ·  ")
        detail.toolTip = detail.stringValue
    }

    // MARK: Loading

    private nonisolated static func load(_ item: FileItem, root: String?) -> Content {
        let path = item.path
        if let change = item.change, let root, change.section == .staged || change.section == .notStaged {
            guard let diff = Diff.load(change, in: root) else { return .message("No difference to show", detail: "Git gave no answer.", symbol: "questionmark.circle") }
            if !diff.lines.isEmpty {
                let language = Language.of(fileName: item.name)
                let spans = diff.lines.count > 5_000 ? [] : Highlighter.spans(in: diff, language: language)
                return .diff(diff, spans: spans, PreviewText.Kind(change.section))
            }
            if let original = change.original { return .message("Moved, not changed", detail: "It was \(SmallFile.displayable(original)).", symbol: "arrow.right.doc.on.clipboard") }
            if item.isDeleted { return .message("Deleted", detail: "It was not a text file.", symbol: "trash") }
            if !diff.isBinary { return .message("Same content", detail: "Only its permissions or its kind changed, or it is new and empty.", symbol: "lock.doc") }
        }
        if item.isDeleted { return .message("Deleted", detail: "", symbol: "trash") }
        if item.isBrokenLink { return .message("The link leads nowhere", detail: SmallFile.displayable(item.linkTarget ?? ""), symbol: "link") }
        var info = stat()
        if stat(path, &info) != 0 { return .message("It is no longer there", detail: "", symbol: "questionmark.folder") }
        if info.st_flags & UInt32(SF_DATALESS) != 0 { return .message("Only in iCloud", detail: "Open it to download it.", symbol: "icloud.and.arrow.down") }
        let kind = info.st_mode & S_IFMT
        if kind != S_IFREG, kind != S_IFDIR { return .message("Not a file with content", detail: "", symbol: "gearshape") }
        let url = URL(filePath: path)
        guard kind == S_IFREG, isText(item.name) else { return .quickLook(url) }
        switch PreviewText.load(path) {
        case .success(let text):
            if text.language.name == "Markdown", text.notes.isEmpty, let parsed = Markdown.parse(text.text) { return .markdown(parsed, text) }
            return .text(text, isConflicted: item.change?.kind == .conflicted)
        case .failure(.unreadable): return .message("It can’t be read", detail: "You may not have permission.", symbol: "lock")
        case .failure: return .quickLook(url)
        }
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

nonisolated extension PreviewText {
    /// Which comparison a diff shows.
    struct Kind: Sendable {
        let title: String
        init(_ section: ChangeSection) { title = section.title }
    }
}

/// The preview that Space opens. The list keeps the keyboard, so arrow keys keep moving through it.
final class PreviewPanel: NSPanel {
    let preview = PreviewView(isPanel: true)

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
        if event.type == .keyDown, event.modifierFlags.isDisjoint(with: [.command, .option, .control]), ["\u{1b}", " "].contains(event.charactersIgnoringModifiers ?? "") { return close() }
        super.sendEvent(event)
    }
}
