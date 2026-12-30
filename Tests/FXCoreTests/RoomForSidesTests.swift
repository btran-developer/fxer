import Foundation
import Testing
@testable import FXCore

@Suite struct RoomForSidesTests {
    /// Plays the window: hides and shows until everything fits, as `Sides` does. A list alone fits everywhere.
    private struct Window {
        var room = RoomForSides(), shown: Set<RoomForSides.Side>
        private func need(_ shown: Set<RoomForSides.Side>) -> CGFloat { shown.count == 2 ? 891 : shown == [.preview] ? 715 : 575 }

        mutating func resize(to width: CGFloat) {
            for _ in 0..<6 {
                if need(shown) > width {
                    guard let side = room.tooNarrow(for: shown, need: need(shown)) else { return }
                    shown.remove(side)
                } else if let side = room.comesBack(in: width) { shown.insert(side) } else { return }
            }
            Issue.record("it never comes to rest at \(width)")
        }
    }

    @Test func thePlacesGiveWayAndComeBack() {
        var window = Window(shown: [.places, .preview])
        window.resize(to: 1000)
        #expect(window.shown == [.places, .preview])
        window.resize(to: 735)
        #expect(window.shown == [.preview])
        window.resize(to: 890)
        #expect(window.shown == [.preview])
        window.resize(to: 891)
        #expect(window.shown == [.places, .preview] && window.room.gone.isEmpty)
    }

    @Test func inTheNarrowestOnlyTheListStays() {
        var window = Window(shown: [.places, .preview])
        window.resize(to: 600)
        #expect(window.shown.isEmpty)
        window.resize(to: 720)
        #expect(window.shown == [.preview])
        window.resize(to: 1200)
        #expect(window.shown == [.places, .preview])
    }

    @Test func whatSomebodyOpensStays() {
        var window = Window(shown: [.places, .preview])
        window.resize(to: 735)
        window.room.open(.places)
        window.shown.insert(.places)
        window.resize(to: 735)
        #expect(window.shown == [.places])
        window.resize(to: 800)
        #expect(window.shown == [.places])
        window.resize(to: 891)
        #expect(window.shown == [.places, .preview])
        // Both were away, and one is asked for: the other then waits for room for both.
        window.resize(to: 600)
        window.resize(to: 560)
        window.room.open(.preview)
        window.shown.insert(.preview)
        window.resize(to: 735)
        #expect(window.shown == [.preview])
    }

    @Test func whatSomebodyClosesMakesRoom() {
        var window = Window(shown: [.places, .preview])
        window.resize(to: 735)
        let back = window.room.close(.preview)
        #expect(back == [.places] && window.room.gone.isEmpty)
        window.shown = Set(back)
        window.resize(to: 735)
        #expect(window.shown == [.places])
        // Nobody closed by hand is brought back.
        window.resize(to: 1500)
        #expect(window.shown == [.places])
    }

    @Test func anyWayThereEndsTheSame() {
        for start in [600, 700, 735, 800, 890, 891, 1400] as [CGFloat] {
            for end in stride(from: CGFloat(580), through: 1000, by: 5) {
                var direct = Window(shown: [.places, .preview]), around = direct
                direct.resize(to: end)
                around.resize(to: start)
                around.resize(to: end)
                #expect(direct.shown == around.shown, "from \(start) to \(end)")
            }
        }
    }
}

@Suite struct PreviewShareTests {
    @Test func aChosenWidthIsAShare() throws {
        let share = try #require(PreviewShare.share(of: 340, in: 1000))
        #expect(PreviewShare.besideList(share, in: 1000) == 340)
        #expect(PreviewShare.besideList(share, in: 1700).rounded() == 578)
        #expect(PreviewShare.besideColumns(share, in: 1000) == 340)
        #expect(PreviewShare.share(of: 340, in: 0) == nil)
    }

    @Test func bothSidesKeepTheirLeast() {
        #expect(PreviewShare.besideList(0.9, in: 1000) == 620)
        #expect(PreviewShare.besideList(0.05, in: 1000) == PreviewShare.least)
        #expect(PreviewShare.besideList(0.5, in: 600) == PreviewShare.least)
        #expect(PreviewShare.besideColumns(0.05, in: 1000) == ColumnLayout.previewLimit)
    }

    @Test func untilThenItIsTheUsualOne() {
        #expect(PreviewShare.besideList(nil, in: 1000) == 380)
        #expect(PreviewShare.besideList(nil, in: 600) == 300)
        #expect(PreviewShare.besideList(nil, in: 3000) == 720)
        #expect(PreviewShare.besideColumns(nil, in: 1000) == ColumnLayout.previewWidth(in: 1000))
    }

    @Test func focusedTheCodeComesFirst() {
        #expect(PreviewShare.focusedList(nil, in: 1200) == 236)
        // Half a screen, and the narrowest window.
        #expect(PreviewShare.focusedList(nil, in: 720) == 236)
        #expect(PreviewShare.focusedList(nil, in: 580) == 180)
        #expect(PreviewShare.focusedList(300, in: 1200) == 300)
        #expect(PreviewShare.focusedList(300, in: 700) == 260)
        #expect(PreviewShare.focusedList(20, in: 1200) == 180)
        #expect(PreviewShare.focusedList(900, in: 2000) == 420)
        #expect(PreviewShare.focusedList(nil, in: 0) == 180)
    }
}

@Suite struct ButtonLinesTests {
    private func lines(_ widths: [CGFloat], in total: CGFloat) -> [CGRect] { ButtonLines.place(widths, height: 24, gap: 6, in: total) }

    @Test func whatFitsIsInOneLine() {
        #expect(lines([50, 60, 70], in: 192) == [CGRect(x: 0, y: 0, width: 50, height: 24), CGRect(x: 56, y: 0, width: 60, height: 24), CGRect(x: 122, y: 0, width: 70, height: 24)])
        #expect(lines([], in: 100).isEmpty)
    }

    @Test func theRestGoesBelow() {
        #expect(lines([50, 60, 70], in: 191).map(\.origin) == [CGPoint(x: 0, y: 0), CGPoint(x: 56, y: 0), CGPoint(x: 0, y: 30)])
    }

    @Test func oneThatIsTooWideHasALineOfItsOwn() {
        #expect(lines([50, 300, 40], in: 200) == [CGRect(x: 0, y: 0, width: 50, height: 24), CGRect(x: 0, y: 30, width: 200, height: 24), CGRect(x: 0, y: 60, width: 40, height: 24)])
        #expect(lines([50], in: 0) == [CGRect(x: 0, y: 0, width: 0, height: 24)])
    }
}

@Suite struct EachOnceTests {
    @Test func aFileInTwoSectionsIsOneFile() {
        func item(_ path: String, _ section: ChangeSection) -> FileItem {
            var made = FileItem(path: path, name: PathTools.name(of: path), size: 10)
            made.change = ChangedFile(path: path, original: nil, kind: .modified, section: section)
            return made
        }
        let rows = [item("/a/one.ts", .staged), item("/a/two.ts", .staged), item("/a/one.ts", .notStaged)]
        #expect(rows.eachOnce.map(\.path) == ["/a/one.ts", "/a/two.ts"])
        #expect(rows.eachOnce.first?.change?.section == .staged)
        #expect([FileItem]().eachOnce.isEmpty)
    }
}
