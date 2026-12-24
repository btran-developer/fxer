import Synchronization

/// Shared between a running operation and whoever watches it. Safe from any thread.
public final class OperationControl: Sendable {
    public struct Progress: Sendable, Equatable {
        public var current = ""
        public var done: Int64 = 0
        /// Zero while it is not known yet.
        public var total: Int64 = 0

        public var fraction: Double? { total > 0 ? min(1, Double(done) / Double(total)) : nil }
    }

    private struct State {
        var progress = Progress()
        var isCancelled = false
    }

    private let state = Mutex(State())

    public init() {}

    public var progress: Progress { state.withLock { $0.progress } }
    public var isCancelled: Bool { state.withLock { $0.isCancelled } }
    public func cancel() { state.withLock { $0.isCancelled = true } }

    /// Pretends to be halfway, for a picture.
    public func showSample() { update { $0.total = 3_400_000_000; $0.done = 1_300_000_000 } }

    func update(_ change: (inout Progress) -> Void) { state.withLock { change(&$0.progress) } }
    func checkCancelled() throws { if isCancelled { throw OperationError.cancelled } }
}
