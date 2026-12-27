// Draws the app icon from scripts/app-icon.svg, and from scripts/app-icon-small.svg for 16 and 32 pixels, and writes scripts/AppIcon.icns.
//   SDKROOT=... swift scripts/make-icon.swift
import AppKit

func drawing(_ name: String) -> NSImage {
    guard let art = NSImage(contentsOfFile: "scripts/\(name).svg") else { fatalError("scripts/\(name).svg can't be read") }
    return art
}
let whole = drawing("app-icon"), face = drawing("app-icon-small")

/// On Apple's 1024-point grid, where the plate is 824 wide. The drawings are just the plate.
func drawWhole() {
    let plate = NSRect(x: 100, y: 100, width: 824, height: 824)
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = .black.withAlphaComponent(0.3)
    shadow.shadowBlurRadius = 24
    shadow.shadowOffset = NSSize(width: 0, height: -12)
    shadow.set()
    NSColor(srgbRed: 0x6F / 255, green: 0xAB / 255, blue: 0xD9 / 255, alpha: 1).setFill()
    NSBezierPath(roundedRect: plate.insetBy(dx: 1, dy: 1), xRadius: 194, yRadius: 194).fill()
    NSGraphicsContext.restoreGraphicsState()
    whole.draw(in: plate)
}

/// macOS 26 puts some small icons on a grey plate. Found by trying in Puddle: at 16 points it leaves one alone
/// that has a margin at 2x, and one that fills its square at 1x.
func drawFace(margin: Bool) {
    let side: CGFloat = margin ? 832 : 1024
    face.draw(in: NSRect(x: (1024 - side) / 2, y: (1024 - side) / 2, width: side, height: side))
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
        NSGraphicsContext.current?.imageInterpolation = .high
        NSGraphicsContext.current?.cgContext.scaleBy(x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)
        if pixels <= 32 { drawFace(margin: scale == 2) } else { drawWhole() }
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
