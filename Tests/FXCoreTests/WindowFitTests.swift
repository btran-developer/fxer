import CoreGraphics
import Testing
@testable import FXCore

@Suite struct WindowFitTests {
    @Test func itIsAsHighAsItsContentWhereThatFits() {
        #expect(WindowFit.height(of: 906, below: 32, in: 1300) == 906)
        #expect(WindowFit.height(of: 906, below: 32, in: 938) == 906)
        #expect(WindowFit.height(of: 906, below: 32, in: 937.5) == 905)
        #expect(WindowFit.height(of: 906, below: 32, in: 700) == 668)
        // Something short stays short, and nonsense from a screen that is just going doesn't make it vanish.
        #expect(WindowFit.height(of: 100, below: 32, in: 700) == 100)
        #expect(WindowFit.height(of: 906, below: 32, in: 0) == WindowFit.least)
    }

    @Test func theTitleBarStaysOnTheScreen() {
        let room = CGRect(x: 0, y: 70, width: 1440, height: 800)
        func place(_ y: CGFloat, _ height: CGFloat) -> CGFloat { WindowFit.place(CGRect(x: 400, y: y, width: 500, height: height), in: room).minY }
        #expect(place(200, 500) == 200)
        #expect(place(20, 500) == 70)
        #expect(place(500, 500) == 370)
        #expect(place(0, 800) == 70)
        // Too high all the same: then it is the bottom that is outside.
        #expect(place(70, 900) == -30)
    }
}
