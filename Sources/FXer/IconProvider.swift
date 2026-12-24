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
        let path = item.path
        Task {
            let made = await withCheckedContinuation { continuation in
                queue.async { continuation.resume(returning: Handover(image: NSWorkspace.shared.icon(forFile: path))) }
            }
            own.setObject(made.image, forKey: key)
            whenReady(made.image)
        }
        return genericIcon(for: item)
    }

    private func genericIcon(for item: FileItem) -> NSImage {
        let ext = (item.name as NSString).pathExtension.lowercased()
        let key = item.isFolder ? "/folder" : item.isPackage ? "/package" : item.isBrokenLink ? "/broken"
            : ext.isEmpty && item.isExecutable ? "/executable" : ext
        if let cached = generic[key] { return cached }
        let type: UTType = switch key {
        case "/folder": .folder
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
