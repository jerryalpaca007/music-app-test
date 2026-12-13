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
        Artwork.shared.prepare(al)
        OnlineArt.shared.prepare(Array(Set(al.map(\.artist))).sorted())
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
    /// Every text tag in the file, keys upper-cased.
    static func tags(_ path: String) async -> [String: String] {
        let asset = AVURLAsset(url: URL(fileURLWithPath: path))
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
        return meta
    }

    static func read(_ path: String) async -> Track? {
        let url = URL(fileURLWithPath: path)
        let meta = await tags(path)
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
