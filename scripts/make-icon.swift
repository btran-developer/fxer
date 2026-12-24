// Draws the app icon from scripts/app-icon.svg and writes scripts/AppIcon.icns.
//   SDKROOT=... swift scripts/make-icon.swift
import AppKit

guard let art = NSImage(contentsOfFile: "scripts/app-icon.svg") else { fatalError("scripts/app-icon.svg can't be read") }

/// On Apple's 1024-point grid. In the drawing, the plate is 140 of 150 units wide, 5 from each edge, with corners of 33.
func draw() {
    let unit = 824.0 / 140, plate = NSRect(x: 100, y: 100, width: 824, height: 824)
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = .black.withAlphaComponent(0.3)
    shadow.shadowBlurRadius = 24
    shadow.shadowOffset = NSSize(width: 0, height: -12)
    shadow.set()
    NSColor(srgbRed: 0x1D / 255, green: 0x5F / 255, blue: 0x9B / 255, alpha: 1).setFill()
    NSBezierPath(roundedRect: plate.insetBy(dx: 1, dy: 1), xRadius: 33 * unit, yRadius: 33 * unit).fill()
    NSGraphicsContext.restoreGraphicsState()
    art.draw(in: plate.insetBy(dx: -5 * unit, dy: -5 * unit))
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
