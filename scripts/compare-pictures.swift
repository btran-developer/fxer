// Compares DIR/before/*.png with DIR/now/*.png, for scripts/pictures.sh.
// Prints one line for each, and puts both side by side in DIR/changed when they differ, with a frame around the part that does.
import AppKit

let root = CommandLine.arguments[1]

struct Picture {
    let width: Int, height: Int, bytes: [UInt8], image: CGImage

    init?(_ path: String) {
        guard let source = CGImageSourceCreateWithURL(URL(filePath: path) as CFURL, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        (width, height, self.image) = (image.width, image.height, image)
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let isDrawn = bytes.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(data: buffer.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
                                          space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            return true
        }
        guard isDrawn else { return nil }
        self.bytes = bytes
    }

    /// How many pixels differ by more than rounding, and where, from the top left.
    func difference(from other: Picture) -> (count: Int, area: CGRect) {
        guard width == other.width, height == other.height else { return (max(width * height, other.width * other.height), CGRect(x: 0, y: 0, width: width, height: height)) }
        var count = 0, left = width, right = 0, top = height, bottom = 0
        for y in 0..<height {
            for x in 0..<width {
                let at = (y * width + x) * 4
                guard (0..<4).contains(where: { abs(Int(bytes[at + $0]) - Int(other.bytes[at + $0])) > 3 }) else { continue }
                count += 1
                (left, right, top, bottom) = (min(left, x), max(right, x), min(top, y), max(bottom, y))
            }
        }
        return (count, count == 0 ? .zero : CGRect(x: left, y: top, width: right - left + 1, height: bottom - top + 1))
    }
}

func names(_ folder: String) -> Set<String> { Set(((try? FileManager.default.contentsOfDirectory(atPath: root + "/" + folder)) ?? []).filter { $0.hasSuffix(".png") }) }

func save(_ before: Picture, _ now: Picture, _ area: CGRect, to path: String) {
    let gap = 40, width = before.width + gap + now.width, height = max(before.height, now.height)
    guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
    context.setFillColor(gray: 0.5, alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    context.draw(before.image, in: CGRect(x: 0, y: height - before.height, width: before.width, height: before.height))
    context.draw(now.image, in: CGRect(x: before.width + gap, y: height - now.height, width: now.width, height: now.height))
    context.setStrokeColor(red: 1, green: 0, blue: 0.4, alpha: 1)
    context.setLineWidth(4)
    for x in [0, before.width + gap] {
        context.stroke(CGRect(x: CGFloat(x) + area.minX, y: CGFloat(height) - area.maxY, width: area.width, height: area.height).insetBy(dx: -6, dy: -6))
    }
    guard let image = context.makeImage(), let file = CGImageDestinationCreateWithURL(URL(filePath: path) as CFURL, "public.png" as CFString, 1, nil) else { return }
    CGImageDestinationAddImage(file, image, nil)
    CGImageDestinationFinalize(file)
}

let before = names("before"), now = names("now")
var changed = 0
for name in before.union(now).sorted() {
    guard let new = Picture("\(root)/now/\(name)") else { print("FAIL  \(name): this version makes no such picture any more"); continue }
    guard let old = Picture("\(root)/before/\(name)") else { print("NEW  \(name): the version before made none"); continue }
    let (count, area) = new.difference(from: old)
    if count == 0 { print("same  \(name)"); continue }
    changed += 1
    save(old, new, area, to: "\(root)/changed/\(name)")
    print("CHANGED  \(name): \(count) pixels, within \(Int(area.width)) × \(Int(area.height)) at \(Int(area.minX)), \(Int(area.minY)). See \(root)/changed/\(name)")
}
// Every scene shows something of its own. One that looks like another was not set up, and "same" says nothing about it.
let scenes = now.sorted().compactMap { name in Picture("\(root)/now/\(name)").map { (name, $0) } }
for (index, scene) in scenes.enumerated() {
    guard let twin = scenes[..<index].first(where: { $0.1.width == scene.1.width && $0.1.height == scene.1.height && $0.1.bytes == scene.1.bytes }) else { continue }
    print("FAIL  \(scene.0): the same picture as \(twin.0), so it checks nothing. While the Mac is locked, the sidebar doesn't go away")
}
print("\(changed) of \(before.union(now).count) pictures changed")
