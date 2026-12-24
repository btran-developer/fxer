import Testing
@testable import FXCore

@Suite struct PaceTests {
    @Test func aFewAtOnceAndManySlower() {
        var pace = Pace(), now = ContinuousClock.now
        for _ in 0..<4 { #expect(pace.wait(at: now) == .zero); now += .milliseconds(100) }
        #expect(!pace.isBusy)
        // A minute of steady changes, looking again as soon as allowed.
        let end = now + .seconds(60)
        var looks = 0
        while now < end {
            now += pace.wait(at: now) + .milliseconds(50)
            looks += 1
        }
        #expect(pace.isBusy && (28...42).contains(looks))
        // Quiet for a while: at once again.
        now += .seconds(5)
        #expect(pace.wait(at: now) == .zero && !pace.isBusy)
    }
}
