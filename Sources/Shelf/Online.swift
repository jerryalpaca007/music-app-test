import Foundation
import AppKit
import SwiftUI

/// Artist photos (Deezer public API) and short bios (Wikipedia). Only artist names are sent.
@MainActor
final class OnlineArt: ObservableObject {
    static let shared = OnlineArt()
    @Published var tick = 0
    private var mem: [String: NSImage] = [:]
    private var misses: Set<String> = []
    private var loading: Set<String> = []
    private(set) var bios: [String: String] = [:]
    private var bioLoading: Set<String> = []
    private let dir: URL = {
        let d = Library.supportDir.appendingPathComponent("artists")
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true); return d
    }()
    var enabled: Bool { UserDefaults.standard.object(forKey: "onlineLookups") as? Bool ?? true }

    private static let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.httpAdditionalHeaders = ["User-Agent": "Shelf/1.0 (local music player)"]
        c.timeoutIntervalForRequest = 15
        return URLSession(configuration: c)
    }()

    func image(for name: String) -> NSImage? {
        if let m = mem[name] { return m }
        let f = dir.appendingPathComponent(stableKey(name) + ".jpg")
        if let img = NSImage(contentsOf: f) { mem[name] = img; return img }
        guard enabled, !misses.contains(name), !loading.contains(name), name != "Unknown Artist" else { return nil }
        loading.insert(name)
        Task {
            var found: NSImage?
            if let q = name.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
               let url = URL(string: "https://api.deezer.com/search/artist?q=\(q)&limit=5"),
               let (data, _) = try? await Self.session.data(from: url),
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let arr = json["data"] as? [[String: Any]] {
                let want = name.lowercased()
                let hit = arr.first { ($0["name"] as? String)?.lowercased() == want } ?? arr.first { ($0["name"] as? String)?.lowercased().contains(want) == true }
                if let h = hit, let pic = (h["picture_xl"] ?? h["picture_big"]) as? String, let pu = URL(string: pic),
                   let (img, _) = try? await Self.session.data(from: pu), let ni = NSImage(data: img) {
                    found = ni; try? img.write(to: f)
                }
            }
            if let found { mem[name] = found } else { misses.insert(name) }
            loading.remove(name); tick += 1
        }
        return nil
    }

    /// Forget downloaded photos and bios; they are fetched again when next shown.
    func clear() {
        mem = [:]; misses = []; bios = [:]
        for f in (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? [] { try? FileManager.default.removeItem(at: f) }
        tick += 1
    }

    func bio(for name: String) -> String? {
        if let b = bios[name] { return b.isEmpty ? nil : b }
        guard enabled, !bioLoading.contains(name), name != "Unknown Artist" else { return nil }
        bioLoading.insert(name)
        Task {
            var text = ""
            for title in [name, name + " (band)", name + " (musician)", name + " (singer)"] {
                guard let t = title.replacingOccurrences(of: " ", with: "_").addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
                      let url = URL(string: "https://en.wikipedia.org/api/rest_v1/page/summary/\(t)"),
                      let (data, resp) = try? await Self.session.data(from: url), (resp as? HTTPURLResponse)?.statusCode == 200,
                      let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      (j["type"] as? String) == "standard", let ex = j["extract"] as? String else { continue }
                let blob = ((j["description"] as? String) ?? "") + " " + ex
                let words = ["singer", "band", "musician", "rapper", "producer", "duo", "composer", "vocalist", "songwriter", "DJ", "group"]
                if words.contains(where: { blob.localizedCaseInsensitiveContains($0) }) { text = ex; break }
            }
            bios[name] = text; bioLoading.remove(name); tick += 1
        }
        return nil
    }
}

struct LyricLine: Hashable { let time: Double; let text: String }

/// Time-synced lyrics from LRCLIB (artist, title, album and length are sent).
@MainActor
final class Lyrics: ObservableObject {
    @Published var lines: [LyricLine] = []
    @Published var plain: String?
    @Published var loading = false
    @Published var unavailable = false
    private var loadedFor: String?

    func load(for t: Track) {
        guard loadedFor != t.path else { return }
        loadedFor = t.path; lines = []; plain = nil; unavailable = false
        guard UserDefaults.standard.object(forKey: "onlineLookups") as? Bool ?? true else { unavailable = true; return }
        let cache = Library.supportDir.appendingPathComponent("lyrics/\(stableKey(t.path)).json")
        try? FileManager.default.createDirectory(at: cache.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let d = try? Data(contentsOf: cache), let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any] { apply(j); return }
        loading = true
        let path = t.path
        Task {
            var json: [String: Any]?
            var c = URLComponents(string: "https://lrclib.net/api/get")!
            c.queryItems = [.init(name: "artist_name", value: t.artist), .init(name: "track_name", value: t.title),
                            .init(name: "album_name", value: t.album), .init(name: "duration", value: String(Int(t.duration.rounded())))]
            let req = { (u: URL) async -> Data? in
                var r = URLRequest(url: u); r.setValue("Shelf/1.0 (local music player)", forHTTPHeaderField: "User-Agent"); r.timeoutInterval = 15
                guard let (d, resp) = try? await URLSession.shared.data(for: r), (resp as? HTTPURLResponse)?.statusCode == 200 else { return nil }
                return d
            }
            if let u = c.url, let d = await req(u) { json = try? JSONSerialization.jsonObject(with: d) as? [String: Any] }
            if json == nil {
                var s = URLComponents(string: "https://lrclib.net/api/search")!
                s.queryItems = [.init(name: "track_name", value: t.title), .init(name: "artist_name", value: t.artist)]
                if let u = s.url, let d = await req(u), let arr = try? JSONSerialization.jsonObject(with: d) as? [[String: Any]] {
                    json = arr.first { ($0["syncedLyrics"] as? String)?.isEmpty == false } ?? arr.first
                }
            }
            guard loadedFor == path else { return }
            loading = false
            if let json, let d = try? JSONSerialization.data(withJSONObject: json) { try? d.write(to: cache); apply(json) } else { unavailable = true }
        }
    }

    private func apply(_ j: [String: Any]) {
        if let s = j["syncedLyrics"] as? String, !s.isEmpty { lines = Lyrics.parse(s) }
        plain = j["plainLyrics"] as? String
        unavailable = lines.isEmpty && (plain ?? "").isEmpty
    }

    static func parse(_ lrc: String) -> [LyricLine] {
        var out: [LyricLine] = []
        for raw in lrc.split(separator: "\n") {
            var s = Substring(raw); var times: [Double] = []
            while s.hasPrefix("["), let close = s.firstIndex(of: "]") {
                let tag = s[s.index(after: s.startIndex)..<close].split(separator: ":")
                if tag.count == 2, let m = Double(tag[0]), let sec = Double(tag[1]) { times.append(m * 60 + sec) }
                s = s[s.index(after: close)...]
            }
            let text = s.trimmingCharacters(in: .whitespaces)
            for t in times { out.append(LyricLine(time: t, text: text)) }
        }
        return out.sorted { $0.time < $1.time }
    }
}
