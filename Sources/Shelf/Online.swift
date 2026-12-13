import Foundation
import AppKit
import SwiftUI

/// Artist photos (TheAudioDB, then Deezer, then Wikipedia) and short bios (Wikipedia). Only artist names are sent.
@MainActor
final class OnlineArt: ObservableObject {
    static let shared = OnlineArt()
    @Published var tick = 0
    private var mem: [String: NSImage] = [:]
    private var seen: Set<String> = []
    private var queue: [String] = []          // artists still to be looked up
    private var hurried: Set<String> = []     // already moved to the front because they are on screen
    private var working = false
    private var nextAudioDB = Date.distantPast
    private(set) var bios: [String: String] = OnlineArt.savedBios()
    private var bioLoading: Set<String> = []
    private var unanswered: Set<String> = []   // bios that got no reply, so aren't saved as "none"
    private let dir = OnlineArt.folder("artists")     // bios, and the pictures of the first version
    private let photos = OnlineArt.folder("photos")
    private static func folder(_ name: String) -> URL {
        let d = Library.supportDir.appendingPathComponent(name)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true); return d
    }
    var enabled: Bool { UserDefaults.standard.object(forKey: "onlineLookups") as? Bool ?? true }

    private static let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.httpAdditionalHeaders = ["User-Agent": "Shelf/1.0 (local music player)"]
        c.timeoutIntervalForRequest = 15
        return URLSession(configuration: c)
    }()

    /// The artist's picture, if there is one yet. Whoever is on screen is looked up first.
    func image(for name: String) -> NSImage? {
        if !seen.contains(name) {
            seen.insert(name); queue.insert(name, at: 0); hurried.insert(name)
            DispatchQueue.main.async { self.work() }
        } else if !hurried.contains(name), let i = queue.firstIndex(of: name) {
            queue.remove(at: i); queue.insert(name, at: 0); hurried.insert(name)
        } else if !queue.isEmpty, !working {
            DispatchQueue.main.async { self.work() }
        }
        return mem[name]
    }

    /// Once the library is known: read every saved photo into memory, then look up the ones missing.
    func prepare(_ names: [String]) {
        let new = names.filter { !seen.contains($0) }
        guard !new.isEmpty else { return }
        new.forEach { seen.insert($0) }
        Task {
            for (i, name) in new.enumerated() {
                if let img = await saved(name, in: photos) { mem[name] = img }
                else if !FileManager.default.fileExists(atPath: file(name, "none").path) {
                    if let old = await saved(name, in: dir) { mem[name] = old }     // shown until a better one arrives
                    queue.append(name)
                }
                if i % 12 == 11 { tick += 1 }
            }
            tick += 1
            work()
        }
    }

    private func file(_ name: String, _ type: String) -> URL { photos.appendingPathComponent(stableKey(name) + "." + type) }

    private func saved(_ name: String, in folder: URL) async -> NSImage? {
        let f = folder.appendingPathComponent(stableKey(name) + ".jpg")
        let cg = await Task.detached(priority: .userInitiated) { Artwork.decode(f, max: 720).map(Artwork.ready) }.value
        return cg.map { NSImage(cgImage: $0, size: NSSize(width: $0.width, height: $0.height)) }
    }

    /// Looks artists up one at a time, to go easy on the free services.
    private func work() {
        guard !working, enabled, !queue.isEmpty else { return }
        working = true
        Task {
            while enabled, !queue.isEmpty {
                await fetch(queue.removeFirst())
                try? await Task.sleep(nanoseconds: 150_000_000)
            }
            working = false
        }
    }

    private func fetch(_ name: String) async {
        if let img = await saved(name, in: photos) { mem[name] = img; tick += 1; return }
        guard name != "Unknown Artist", !FileManager.default.fileExists(atPath: file(name, "none").path) else { return }
        var allAnswered = true
        for source in [fromAudioDB, fromDeezer, fromWikipedia] {
            let (picture, answered) = await source(name)
            allAnswered = allAnswered && answered
            guard let picture, let (data, _) = try? await Self.session.data(from: picture), let cg = Artwork.decode(data, max: 720),
                  let jpg = NSBitmapImageRep(cgImage: cg).representation(using: .jpeg, properties: [.compressionFactor: 0.88]) else { continue }
            try? jpg.write(to: file(name, "jpg"), options: .atomic)
            let shown = Artwork.ready(cg)
            mem[name] = NSImage(cgImage: shown, size: NSSize(width: cg.width, height: cg.height)); tick += 1
            return
        }
        // Nobody has this artist. Remember that, unless a service simply couldn't be reached.
        if allAnswered { try? Data().write(to: file(name, "none")); mem[name] = nil; tick += 1 }
    }

    // Each source gives back a picture's address, and whether it could be asked at all.
    // Only an artist of exactly the same name counts: a near match is usually somebody else.

    private func fromAudioDB(_ name: String) async -> (URL?, Bool) {
        let wait = nextAudioDB.timeIntervalSinceNow        // its free service allows 30 questions a minute
        nextAudioDB = max(Date(), nextAudioDB).addingTimeInterval(2.1)
        if wait > 0 { try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000)) }
        guard let json = await ask("https://www.theaudiodb.com/api/v1/json/123/search.php", ["s": name]) else { return (nil, false) }
        let hit = (json["artists"] as? [[String: Any]])?.first { same($0["strArtist"], name) && ($0["strArtistThumb"] as? String)?.isEmpty == false }
        return ((hit?["strArtistThumb"] as? String).flatMap(URL.init), true)
    }

    private func fromDeezer(_ name: String) async -> (URL?, Bool) {
        guard let json = await ask("https://api.deezer.com/search/artist", ["q": name, "limit": "25"]),
              let found = json["data"] as? [[String: Any]] else { return (nil, false) }
        // several people share a name; take the one most people follow, and skip the blank silhouette
        let hit = found.filter { same($0["name"], name) && ($0["picture_xl"] as? String)?.contains("/artist//") == false }
            .max { ($0["nb_fan"] as? Int ?? 0) < ($1["nb_fan"] as? Int ?? 0) }
        return ((hit?["picture_xl"] as? String).flatMap(URL.init), true)
    }

    private func fromWikipedia(_ name: String) async -> (URL?, Bool) {
        let (page, answered) = await wikipedia(name)
        let picture = (page?["originalimage"] as? [String: Any])?["source"] as? String
        return (picture.flatMap(URL.init), answered)
    }

    private func same(_ found: Any?, _ wanted: String) -> Bool {
        func plain(_ s: String) -> String {
            String(s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
                .replacingOccurrences(of: "&", with: "and").filter { $0.isLetter || $0.isNumber })
        }
        return (found as? String).map { plain($0) == plain(wanted) } ?? false
    }

    private func ask(_ address: String, _ query: [String: String]) async -> [String: Any]? {
        guard var parts = URLComponents(string: address) else { return nil }
        parts.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        guard let url = parts.url, let (data, resp) = try? await Self.session.data(from: url), (resp as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }

    /// The Wikipedia summary of a musician of this name.
    private func wikipedia(_ name: String) async -> (page: [String: Any]?, answered: Bool) {
        var answered = false
        for title in [name, name + " (band)", name + " (musician)", name + " (singer)", name + " (rapper)"] {
            guard let t = title.replacingOccurrences(of: " ", with: "_").addingPercentEncoding(withAllowedCharacters: .urlPathAllowed.subtracting(CharacterSet(charactersIn: "/"))),
                  let url = URL(string: "https://en.wikipedia.org/api/rest_v1/page/summary/\(t)"),
                  let (data, resp) = try? await Self.session.data(from: url), let code = (resp as? HTTPURLResponse)?.statusCode else { continue }
            if code == 200 || code == 404 { answered = true }
            guard code == 200,
                  let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  (j["type"] as? String) == "standard", let ex = j["extract"] as? String else { continue }
            let blob = ((j["description"] as? String) ?? "") + " " + ex
            let words = ["singer", "band", "musician", "rapper", "producer", "duo", "composer", "vocalist", "songwriter", "DJ", "group"]
            if words.contains(where: { blob.localizedCaseInsensitiveContains($0) }) { return (j, true) }
        }
        return (nil, answered)
    }

    private nonisolated static func biosFile() -> URL { Library.supportDir.appendingPathComponent("artists/bios.json") }
    private nonisolated static func savedBios() -> [String: String] {
        (try? Data(contentsOf: biosFile())).flatMap { try? JSONDecoder().decode([String: String].self, from: $0) } ?? [:]
    }

    /// Forget downloaded photos and bios; they are fetched again when next shown.
    func clear() {
        mem = [:]; bios = [:]; unanswered = []; seen = []; queue = []; hurried = []
        for f in [dir, photos].flatMap({ (try? FileManager.default.contentsOfDirectory(at: $0, includingPropertiesForKeys: nil)) ?? [] }) {
            try? FileManager.default.removeItem(at: f)
        }
        Listeners.shared.reset()
        tick += 1
    }

    func bio(for name: String) -> String? {
        if let b = bios[name] { return b.isEmpty ? nil : b }
        guard enabled, !bioLoading.contains(name), name != "Unknown Artist" else { return nil }
        bioLoading.insert(name)
        Task {
            let (page, answered) = await wikipedia(name)
            let text = page?["extract"] as? String ?? ""
            bios[name] = text; bioLoading.remove(name); tick += 1
            if answered { try? JSONEncoder().encode(bios.filter { !unanswered.contains($0.key) }).write(to: Self.biosFile(), options: .atomic) }
            else { unanswered.insert(name) }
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
