/// How soon to look again when something keeps changing. A few changes show at once.
/// A build or a download that goes on and on is followed every two seconds, which is enough to see and costs little.
public struct Pace: Sendable {
    private var last: ContinuousClock.Instant?
    private var streak = 0

    public init() {}

    /// In the middle of a long series.
    public var isBusy: Bool { streak > 3 }

    /// How long to wait before the next look, which is then taken to happen.
    public mutating func wait(at now: ContinuousClock.Instant = .now) -> Duration {
        guard let last, now - last < .seconds(4) else {
            streak = 0
            last = now
            return .zero
        }
        streak += 1
        let gap: Duration = switch streak {
        case ...3: .zero
        case ...6: .milliseconds(500)
        case ...10: .seconds(1)
        default: .seconds(2)
        }
        let next = max(now, last + gap)
        self.last = next
        return next - now
    }
}
