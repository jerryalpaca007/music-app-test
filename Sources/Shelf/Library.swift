import Foundation
import AVFoundation
import AppKit
import SwiftUI

@MainActor
final class Library: ObservableObject {
    @Published var tracks: [Track] = []
    @Published var albums: [Album] = []
    @Published var artists: [Artist] = []
    @Published var genres: [Genre] = []
    @Published var scanning = false
    @Published var scanDone = 0
    @Published var scanTotal = 0
    @Published var folder: String? = UserDefaults.standard.string(forKey: "libraryFolder")

    nonisolated static var supportDir: URL {
        let d = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Shelf")
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }
    private var cacheURL: URL { Library.supportDir.appendingPathComponent("library.json") }

    init() {
        if let data = try? Data(contentsOf: cacheURL), let t = try? JSONDecoder().decode([Track].self, from: data) {
            apply(t)
        }
        if folder == nil, FileManager.default.fileExists(atPath: NSHomeDirectory() + "/Music/MusicFLAC") {
            folder = NSHomeDirectory() + "/Music/MusicFLAC"
        }
        if let f = folder { scan(f) }
    }

    func chooseFolder() {
        let p = NSOpenPanel()
        p.canChooseDirectories = true; p.canChooseFiles = false; p.allowsMultipleSelection = false
        p.prompt = "Use as library"
        if p.runModal() == .OK, let u = p.url {
            folder = u.path
            UserDefaults.standard.set(u.path, forKey: "libraryFolder")
            scan(u.path)
        }
    }

    func apply(_ t: [Track]) {
        tracks = t
        let byAlbum = Dictionary(grouping: t, by: { $0.albumID })
        var al: [Album] = byAlbum.map { id, ts in
            let s = ts.sorted { ($0.discNo, $0.trackNo, $0.title) < ($1.discNo, $1.trackNo, $1.title) }
            return Album(id: id, title: s[0].album, artist: s[0].albumArtist, year: s[0].year, genre: s[0].genre, tracks: s)
        }
        al.sort { ($0.artist.lowercased(), $0.title.lowercased()) < ($1.artist.lowercased(), $1.title.lowercased()) }
        albums = al
        artists = Dictionary(grouping: al, by: { $0.artist }).map { Artist(id: $0.key, name: $0.key, albums: $0.value) }
            .sorted { $0.name.lowercased() < $1.name.lowercased() }
        genres = Dictionary(grouping: t, by: { $0.genre.isEmpty ? "Unknown" : $0.genre }).map { Genre(id: $0.key, name: $0.key, tracks: $0.value) }
            .sorted { $0.tracks.count > $1.tracks.count }
    }

    func scan(_ folder: String) {
        guard !scanning else { return }
        scanning = true; scanDone = 0
        let known = Dictionary(uniqueKeysWithValues: tracks.map { ($0.path, $0) })
        Task.detached(priority: .utility) { [weak self] in
            var files: [String] = []
            if let en = FileManager.default.enumerator(atPath: folder) {
                for case let f as String in en where f.lowercased().hasSuffix(".flac") { files.append(folder + "/" + f) }
            }
            await MainActor.run { self?.scanTotal = files.count }
            var result: [Track] = []
            var todo: [String] = []
            for f in files { if let k = known[f] { result.append(k) } else { todo.append(f) } }
            await withTaskGroup(of: Track?.self) { group in
                var it = todo.makeIterator(); var running = 0
                func next() { if let f = it.next() { group.addTask { await Scanner.read(f) }; running += 1 } }
                for _ in 0..<8 { next() }
                var n = result.count
                while let r = await group.next() {
                    running -= 1
                    if let r { result.append(r) }
                    n += 1
                    if n % 25 == 0 { let c = n; await MainActor.run { self?.scanDone = c } }
                    next()
                }
            }
            let final = result
            if let data = try? JSONEncoder().encode(final) { try? data.write(to: Library.supportDir.appendingPathComponent("library.json")) }
            await MainActor.run { self?.apply(final); self?.scanning = false; self?.scanDone = final.count }
        }
    }
}

enum Scanner {
    static func read(_ path: String) async -> Track? {
        let url = URL(fileURLWithPath: path)
        let asset = AVURLAsset(url: url)
        var meta: [String: String] = [:]
        if let fmts = try? await asset.load(.availableMetadataFormats) {
            for f in fmts {
                guard let items = try? await asset.loadMetadata(for: f) else { continue }
                for i in items {
                    guard let k = i.identifier?.rawValue.split(separator: "/").last.map({ String($0).uppercased() }), k != "METADATA_BLOCK_PICTURE" else { continue }
                    if meta[k] == nil, let v = try? await i.load(.stringValue) { meta[k] = v }
                }
            }
        }
        guard let file = try? AVAudioFile(forReading: url) else { return nil }
        let sr = file.fileFormat.sampleRate
        let flags = file.fileFormat.streamDescription.pointee.mFormatFlags
        let depth = [1: 16, 2: 20, 3: 24, 4: 32][Int(flags)] ?? 16
        let dur = Double(file.length) / max(file.processingFormat.sampleRate, 1)
        func num(_ s: String?) -> Int { Int((s ?? "").split(separator: "/").first ?? "") ?? 0 }
        let base = url.deletingPathExtension().lastPathComponent
        let artist = meta["ARTIST"] ?? "Unknown Artist"
        let aa = (meta["ALBUMARTIST"]?.isEmpty == false ? meta["ALBUMARTIST"]! : artist)
        return Track(path: path, title: meta["TITLE"] ?? base, artist: artist, albumArtist: aa,
                     album: meta["ALBUM"] ?? "Unknown Album", genre: meta["GENRE"] ?? "",
                     year: String((meta["DATE"] ?? meta["YEAR"] ?? "").prefix(4)),
                     trackNo: num(meta["TRACKNUMBER"]), discNo: num(meta["DISCNUMBER"]),
                     duration: dur, sampleRate: sr, bitDepth: depth)
    }
}

/// Embedded cover art, cached on disk and in memory.
@MainActor
final class Artwork: ObservableObject {
    static let shared = Artwork()
    private var mem: [String: NSImage] = [:]
    private var loading: Set<String> = []
    @Published var tick = 0
    private let dir: URL = {
        let d = Library.supportDir.appendingPathComponent("covers")
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true); return d
    }()

    func image(for album: Album) -> NSImage? { image(id: album.id, path: album.tracks.first?.path) }
    func image(for track: Track) -> NSImage? { image(id: track.albumID, path: track.path) }

    func image(id: String, path: String?) -> NSImage? {
        if let m = mem[id] { return m }
        let f = dir.appendingPathComponent(stableKey(id) + ".jpg")
        if let img = NSImage(contentsOf: f) { mem[id] = img; return img }
        guard let path, !loading.contains(id) else { return nil }
        loading.insert(id)
        Task.detached(priority: .utility) { [weak self] in
            let data = await Artwork.extract(path)
            await MainActor.run {
                guard let self else { return }
                if let data, let img = NSImage(data: data) {
                    let small = Artwork.downscale(img, max: 700)
                    if let tiff = small.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
                       let jpg = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.85]) { try? jpg.write(to: f) }
                    self.mem[id] = small
                }
                self.loading.remove(id); self.tick += 1
            }
        }
        return nil
    }

    nonisolated static func extract(_ path: String) async -> Data? {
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
    nonisolated static func parseFlacPicture(_ d: Data) -> Data? {
        var o = 0
        func u32() -> Int? { guard o + 4 <= d.count else { return nil }; let v = d[o..<o+4].reduce(0) { ($0 << 8) | Int($1) }; o += 4; return v }
        guard u32() != nil, let ml = u32() else { return nil }; o += ml
        guard let dl = u32() else { return nil }; o += dl
        for _ in 0..<4 { guard u32() != nil else { return nil } }
        guard let n = u32(), o + n <= d.count else { return nil }
        return d.subdata(in: o..<o+n)
    }
    nonisolated static func downscale(_ img: NSImage, max m: CGFloat) -> NSImage {
        let s = img.size; let r = min(1, m / Swift.max(s.width, s.height))
        if r >= 1 { return img }
        let ns = NSSize(width: s.width * r, height: s.height * r)
        let out = NSImage(size: ns); out.lockFocus()
        img.draw(in: NSRect(origin: .zero, size: ns), from: .zero, operation: .copy, fraction: 1); out.unlockFocus()
        return out
    }
}
