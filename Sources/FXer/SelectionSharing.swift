import AppKit
import FXCore

/// A window whose selection `fxer selection` can tell.
protocol SelectionSource: AnyObject {
    var sharedSelection: SharedSelection.Content { get }
}

/// Keeps the file that `fxer selection` reads up to date with the window used last, also while another app is in front.
final class SelectionSharing {
    static let shared = SelectionSharing()

    /// Nil in test runs, unless they bring their own.
    var store: SharedSelection? = Settings.isEphemeral ? nil : SharedSelection(in: SystemSetup.support)
    private weak var source: (any SelectionSource)?
    private var written: SharedSelection.Content?
    private var task: Task<Void, Never>?
    private let queue = DispatchQueue(label: "dev.btran.fxer.selection", qos: .userInitiated)

    /// This window came to the front, or nil when the last one closed.
    func follow(_ browser: (any SelectionSource)?) {
        source = browser
        update()
    }

    func closed(_ browser: any SelectionSource, next: (any SelectionSource)?) {
        if source === browser || source == nil { follow(next) }
    }

    /// Something may have changed there. Other windows are not asked for.
    func change(in browser: any SelectionSource) { if source === browser { update() } }

    private func update() {
        guard store != nil, task == nil else { return }
        // Holding an arrow key down should not write a file for every row.
        task = Task {
            try? await Task.sleep(for: Theme.selectionPause)
            task = nil
            write()
        }
    }

    private func write() {
        guard let store else { return }
        let content = source?.sharedSelection ?? .init(folder: nil, paths: [])
        guard content != written else { return }
        written = content
        queue.async { store.write(content) }
    }

    /// FXer quits. Nobody should take the last selection for a current one.
    func end() {
        guard let store else { return }
        self.store = nil
        queue.sync { store.remove() }
    }
}
