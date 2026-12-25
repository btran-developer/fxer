import CoreGraphics
import Foundation
import ImageIO
import QuickLookThumbnailing
import Synchronization
import UniformTypeIdentifiers

/// Small pictures of files, for the icon view.
///
/// Only a few are made at a time, those nobody waits for any more are not made, and they are kept up to a fixed amount
/// of memory. Nothing is fetched from iCloud. Whoever gets nil shows the ordinary icon.
public final class Thumbnails: Sendable {
    private struct Key: Hashable { let device: Int32, inode: UInt64, modified: Int64, size: Int64, side: Int }
    private struct Kept { let image: CGImage?, cost: Int; var used: Int }
    private struct Store { var kept: [Key: Kept] = [:], cost = 0, clock = 0 }

    /// Larger ones take too long, and a picture that claims to be huge could fill the memory.
    static let fileLimit: Int64 = 200_000_000
    static let pixelLimit = 150_000_000

    private let limit: Int
    private let store = Mutex(Store())
    private let queue = OperationQueue()
    let made = Mutex(0)

    /// - Parameters:
    ///   - limit: bytes of memory to keep.
    public init(limit: Int = 96_000_000, atOnce: Int = 4) {
        self.limit = limit
        queue.maxConcurrentOperationCount = atOnce
        queue.qualityOfService = .userInitiated
    }

    /// Whether this kind of file can have one. By name, so that a list can ask for every row.
    public static func canShow(_ name: String) -> Bool { kind(name) != nil }

    private enum Kind { case picture, document }

    private static func kind(_ name: String) -> Kind? {
        guard let type = UTType(filenameExtension: FileKind.fileExtension(of: name)) else { return nil }
        if type.conforms(to: .image) { return .picture }
        return type.conforms(to: .pdf) || type.conforms(to: .movie) && !type.identifier.contains("mpeg-2-transport-stream") ? .document : nil
    }

    /// `side` is the longer side in real pixels. Nil when there is nothing to show; throws only when cancelled.
    public func image(for path: String, side: Int) async throws -> CGImage? {
        guard let kind = Self.kind(PathTools.name(of: path)) else { return nil }
        let (key, found): (Key?, Kept?) = try await FolderReader.run(on: queue) { isCancelled in
            guard let stamp = Stamp(path, followingLink: true), stamp.type == S_IFREG, !stamp.isElsewhere, stamp.size <= Self.fileLimit || kind == .document else { return (nil, nil) }
            let key = Key(device: stamp.device, inode: stamp.inode, modified: stamp.modified, size: stamp.size, side: side)
            if let kept = self.kept(key) { return (key, kept) }
            guard kind == .picture else { return (key, nil) }
            let image = Self.picture(path, side: side)
            // It may have been rewritten meanwhile. Then this belongs to no key.
            guard !isCancelled(), stamp.isUnchanged(from: Stamp(path, followingLink: true)) else { return (nil, Kept(image: image, cost: 0, used: 0)) }
            return (key, self.keep(image, key))
        }
        if let found { return found.image }
        guard let key else { return nil }
        // PDF files and films go to macOS's own service, which reads them in a process of its own, away from FXer's files.
        let image = await Self.document(path, side: side)
        try Task.checkCancellation()
        return keep(image, key).image
    }

    public func forgetAll() { store.withLock { $0.kept = [:]; $0.cost = 0 } }

    var cost: Int { store.withLock { $0.cost } }
    var count: Int { store.withLock { $0.kept.count } }

    private func kept(_ key: Key) -> Kept? {
        store.withLock {
            $0.clock += 1
            $0.kept[key]?.used = $0.clock
            return $0.kept[key]
        }
    }

    @discardableResult private func keep(_ image: CGImage?, _ key: Key) -> Kept {
        made.withLock { $0 += 1 }
        // That a file has none is worth remembering too.
        let cost = image.map { $0.bytesPerRow * $0.height } ?? 200
        return store.withLock {
            $0.clock += 1
            let new = Kept(image: image, cost: cost, used: $0.clock)
            if let old = $0.kept.updateValue(new, forKey: key) { $0.cost -= old.cost }
            $0.cost += cost
            if $0.cost > limit {
                // Down to three quarters, or every new one would have to sort them all.
                for (key, old) in $0.kept.sorted(by: { $0.value.used < $1.value.used }) {
                    if $0.cost <= limit * 3 / 4 { break }
                    $0.kept[key] = nil
                    $0.cost -= old.cost
                }
            }
            return new
        }
    }

    private static func picture(_ path: String, side: Int) -> CGImage? {
        Disk.withoutDownloads {
            guard let source = Picture.source(path) else { return nil }
            let index = CGImageSourceGetPrimaryImageIndex(source)
            guard let info = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any],
                  let width = info[kCGImagePropertyPixelWidth] as? Int, let height = info[kCGImagePropertyPixelHeight] as? Int,
                  width > 0, height > 0, width <= pixelLimit / height else { return nil }
            return CGImageSourceCreateThumbnailAtIndex(source, index, [
                kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: min(side, max(width, height)),
                kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceShouldCacheImmediately: true,
            ] as CFDictionary)
        }
    }

    private static func document(_ path: String, side: Int) async -> CGImage? {
        let request = QLThumbnailGenerator.Request(fileAt: URL(filePath: path), size: CGSize(width: side, height: side), scale: 1, representationTypes: .thumbnail)
        let handle = Unchecked(value: request)
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                QLThumbnailGenerator.shared.generateBestRepresentation(for: handle.value) { made, _ in continuation.resume(returning: made?.cgImage) }
            }
        } onCancel: {
            QLThumbnailGenerator.shared.cancel(handle.value)
        }
    }

    /// Only ever given back to the service it was made for, which may be called from anywhere.
    private struct Unchecked: @unchecked Sendable { let value: QLThumbnailGenerator.Request }
}
