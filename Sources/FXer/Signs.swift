import AppKit
import FXCore

/// The small signs, which belong to the theme: what stands for changes inside a folder, and for the weather of a project.
extension Pictures {
    /// In a folder's row and between the folders of the path: a drop, a comet or a keyhole. It takes the colour of whoever shows it.
    static var inside: NSImage {
        guard Look.shared.theme != .rain else { return NSImage(systemSymbolName: Theme.Icon.drop, accessibilityDescription: nil) ?? NSImage() }
        let made = inside(.black)
        made.isTemplate = true
        return made
    }

    /// In a colour of its own.
    static func inside(_ colour: NSColor) -> NSImage {
        let theme = Look.shared.theme
        if theme == .rain { return symbol(Theme.Icon.drop, size: 8.5, [colour]) ?? NSImage() }
        return drawn(8, 11) { context in
            if theme == .dusk {
                dot(context, 2.3, 8, 1.9, colour)
                line(context, 3.4, 5.8, 7.2, 1.6, 1.4, colour)
            } else {
                dot(context, 4, 3.5, 2.7, colour)
                context.addLines(between: [CGPoint(x: 2.7, y: 5.9), CGPoint(x: 5.3, y: 5.9), CGPoint(x: 6.1, y: 10.2), CGPoint(x: 1.9, y: 10.2)])
                context.setFillColor(colour.cgColor)
                context.fillPath()
            }
        }
    }

    /// In the button for changes. Clear has nothing to commit, and a storm is a conflict.
    static func sign(_ weather: Weather) -> NSImage? {
        switch Look.shared.theme {
        case .rain:
            switch weather {
            case .clear, .still: symbol(Theme.Icon.clear, size: 11, [Theme.warm])
            case .rain: symbol(Theme.Icon.rain, size: 11, [Theme.folder.front, Theme.mark])
            case .storm: symbol(Theme.Icon.storm, size: 11, [Theme.secondary, Theme.warm])
            }
        case .dusk:
            drawn(15, 13) { context in
                switch weather {
                case .clear, .still:
                    for (x, y, toX, toY) in [(3.6, 6.6, 9, 1.4), (5, 8, 12.6, 1.2), (6.6, 9.6, 13, 5.2)] as [(CGFloat, CGFloat, CGFloat, CGFloat)] { line(context, x, y, toX, toY, 1.1, Theme.mark) }
                    dot(context, 2.4, 9.6, 2, Theme.warm)
                case .rain:
                    // A thread with one loop in it.
                    context.move(to: CGPoint(x: 0.8, y: 10))
                    context.addCurve(to: CGPoint(x: 10.4, y: 5), control1: CGPoint(x: 4, y: 10.4), control2: CGPoint(x: 10.4, y: 9.6))
                    context.addCurve(to: CGPoint(x: 4.6, y: 5), control1: CGPoint(x: 10.4, y: 1), control2: CGPoint(x: 4.6, y: 1))
                    context.addCurve(to: CGPoint(x: 14, y: 9.4), control1: CGPoint(x: 4.6, y: 9.4), control2: CGPoint(x: 10.6, y: 10.4))
                    stroke(context, 1.5, Theme.mark)
                case .storm:
                    line(context, 4.5, 5.3, 9.5, 0.9, 1.2, Theme.red)
                    line(context, 9.5, 9, 14.4, 4.7, 1.2, Theme.red)
                    dot(context, 2.3, 7.5, 1.9, Theme.warm)
                    dot(context, 7.3, 11.1, 1.7, Theme.warm)
                }
            }
        case .door:
            drawn(15, 13) { context in
                func arch(_ inset: CGFloat) -> CGPath {
                    let left = 2.5 + inset, right = 12.5 - inset, radius = (right - left) / 2, path = CGMutablePath()
                    path.move(to: CGPoint(x: left, y: 11.7))
                    path.addLine(to: CGPoint(x: left, y: inset + radius))
                    path.addArc(center: CGPoint(x: left + radius, y: inset + radius), radius: radius, startAngle: .pi, endAngle: 0, clockwise: false)
                    path.addLine(to: CGPoint(x: right, y: 11.7))
                    path.closeSubpath()
                    return path
                }
                func fill(_ path: CGPath, _ colour: NSColor) {
                    context.addPath(path)
                    context.setFillColor(colour.cgColor)
                    context.fillPath()
                }
                func leaf(_ corners: [(CGFloat, CGFloat)], _ colour: NSColor) {
                    let path = CGMutablePath()
                    path.addLines(between: corners.map { CGPoint(x: $0.0, y: $0.1) })
                    path.closeSubpath()
                    fill(path, colour)
                }
                fill(arch(0), Theme.secondary)
                switch weather {
                case .clear, .still:
                    fill(arch(1.2), Theme.folder.front)
                    dot(context, 9.8, 7.2, 0.8, Theme.folder.light)
                case .rain:
                    // Light comes through on the right of the leaf.
                    fill(arch(1.2), Theme.page)
                    fill(arch(1.2), Theme.warm.withAlphaComponent(0.45))
                    context.saveGState()
                    context.addPath(arch(1.2))
                    context.clip()
                    leaf([(3, 0), (8, 1.4), (8, 11.7), (3, 11.7)], Theme.folder.front)
                    context.restoreGState()
                case .storm:
                    fill(arch(1.2), Theme.red)
                    leaf([(3.7, 3), (0.4, 1.6), (0.4, 12.2), (3.7, 11.7)], Theme.secondary)
                }
                context.setFillColor(Theme.secondary.cgColor)
                context.fill(CGRect(x: 1, y: 11.7, width: 13, height: 1.3))
            }
        }
    }

    /// y counts from the top. The colours are asked for as it is drawn, so it follows light and dark.
    private static func drawn(_ width: CGFloat, _ height: CGFloat, _ draw: @escaping (CGContext) -> Void) -> NSImage {
        NSImage(size: NSSize(width: width, height: height), flipped: true) { area in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.scaleBy(x: area.width / width, y: area.height / height)
            draw(context)
            return true
        }
    }

    private static func dot(_ context: CGContext, _ x: CGFloat, _ y: CGFloat, _ radius: CGFloat, _ colour: NSColor) {
        context.setFillColor(colour.cgColor)
        context.fillEllipse(in: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2))
    }

    private static func line(_ context: CGContext, _ x: CGFloat, _ y: CGFloat, _ toX: CGFloat, _ toY: CGFloat, _ width: CGFloat, _ colour: NSColor) {
        context.move(to: CGPoint(x: x, y: y))
        context.addLine(to: CGPoint(x: toX, y: toY))
        stroke(context, width, colour)
    }

    private static func stroke(_ context: CGContext, _ width: CGFloat, _ colour: NSColor) {
        context.setLineCap(.round)
        context.setLineWidth(width)
        context.setStrokeColor(colour.cgColor)
        context.strokePath()
    }
}
