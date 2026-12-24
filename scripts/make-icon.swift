// Draws the app icon and writes scripts/AppIcon.icns.
//   SDKROOT=... swift scripts/make-icon.swift
import AppKit

/// On Apple's 1024-point grid: a folder whose label is a prompt, waiting for you.
func draw() {
    let plate = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 186, yRadius: 186)
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = .black.withAlphaComponent(0.3)
    shadow.shadowBlurRadius = 24
    shadow.shadowOffset = NSSize(width: 0, height: -12)
    shadow.set()
    NSColor.black.setFill()
    plate.fill()
    NSGraphicsContext.restoreGraphicsState()
    NSGradient(colors: [NSColor(srgbRed: 0.36, green: 0.33, blue: 0.96, alpha: 1), NSColor(srgbRed: 0.13, green: 0.68, blue: 0.93, alpha: 1)])!
        .draw(in: plate, angle: 60)

    let back = NSBezierPath()
    back.appendRoundedRect(NSRect(x: 236, y: 300, width: 552, height: 380), xRadius: 52, yRadius: 52)
    back.appendRoundedRect(NSRect(x: 236, y: 560, width: 250, height: 186), xRadius: 48, yRadius: 48)
    back.windingRule = .nonZero
    NSColor.white.withAlphaComponent(0.55).setFill()
    back.fill()
    let front = NSBezierPath(roundedRect: NSRect(x: 236, y: 276, width: 552, height: 344), xRadius: 56, yRadius: 56)
    NSColor.white.setFill()
    front.fill()

    let ink = NSColor(srgbRed: 0.2, green: 0.24, blue: 0.62, alpha: 1)
    ink.setStroke()
    let chevron = NSBezierPath()
    chevron.move(to: NSPoint(x: 372, y: 530))
    chevron.line(to: NSPoint(x: 460, y: 448))
    chevron.line(to: NSPoint(x: 372, y: 366))
    chevron.lineWidth = 50
    chevron.lineCapStyle = .round
    chevron.lineJoinStyle = .round
    chevron.stroke()
    let cursor = NSBezierPath()
    cursor.move(to: NSPoint(x: 536, y: 366))
    cursor.line(to: NSPoint(x: 650, y: 366))
    cursor.lineWidth = 50
    cursor.lineCapStyle = .round
    cursor.stroke()
}

let set = FileManager.default.temporaryDirectory.appending(path: "FXer-\(UUID().uuidString).iconset")
try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: set) }
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = points * scale
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4,
                                      hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        NSGraphicsContext.current?.cgContext.scaleBy(x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)
        draw()
        try bitmap.representation(using: .png, properties: [:])!
            .write(to: set.appending(path: "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"))
    }
}
let tool = Process()
tool.executableURL = URL(filePath: "/usr/bin/iconutil")
tool.arguments = ["-c", "icns", set.path, "-o", "scripts/AppIcon.icns"]
try tool.run()
tool.waitUntilExit()
print(tool.terminationStatus == 0 ? "wrote scripts/AppIcon.icns" : "iconutil failed")
