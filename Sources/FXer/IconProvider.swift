import AppKit
import FXCore
import UniformTypeIdentifiers

/// File icons without waiting: a generic one at once, the item's own a moment later.
final class IconProvider {
    static let shared = IconProvider()

    /// NSImage is safe to hand over once nobody else is drawing into it.
    private struct Handover: @unchecked Sendable { let image: NSImage }

    private let queue = DispatchQueue(label: "dev.btran.fxer.icons", qos: .userInitiated)
    private let own = NSCache<NSString, NSImage>()
    private var generic: [String: NSImage] = [:]

    func icon(for item: FileItem, whenReady: @escaping (NSImage) -> Void) -> NSImage {
        guard item.isFolder || item.isPackage else { return genericIcon(for: item) }

        let key = "\(item.path)|\(item.modified.timeIntervalSince1970)" as NSString
        if let cached = own.object(forKey: key) { return cached }
        let path = item.path, isFolder = item.isFolder, plain = Handover(image: Pictures.folder)
        Task {
            let made = await withCheckedContinuation { continuation in
                queue.async {
                    let image = NSWorkspace.shared.icon(forFile: path)
                    // Only the plain ones are ours. Downloads, a folder with a picture or a colour, and apps keep theirs.
                    continuation.resume(returning: Handover(image: isFolder && Self.isPlain(image) ? plain.image : image))
                }
            }
            own.setObject(made.image, forKey: key)
            whenReady(made.image)
        }
        return genericIcon(for: item)
    }

    /// Compared by what they look like: macOS does not say where an icon comes from.
    private nonisolated static func isPlain(_ image: NSImage) -> Bool { pixels(image) == plainPixels }
    private nonisolated static let plainPixels = pixels(NSWorkspace.shared.icon(for: .folder))

    private nonisolated static func pixels(_ image: NSImage) -> Data? {
        let side = 32
        guard let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        var area = NSRect(x: 0, y: 0, width: side, height: side)
        guard let picture = image.cgImage(forProposedRect: &area, context: nil, hints: nil) else { return nil }
        context.draw(picture, in: area)
        return context.data.map { Data(bytes: $0, count: side * side * 4) }
    }

    /// For something that isn't on the disk, by its name alone.
    func icon(named name: String) -> NSImage { genericIcon(for: FileItem(path: "/" + name, name: name, isFolder: false)) }

    #if DEBUG || FXER_TOOLS
    /// Asks macOS anew for every kind.
    func forget() { generic = [:] }
    #endif

    private func genericIcon(for item: FileItem) -> NSImage {
        let ext = (item.name as NSString).pathExtension.lowercased()
        let key = item.isFolder ? "/folder" : item.isPackage ? "/package" : item.isBrokenLink ? "/broken"
            : ext.isEmpty && item.isExecutable ? "/executable" : ext
        if let cached = generic[key] { return cached }
        if key == "/folder" { return Pictures.folder }
        let type: UTType = switch key {
        case "/package": ext == "app" ? .application : .package
        case "/executable": .unixExecutable
        case "", "/broken": .data
        default: UTType(filenameExtension: ext, conformingTo: .data) ?? .data
        }
        let image = NSWorkspace.shared.icon(for: type)
        generic[key] = image
        return image
    }
}
