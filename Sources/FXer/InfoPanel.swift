import AppKit
import FXCore
import SwiftUI
import UniformTypeIdentifiers

/// Get Info: a light panel beside the window that follows the selection. The list keeps the keyboard.
final class InfoPanel: NSPanel {
    /// Made when somebody first asks for it.
    private static var made: InfoPanel?
    static var shared: InfoPanel { if made == nil { made = InfoPanel() }; return made! }
    static var current: InfoPanel? { made }
    static var isOpen: Bool { made?.isInUse == true }
    /// Whose selection it shows: the window that was in front last.
    weak var follows: BrowserWindowController?
    private var isInUse = false
    let model = InfoModel()

    private init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: Theme.infoWidth, height: 420), styleMask: [.titled, .closable, .nonactivatingPanel, .fullSizeContentView], backing: .buffered, defer: true)
        title = "Info"
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        isMovableByWindowBackground = true
        isFloatingPanel = true
        hidesOnDeactivate = true
        becomesKeyOnlyIfNeeded = true
        isReleasedWhenClosed = false
        animationBehavior = .utilityWindow
        backgroundColor = Theme.panel
        let host = NSHostingController(rootView: InfoView(model: model))
        host.sizingOptions = .preferredContentSize
        // The room below the close button is part of the picture.
        host.safeAreaRegions = []
        contentViewController = host
        for kind in [NSWindow.ButtonType.miniaturizeButton, .zoomButton] { standardWindowButton(kind)?.isHidden = true }
    }

    /// Beside the window where there is room, or else over its right side.
    func show(beside window: NSWindow) {
        guard !isInUse else { return }
        isInUse = true
        // A self-test without the keyboard shows nothing on the screen.
        guard NSApp.activationPolicy() != .prohibited else { return }
        layoutIfNeeded()
        let area = window.screen?.visibleFrame ?? window.frame
        let x = window.frame.maxX + 10 + frame.width <= area.maxX ? window.frame.maxX + 10 : min(window.frame.maxX, area.maxX) - frame.width - 20
        setFrameTopLeftPoint(NSPoint(x: max(area.minX, x), y: min(area.maxY, window.frame.maxY - 60)))
        orderFront(nil)
    }

    /// It grows and shrinks at its lower end.
    override func setFrame(_ new: NSRect, display: Bool) {
        var new = new
        if isVisible, new.height != frame.height, abs(new.minX - frame.minX) < 1 { new.origin.y = frame.maxY - new.height }
        super.setFrame(new, display: display)
    }

    override func close() {
        super.close()
        isInUse = false
        follows = nil
        model.stop()
    }

    override func cancelOperation(_ sender: Any?) { close() }
}

@Observable final class InfoModel {
    struct App: Identifiable, Equatable {
        let id: String, name: String, path: String
        var icon: NSImage { let made = NSWorkspace.shared.icon(forFile: path); made.size = NSSize(width: 16, height: 16); return made }
    }

    enum Sum: Equatable { case none, running(Double), done(String), failed(String) }

    private(set) var items: [FileItem] = []
    private(set) var info: ItemInfo?
    /// Folders counted so far, and whether that is all of them.
    private(set) var contents: (items: Int, size: Int64, onDisk: Int64, unreadable: Int)?
    private(set) var isCounting = false
    private(set) var picture: (width: Int, height: Int)?
    private(set) var commit: LastCommit?
    private(set) var apps: [App] = []
    /// The one all files of this kind open in.
    private(set) var usualApp: App?
    /// The one chosen for this file, if any.
    private(set) var ownApp: App?
    private(set) var sum = Sum.none
    private(set) var isLocked = false
    private(set) var isGone = false
    @ObservationIgnored var run: ((Request) -> Void)?
    @ObservationIgnored private var work: Task<Void, Never>?
    @ObservationIgnored private var summing: Task<Void, Never>?
    @ObservationIgnored private var counted: [String: Date] = [:]

    var single: FileItem? { items.count == 1 ? items[0] : nil }

    func stop() {
        work?.cancel()
        stopSumming()
        items = []
    }

    /// - Parameter root: the project's, for its last commit.
    func show(_ new: [FileItem], repository root: String?) {
        let isSame = new.map(\.path) == items.map(\.path)
        work?.cancel()
        if !isSame || new.first?.modified != items.first?.modified { stopSumming(); sum = .none }
        items = new
        if !isSame {
            info = nil; contents = nil; picture = nil; commit = nil; apps = []; usualApp = nil; ownApp = nil; isCounting = false; isGone = false
            counted = [:]
        }
        work = Task {
            // Holding an arrow key down passes many files, and needs none of them.
            if !isSame { try? await Task.sleep(for: .milliseconds(70)) }
            guard !Task.isCancelled else { return }
            if new.count == 1 { await load(new[0], root) } else { await loadSeveral(new) }
        }
    }

    private func load(_ item: FileItem, _ root: String?) async {
        let path = item.path
        let found = await inBackground { (ItemInfo.read(path), ItemInfo.pictureSize(path)) }
        guard !Task.isCancelled else { return }
        guard let read = found.0 else { isGone = true; info = nil; return }
        isGone = false
        info = read
        picture = found.1
        isLocked = read.isLocked
        if !item.isFolder, !item.isPackage, read.linkTarget == nil { await loadApps(path) }
        guard !Task.isCancelled else { return }
        if let root, let inside = PathFormats.relative(path, to: root) {
            let found = await inBackground { LastCommit.of(inside, in: root) }
            guard !Task.isCancelled else { return }
            commit = found
        }
        if read.size == nil, read.linkTarget == nil { await count([item]) }
    }

    private func loadSeveral(_ items: [FileItem]) async {
        let paths = items.map(\.path)
        let locked = await inBackground { paths.allSatisfy { ItemInfo.read($0)?.isLocked == true } }
        guard !Task.isCancelled else { return }
        isLocked = locked
        await count(items)
    }

    /// Adds up files and what is in folders, showing how far it is.
    private func count(_ items: [FileItem]) async {
        let now = Dictionary(items.map { ($0.path, $0.modified) }, uniquingKeysWith: { first, _ in first })
        // Every change nearby comes through here, and a large folder is not counted anew for each.
        guard now != counted else { return }
        isCounting = true
        var total = (items: 0, size: Int64(0), onDisk: Int64(0), unreadable: 0)
        for item in items {
            if item.isFolder || item.isPackage, item.linkTarget == nil {
                let before = total
                let found = try? await FolderContents.measure(item.path) { part in
                    Task { @MainActor in if self.isCounting { self.contents = (before.items + part.items, before.size + part.size, before.onDisk + part.sizeOnDisk, before.unreadable) } }
                }
                guard !Task.isCancelled else { return }
                if let found { total = (before.items + found.items, before.size + found.size, before.onDisk + found.sizeOnDisk, before.unreadable + found.unreadable) } else { total.unreadable += 1 }
            } else {
                total.size += item.size ?? 0
            }
        }
        isCounting = false
        contents = total
        counted = now
    }

    private func inBackground<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { continuation in DispatchQueue.global(qos: .userInitiated).async { continuation.resume(returning: work()) } }
    }

    // MARK: Apps

    private func loadApps(_ path: String) async {
        let found = await Self.findApps(path)
        guard !Task.isCancelled else { return }
        (apps, usualApp, ownApp) = found
    }

    @concurrent private static func findApps(_ path: String) async -> (all: [App], usual: App?, own: App?) {
        func app(_ url: URL?) -> App? {
            guard let url, let id = Bundle(url: url)?.bundleIdentifier else { return nil }
            return App(id: id, name: FileManager.default.displayName(atPath: url.path(percentEncoded: false)).replacing(/\.app$/, with: ""), path: PathTools.normalize(url.path(percentEncoded: false)))
        }
        let file = URL(filePath: path), space = NSWorkspace.shared
        let type = (try? file.resourceValues(forKeys: [.contentTypeKey]))?.contentType ?? .data
        let usual = app(space.urlForApplication(toOpen: type)), isOwn = Opener.isSet(on: path), now = app(space.urlForApplication(toOpen: file))
        var seen: Set<String> = []
        let all = (space.urlsForApplications(toOpen: file).compactMap(app) + [usual, now].compactMap(\.self)).filter { seen.insert($0.id).inserted }
        // Without a usual one for its kind, macOS still names an app for the file.
        return (all.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }, usual ?? (isOwn ? nil : now), isOwn ? now : nil)
    }

    /// Nil goes back to the usual one.
    func open(with app: App?) {
        guard let single else { return }
        run?(.setOpener(single.path, app.map { Opener(identifier: $0.id, path: $0.path) }))
    }

    func chooseApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(filePath: "/Applications")
        panel.prompt = "Choose"
        panel.message = "The app that opens this file"
        guard panel.runModal() == .OK, let url = panel.url, let id = Bundle(url: url)?.bundleIdentifier else { return }
        open(with: App(id: id, name: "", path: PathTools.normalize(url.path(percentEncoded: false))))
    }

    // MARK: Changes

    func lock(_ wanted: Bool) { run?(.setLocked(items.map(\.path), wanted)) }
    func set(mode: UInt16) { if let single { run?(.setPermissions([single.path], mode)) } }

    // MARK: Checksum

    func computeSum() {
        guard let single else { return }
        sum = .running(0)
        let path = single.path
        summing = Task {
            do {
                let made = try await Checksum.sha256(path) { part in Task { @MainActor in if case .running = self.sum { self.sum = .running(part) } } }
                if !Task.isCancelled { sum = .done(made) }
            } catch {
                if !Task.isCancelled { sum = .failed((error as? Checksum.Failure)?.message ?? "The file can’t be read.") }
            }
        }
    }

    func stopSumming() {
        summing?.cancel()
        summing = nil
        if case .running = sum { sum = .none }
    }

    func copySum() { if case .done(let text) = sum { FileClipboard.shared.put(text: text) } }
}

struct InfoView: View {
    let model: InfoModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            if model.isGone {
                Text("It is no longer there.").foregroundStyle(Theme.quiet)
            } else if model.items.count > 1 {
                several
            } else if let info = model.info {
                facts(info)
                if info.size != nil, info.linkTarget == nil { rule; openWith }
                rule
                permissions(info)
                if info.size != nil, info.linkTarget == nil, !info.isOnlyInICloud { rule; checksum }
            }
        }
        .font(Font(Theme.font(12)))
        .foregroundStyle(Color(nsColor: Theme.text))
        .tint(Color(nsColor: Theme.accent))
        .padding(.init(top: 34, leading: 18, bottom: 18, trailing: 18))
        .frame(width: Theme.infoWidth, alignment: .leading)
        .background(Color(nsColor: Theme.panel))
    }

    private var rule: some View { Rectangle().fill(Color(nsColor: Theme.line)).frame(height: 1) }

    private var header: some View {
        HStack(spacing: 11) {
            if let item = model.single { Image(nsImage: Self.icon(item)).resizable().aspectRatio(contentMode: .fit).frame(width: 44, height: 44).accessibilityHidden(true) }
            VStack(alignment: .leading, spacing: 2) {
                Text(model.single.map { SmallFile.displayable($0.name) } ?? "\(model.items.count.formatted()) items")
                    .font(Font(Theme.font(14, .semibold))).lineLimit(3).truncationMode(.middle).textSelection(.enabled)
                if let kind = model.single?.kind { Text(kind).foregroundStyle(Theme.quiet) }
            }
        }
    }

    private static func icon(_ item: FileItem) -> NSImage { IconProvider.shared.icon(for: item) { _ in } }

    // MARK: Facts

    private func row(_ label: String, _ text: String, help: String? = nil) -> some View {
        GridRow(alignment: .firstTextBaseline) {
            Text(label).foregroundStyle(Theme.quiet).gridColumnAlignment(.trailing)
            Text(text).textSelection(.enabled).fixedSize(horizontal: false, vertical: true).help(help ?? "").frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }

    private func size(_ bytes: Int64) -> String { bytes.formatted(.byteCount(style: .file)) }

    private var counted: String {
        guard let contents = model.contents else { return "Counting…" }
        let text = size(contents.size) + " · " + (contents.items == 1 ? "1 item" : "\(contents.items.formatted()) items")
        return model.isCounting ? text + " so far…" : text
    }

    private var several: some View {
        VStack(alignment: .leading, spacing: 12) {
            let files = model.items.count { !$0.isFolder }, folders = model.items.count - files
            Grid(alignment: .topLeading, horizontalSpacing: 10, verticalSpacing: 5) {
                row("Selected", [files == 0 ? nil : files == 1 ? "1 file" : "\(files.formatted()) files", folders == 0 ? nil : folders == 1 ? "1 folder" : "\(folders.formatted()) folders"].compactMap(\.self).joined(separator: ", "))
                row("Size", model.contents.map { size($0.size) + (model.isCounting ? " so far…" : "") } ?? "Counting…")
                if let contents = model.contents, contents.items > 0 { row("Inside", contents.items == 1 ? "1 item" : "\(contents.items.formatted()) items") }
                if let unreadable = model.contents?.unreadable, unreadable > 0 { row("", unreadableText(unreadable)) }
            }
            rule
            lock(nil)
        }
    }

    private func unreadableText(_ count: Int) -> String { count == 1 ? "Without 1 folder that can’t be read" : "Without \(count.formatted()) folders that can’t be read" }

    private func facts(_ info: ItemInfo) -> some View {
        Grid(alignment: .topLeading, horizontalSpacing: 10, verticalSpacing: 5) {
            if let bytes = info.size {
                row("Size", size(bytes) + (bytes >= 1_000 ? "  (\(bytes.formatted()) bytes)" : ""), help: info.sizeOnDisk.map { "\(size($0)) on disk" })
            } else if info.linkTarget == nil {
                row("Size", counted, help: model.contents.map { "\(size($0.onDisk)) on disk" })
                if let unreadable = model.contents?.unreadable, unreadable > 0 { row("", unreadableText(unreadable)) }
            }
            if let picture = model.picture { row("Picture", "\(picture.width) × \(picture.height)") }
            if let target = info.linkTarget {
                row("Leads to", SmallFile.displayable(target))
                if info.resolvedTarget == nil { row("", "Nothing is there") } else if let there = info.resolvedTarget, there != target { row("In the end", SmallFile.displayable(there)) }
            }
            if let folder = info.folder { row("Where", SmallFile.displayable((folder as NSString).abbreviatingWithTildeInPath), help: folder) }
            if let created = info.created { row("Created", created.formatted(date: .abbreviated, time: .shortened)) }
            row("Changed", info.modified.formatted(date: .abbreviated, time: .shortened))
            if info.isOnlyInICloud { row("iCloud", "Not on this Mac. Open it to download it.") }
            if let commit = model.commit {
                row("Commit", "\(commit.id.prefix(7)) \(commit.subject)", help: commit.id)
                row("", "\(commit.author), \(commit.date.formatted(.relative(presentation: .named)))")
            }
        }
    }

    // MARK: Opens in

    private var openWith: some View {
        VStack(alignment: .leading, spacing: 5) {
            let choice = Binding<String> { model.ownApp?.id ?? "" } set: { id in
                if id == "…" { model.chooseApp() } else { model.open(with: model.apps.first { $0.id == id }) }
            }
            HStack {
                Text("Opens in").foregroundStyle(Theme.quiet)
                Picker("Opens in", selection: choice) {
                    Text(model.usualApp.map { "\($0.name) (usual)" } ?? "No usual app").tag("")
                    Divider()
                    ForEach(model.apps.filter { $0.id != model.usualApp?.id || $0.id == model.ownApp?.id }) { app in
                        Label { Text(app.name) } icon: { Image(nsImage: app.icon) }.tag(app.id)
                    }
                    Divider()
                    Text("Another App…").tag("…")
                }
                .labelsHidden()
            }
            Text(model.ownApp == nil ? "Choosing another app changes this file only." : "Chosen for this file only.").font(Font(Theme.font(11))).foregroundStyle(Theme.quiet)
        }
    }

    // MARK: Permissions

    private func lock(_ info: ItemInfo?) -> some View {
        let isLocked = Binding { model.isLocked } set: { model.lock($0) }
        return VStack(alignment: .leading, spacing: 2) {
            Toggle(model.items.count > 1 ? "Lock them all" : "Locked", isOn: isLocked).disabled(info?.obstacle != nil)
            Text("Can’t be changed, moved or deleted until it is unlocked.").font(Font(Theme.font(11))).foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func permissions(_ info: ItemInfo) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text("Permissions").font(Font(Theme.font(12, .semibold)))
                Spacer()
                Text("\(info.symbols)  \(info.octal)").font(Font(Theme.code(11))).foregroundStyle(Theme.quiet).textSelection(.enabled)
            }
            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 5) {
                ForEach(Array(info.rights.enumerated()), id: \.offset) { who, right in
                    GridRow {
                        Text(right.who).lineLimit(1).truncationMode(.middle).foregroundStyle(Theme.quiet)
                        if info.obstacle == nil {
                            Picker(right.who, selection: Binding { info.level(who) } set: { model.set(mode: info.mode(giving: who, $0)) }) {
                                ForEach(info.choices(who), id: \.level) { Text($0.words).tag($0.level) }
                            }
                            .labelsHidden().disabled(info.isLocked)
                        } else {
                            Text(right.words)
                        }
                    }
                }
            }
            if info.obstacle == nil, info.size != nil {
                Toggle("Can be run as a program", isOn: Binding { info.canRun } set: { model.set(mode: info.mode(running: $0)) }).disabled(info.isLocked)
            }
            if info.hasCustomRules { Text("More rules apply to it than are shown here.").foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true) }
            if let obstacle = info.obstacle { Text(obstacle).foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true) } else { lock(info).padding(.top, 3) }
        }
    }

    // MARK: Checksum

    private var checksum: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text("SHA-256").font(Font(Theme.font(12, .semibold)))
                Spacer()
                switch model.sum {
                case .none, .failed: Button("Calculate") { model.computeSum() }
                case .running: Button("Stop") { model.stopSumming() }
                case .done: Button("Copy") { model.copySum() }
                }
            }
            .controlSize(.small)
            switch model.sum {
            case .none: EmptyView()
            case .running(let part): ProgressView(value: part).tint(Color(nsColor: Theme.accentLine)).accessibilityLabel("Reading the file")
            case .done(let text): Text(text).font(Font(Theme.code(11))).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            case .failed(let why): Text(why).foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
