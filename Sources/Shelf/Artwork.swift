import Foundation
import AVFoundation
import AppKit
import CoreImage
import ImageIO
import SwiftUI

/// Cover art. The first time a library is opened every cover is read out of its file and saved
/// in the sizes the app draws, so later nothing is read or decoded while you scroll.
///   covers/  the large picture, decoded only for the few big views
///   thumbs/  small copy, all of them held in memory
///   crate/   the leaning record-crate version, all of them held in memory
@MainActor
final class Artwork: ObservableObject {
    static let shared = Artwork()
    @Published var tick = 0
    @Published var progress: String?          // "120/328" while pictures are being made for the first time

    private var thumbs: [String: NSImage] = [:]
    private var leans: [String: NSImage] = [:]
    private var none: Set<String> = []        // albums with no picture, so they aren't searched again
    private let large: NSCache<NSString, NSImage> = { let c = NSCache<NSString, NSImage>(); c.countLimit = 24; return c }()
    private var largeLoading: Set<String> = []

    private var queue: [(id: String, path: String)] = []
    private var pending: Set<String> = []
    private var workers = 0
    private var toMake: Set<String> = []
    private var making = 0
    private var unannounced = 0
    private var announced = Date.distantPast

    nonisolated static var folders: [URL] { ["covers", "thumbs", "crate72"].map { Library.supportDir.appendingPathComponent($0) } }
    nonisolated static func files(_ id: String) -> (cover: URL, thumb: URL, lean: URL, none: URL) {
        let k = stableKey(id), f = folders
        return (f[0].appendingPathComponent(k + ".jpg"), f[1].appendingPathComponent(k + ".jpg"),
                f[2].appendingPathComponent(k + ".png"), f[0].appendingPathComponent(k + ".none"))
    }
    private static func makeFolders() { for d in folders { try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true) } }
    init() { Artwork.makeFolders() }

    /// Get every album's pictures into memory, making the ones that aren't on disk yet.
    func prepare(_ albums: [Album]) {
        for a in albums {
            guard let path = a.tracks.first?.path, thumbs[a.id] == nil, !none.contains(a.id), !pending.contains(a.id) else { continue }
            let f = Artwork.files(a.id)
            if !FileManager.default.fileExists(atPath: f.thumb.path), !FileManager.default.fileExists(atPath: f.none.path) { toMake.insert(a.id); making += 1 }
            pending.insert(a.id); queue.append((a.id, path))
        }
        if making > 0 { progress = "\(making - toMake.count)/\(making)" }
        work()
    }

    /// Throw the saved pictures away and make them again, for when the art inside the files has changed.
    func rebuild(_ albums: [Album]) {
        // not while the files are out of reach, or the saved pictures would be lost
        guard pending.isEmpty, let file = albums.first?.tracks.first?.path, FileManager.default.fileExists(atPath: file) else { return }
        for d in Artwork.folders { try? FileManager.default.removeItem(at: d) }
        Artwork.makeFolders()
        thumbs = [:]; leans = [:]; none = []; large.removeAllObjects(); AccentStore.cache = [:]
        tick += 1
        prepare(albums)
    }

    func image(for album: Album) -> NSImage? { image(id: album.id, path: album.tracks.first?.path) }
    func image(for track: Track) -> NSImage? { image(id: track.albumID, path: track.path) }

    /// The small picture.
    func image(id: String, path: String?) -> NSImage? {
        if let m = thumbs[id] { return m }
        if let path, !none.contains(id), !pending.contains(id) {
            pending.insert(id); queue.insert((id, path), at: 0); work()
        }
        return nil
    }

    /// The large picture for big views; the small one stands in while it is being decoded.
    func full(id: String, path: String?) -> NSImage? {
        if let m = large.object(forKey: id as NSString) { return m }
        let small = image(id: id, path: path)
        if small != nil, !largeLoading.contains(id) {
            largeLoading.insert(id)
            Task.detached(priority: .userInitiated) {
                let cg = Artwork.decode(Artwork.files(id).cover, max: 1200).map(Artwork.ready)
                await MainActor.run {
                    if let cg { self.large.setObject(Artwork.wrap(cg), forKey: id as NSString); self.tick += 1 }
                    self.largeLoading.remove(id)
                }
            }
        }
        return small
    }

    /// The record-crate version.
    func leaned(id: String, path: String?) -> NSImage? {
        if let m = leans[id] { return m }
        _ = image(id: id, path: path)
        return nil
    }

    // MARK: the work, off the main thread

    private struct Made { let id: String; let thumb: CGImage?; let lean: CGImage?; let accent: Color? }

    private func work() {
        while workers < 6, workers < queue.count {
            workers += 1
            Task.detached(priority: .userInitiated) {
                while let job = await self.next() {
                    let made = await Artwork.load(job.id, job.path)
                    await self.store(made)
                }
            }
        }
    }

    private func next() -> (id: String, path: String)? {
        if queue.isEmpty { workers -= 1; return nil }
        return queue.removeFirst()
    }

    private func store(_ m: Made) {
        if let t = m.thumb { thumbs[m.id] = Artwork.wrap(t) } else { none.insert(m.id) }
        if let l = m.lean { leans[m.id] = NSImage(cgImage: l, size: NSSize(width: Shelf.artWidth, height: Shelf.artHeight(Shelf.artWidth))) }
        if let a = m.accent { AccentStore.cache[m.id] = a }
        pending.remove(m.id); toMake.remove(m.id)
        // redraw the app a few times a second at most, not once per cover
        unannounced += 1
        guard pending.isEmpty || unannounced >= 24 || Date().timeIntervalSince(announced) > 0.3 else { return }
        unannounced = 0; announced = Date()
        if making > 0 { progress = toMake.isEmpty ? nil : "\(making - toMake.count)/\(making)" }
        if toMake.isEmpty { making = 0 }
        tick += 1
    }

    private nonisolated static func load(_ id: String, _ path: String) async -> Made {
        let f = files(id), fm = FileManager.default
        let nothing = Made(id: id, thumb: nil, lean: nil, accent: nil)
        var thumb = decode(f.thumb, max: 440)
        var lean = decode(f.lean, max: 1000)
        if thumb == nil || lean == nil {
            if !fm.fileExists(atPath: f.cover.path) {
                if fm.fileExists(atPath: f.none.path) { return nothing }
                guard let data = await extract(path), let big = decode(data, max: 1200) else {
                    if fm.fileExists(atPath: path) { try? Data().write(to: f.none) }   // not when the drive is just unplugged
                    return nothing
                }
                write(big, f.cover, "public.jpeg")
            }
            guard let big = decode(f.cover, max: 1200), let small = decode(f.cover, max: 440) else { return nothing }
            thumb = small; write(small, f.thumb, "public.jpeg")
            if let l = lean_(big) { lean = l; write(l, f.lean, "public.png") }
        }
        return Made(id: id, thumb: thumb.map(ready), lean: lean.map(ready), accent: thumb.map { wrap($0).vividColor() })
    }

    private nonisolated static let screenSpace = CGDisplayCopyColorSpace(CGMainDisplayID())

    /// Redraws a picture in the screen's own pixel format. Left to the first time it is shown, this
    /// conversion happens on the main thread and makes scrolling and spinning stutter.
    nonisolated static func ready(_ cg: CGImage) -> CGImage {
        guard let c = CGContext(data: nil, width: cg.width, height: cg.height, bitsPerComponent: 8, bytesPerRow: 0, space: screenSpace,
                                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return cg }
        c.draw(cg, in: CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
        return c.makeImage() ?? cg
    }

    private nonisolated static func wrap(_ cg: CGImage) -> NSImage { NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height)) }

    /// Decodes right here rather than when first drawn, no larger than `max` pixels.
    private nonisolated static func decode(_ source: CGImageSource?, max m: Int) -> CGImage? {
        guard let source else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: m] as CFDictionary)
    }
    nonisolated static func decode(_ url: URL, max m: Int) -> CGImage? { decode(CGImageSourceCreateWithURL(url as CFURL, nil), max: m) }
    nonisolated static func decode(_ data: Data, max m: Int) -> CGImage? { decode(CGImageSourceCreateWithData(data as CFData, nil), max: m) }

    private nonisolated static func write(_ cg: CGImage, _ url: URL, _ type: String) {
        let data = NSMutableData()
        guard let out = CGImageDestinationCreateWithData(data, type as CFString, 1, nil) else { return }
        CGImageDestinationAddImage(out, cg, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        if CGImageDestinationFinalize(out) { try? data.write(to: url, options: .atomic) }
    }

    private nonisolated static let context = CIContext()

    /// The leaning cover of the record crate, made with a true perspective transform.
    private nonisolated static func lean_(_ cg: CGImage) -> CGImage? {
        let w = 1000, h = Int((CGFloat(w) * Shelf.artHeight(Shelf.artWidth) / Shelf.artWidth).rounded())
        // Shrink most of the way with good filtering first, so the steep lean doesn't shimmer.
        let tall = h * 3
        guard let flat = CGContext(data: nil, width: w, height: tall, bitsPerComponent: 8, bytesPerRow: 0,
                                   space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        flat.interpolationQuality = .high
        flat.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: tall))
        let shade = [CGColor(gray: 0, alpha: 0.55), CGColor(gray: 0, alpha: 0)] as CFArray
        if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceGray(), colors: shade, locations: [0, 1]) {
            flat.drawLinearGradient(g, start: .zero, end: CGPoint(x: 0, y: tall), options: [])
        }
        guard let squashed = flat.makeImage() else { return nil }
        let inset = CGFloat(w) * (1 - Shelf.farScale) / 2
        let leaned = CIImage(cgImage: squashed).applyingFilter("CIPerspectiveTransform", parameters: [
            "inputTopLeft": CIVector(x: 0, y: CGFloat(h)), "inputTopRight": CIVector(x: CGFloat(w), y: CGFloat(h)),
            "inputBottomRight": CIVector(x: CGFloat(w) - inset, y: 0), "inputBottomLeft": CIVector(x: inset, y: 0)])
        return context.createCGImage(leaned, from: CGRect(x: 0, y: 0, width: w, height: h))
    }

    private nonisolated static func extract(_ path: String) async -> Data? {
        let asset = AVURLAsset(url: URL(fileURLWithPath: path))
        guard let fmts = try? await asset.load(.availableMetadataFormats) else { return nil }
        for f in fmts {
            for i in (try? await asset.loadMetadata(for: f)) ?? [] where i.identifier?.rawValue.hasSuffix("METADATA_BLOCK_PICTURE") == true || i.commonKey == .commonKeyArtwork {
                if let d = try? await i.load(.dataValue) {
                    if NSImage(data: d) != nil { return d }
                    if let img = parseFlacPicture(d) { return img }
                }
            }
        }
        return nil
    }
    /// FLAC picture block: type, mime, desc, w,h,depth,colors, data (all big-endian u32 lengths).
    private nonisolated static func parseFlacPicture(_ d: Data) -> Data? {
        var o = 0
        func u32() -> Int? { guard o + 4 <= d.count else { return nil }; let v = d[o..<o+4].reduce(0) { ($0 << 8) | Int($1) }; o += 4; return v }
        guard u32() != nil, let ml = u32() else { return nil }; o += ml
        guard let dl = u32() else { return nil }; o += dl
        for _ in 0..<4 { guard u32() != nil else { return nil } }
        guard let n = u32(), o + n <= d.count else { return nil }
        return d.subdata(in: o..<o+n)
    }
}
