import AppKit
import FXCore

/// Where everything in the sky belongs. All of it was made for FXer. Colours are in `Theme`.
///
/// Whatever belongs to the top right is measured from that corner, and the rest from the bottom left, so nothing is ever stretched.
nonisolated enum Artwork {
    /// A painted cloud, from `Resources/Clouds`. `design/after-the-rain/clouds/paint.py` paints them and prints these places.
    struct Cloud: Sendable {
        let name: String
        let bounds: CGRect
        /// Those farther away let some of the sky through.
        let opacity: Float

        init(_ name: String, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, opacity: Float = 1) {
            self.name = name
            bounds = CGRect(x: x, y: y, width: width, height: height)
            self.opacity = opacity
        }
    }

    /// A shaft of light, falling to the left. `middle` is where it crosses the places, as a share of the height.
    struct Beam: Sendable { let middle: CGFloat, width: CGFloat, strength: CGFloat }

    /// One streak of rain, from its top.
    struct Streak: Sendable { let x: CGFloat, y: CGFloat, dx: CGFloat, dy: CGFloat }

    static func streaks(_ text: String) -> [Streak] { numbers(text).map { Streak(x: $0[0], y: $0[1], dx: $0[2], dy: $0[3]) } }

    private static func numbers(_ text: String) -> [[CGFloat]] {
        text.split(separator: " ").map { $0.split(separator: ",").map { CGFloat(Double($0)!) } }
    }

    static let rainFar = Cloud("rainFar", -4, -247, 243, 97, opacity: 0.7)
    static let rainNear = Cloud("rainNear", -84, -220, 317, 156)
    static let rainTop = Cloud("rainTop", -428, -15, 457, 90, opacity: 0.95)
    static let clearLow = Cloud("clearLow", -23, -158, 225, 71, opacity: 0.9)
    static let stormFar = Cloud("stormFar", -61, -301, 317, 163, opacity: 0.8)
    static let stormNear = Cloud("stormNear", -113, -196, 335, 168)
    static let stormTop = Cloud("stormTop", -505, -23, 531, 97)
    static let stillTop = Cloud("stillTop", -227, 12, 128, 38, opacity: 0.9)
    /// Along the bottom of the window. Its right end continues its left one.
    static let strip = Cloud("strip", 0, -74, 640, 74, opacity: 0.95)

    // The pictures of the other themes, from `Resources/Scenes`: `design/more-themes/paint.py`. They have their colours already.
    static let air = Cloud("air", 0, -320, 640, 320)
    /// Repeated like the strip.
    static let ground = Cloud("ground", 0, -172, 640, 172)
    /// With less of the meadow than this, only the head of the door would look over the edge of a small window.
    static let doorNeeds: CGFloat = 80
    static let sceneTop = Cloud("top", -620, 0, 620, 56)

    static func clouds(in weather: Weather, _ theme: WindowTheme) -> [Cloud] {
        guard theme == .rain else { return [air, ground, sceneTop] }
        switch weather {
        case .clear: return [clearLow, strip]
        case .rain: return [rainTop, rainFar, rainNear, strip]
        case .storm: return [stormTop, stormFar, stormNear, strip]
        case .still: return [stillTop, clearLow, strip]
        }
    }

    static let beamAngle = CGFloat.pi / 180 * 24
    /// Measured from the left edge: about the middle of the places.
    static let beamCrossing: CGFloat = 150
    static let clearBeams = [Beam(middle: 0.2, width: 74, strength: 1), Beam(middle: 0.42, width: 26, strength: 0.8), Beam(middle: 0.63, width: 110, strength: 1)]
    /// While it rains, one opening in the clouds.
    static let rainBeams = [Beam(middle: 0.4, width: 120, strength: 0.5)]

    static let rainStreaks = streaks("52,-273,-3.2,15 36,-283,-3.3,15 184,-92,-4.2,19 49,-160,-2.9,13 39,-272,-2.8,13 186,-84,-4.3,20 161,-250,-3,14 128,-110,-4.5,20 177,-277,-3.8,17 136,-168,-2.7,12 98,-277,-4.7,21 174,-158,-3,14 182,-151,-4.5,21 171,-168,-3.3,15 122,-188,-2.6,12 65,-89,-2.3,11 15,-137,-2.9,13 110,-177,-3.1,14 199,-249,-3.3,15 45,-136,-2.9,13")
    static let rainStreaksTop = streaks("-358,30,-3,14 -248,36,-2.5,11 -517,11,-4.2,19 -218,11,-3.1,14 -454,19,-2.3,11 -173,36,-4.7,21 -153,38,-2.2,10 -394,39,-4.2,19 -328,38,-3.8,17 -108,13,-2.7,12 -310,7,-3.2,15 -31,15,-2.2,10 -526,8,-4.3,19 -354,13,-2.5,11")
    static let stormStreaks = streaks("89,-43,-5.3,24 132,-43,-5.7,26 8,-77,-5.8,26 92,-22,-3.3,15 68,-105,-4.6,21 82,-134,-3.6,16 42,-21,-5.2,24 26,-36,-3.4,15 88,-120,-3,14 123,-110,-3.6,16 138,-26,-3.8,17 135,-68,-5,23 32,-17,-5,23 135,-23,-3.9,18 53,-115,-3.4,15 13,-98,-4.8,22 4,-51,-4,18 46,-33,-4.4,20 47,-75,-5.1,23 12,-13,-3,14 106,-30,-3,14 111,-90,-4.7,21 5,-130,-3.5,16 134,-111,-5.2,24 130,-17,-4,18 52,-70,-5.3,24 19,-42,-5.3,24 121,-131,-5.8,26 16,-93,-4.8,22 129,-93,-5.7,26 78,-97,-3.9,18 28,-126,-3.4,16 98,-10,-3.4,16 11,-12,-4.6,21 59,-106,-4.7,22 116,-79,-4.2,19 12,-21,-3.1,14 71,-30,-3.4,15 104,-16,-4.8,22 111,-123,-4.3,19 24,-30,-3.8,17 66,-10,-5.5,25 137,-79,-4.4,20 103,-76,-3.8,17 59,-118,-4.1,19 138,-15,-4.8,22")
}
