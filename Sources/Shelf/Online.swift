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
        ArtistDetails.shared.reset()
        AlbumNotes.shared.reset()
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

/// Time-synced lyrics from the source chosen in Settings: lrc.red, LRCLIB or the file itself.
@MainActor
final class Lyrics: ObservableObject {
    @Published var lines: [LyricLine] = []
    @Published var plain: String?
    @Published var credit = ""
    @Published var loading = false
    @Published var unavailable = false
    private var loadedFor: String?

    private static let cacheVersion = 2     // raised when matching changes, so old picks are looked up again

    func load(for t: Track) {
        let online = UserDefaults.standard.object(forKey: "onlineLookups") as? Bool ?? true
        let source = LyricsSource.chosen
        let key = "\(t.path)|\(source.rawValue)|\(online)"
        guard loadedFor != key else { return }
        loadedFor = key; lines = []; plain = nil; credit = ""; unavailable = false; loading = true
        Task { @MainActor in
            let sheet = await Self.sheet(for: t, source: source, online: online)
            guard loadedFor == key else { return }
            loading = false
            lines = sheet?.lines ?? []; plain = sheet?.plain; credit = sheet?.credit ?? ""
            unavailable = lines.isEmpty && (plain ?? "").isEmpty
        }
    }

    private static func sheet(for t: Track, source: LyricsSource, online: Bool) async -> LyricSheet? {
        let tags = await Scanner.tags(t.path)
        let folder = Library.supportDir.appendingPathComponent("lyrics")
        let name = stableKey(t.path)
        func red() async -> LyricSheet? {
            await LrcRed.sheet(title: t.title, artist: t.artist, duration: t.duration, isrc: tags["ISRC"],
                               cache: folder.appendingPathComponent(name + ".lrcred.json"), online: online)
        }
        func lib() async -> LyricSheet? {
            await lrclib(t, isrc: tags["ISRC"], cache: folder.appendingPathComponent(name + ".json"), online: online)
        }
        func own() -> LyricSheet? {     // what came inside the file
            guard let text = tags["LYRICS"] ?? tags["UNSYNCEDLYRICS"], !text.isEmpty else { return nil }
            return sheet(embedded(text), credit: "Lyrics from the file")
        }
        switch source {
        case .lrcred: return await red()
        case .lrclib: return await lib()
        case .file: return own()
        case .auto:
            // timed lyrics from any of them beat untimed words from an earlier one
            let first = await red()
            if let first, !first.lines.isEmpty { return first }
            let second = await lib()
            if let second, !second.lines.isEmpty { return second }
            let third = own()
            if let third, !third.lines.isEmpty { return third }
            return first ?? second ?? third
        }
    }

    private static func lrclib(_ t: Track, isrc: String?, cache: URL, online: Bool) async -> LyricSheet? {
        let old = (try? Data(contentsOf: cache)).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
        if let old, old["shelf"] as? Int == cacheVersion { return sheet(old, credit: "Lyrics from LRCLIB") }
        if online, let found = await LyricsMatch.find(title: t.title, artist: t.artist, album: t.album, duration: t.duration, isrc: isrc) {
            var json = found.json
            json["shelf"] = cacheVersion
            if found.sure, let d = try? JSONSerialization.data(withJSONObject: json) {
                try? FileManager.default.createDirectory(at: cache.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? d.write(to: cache)
            }
            return sheet(json, credit: "Lyrics from LRCLIB")
        }
        return old.flatMap { sheet($0, credit: "Lyrics from LRCLIB") }
    }

    /// Some taggers write the line breaks of timed lyrics as a bare "n".
    static func embedded(_ text: String) -> [String: Any] {
        var s = text
        if !s.contains("\n") { s = s.replacingOccurrences(of: #"\\?n(?=\[\d+:\d)"#, with: "\n", options: .regularExpression) }
        return parse(s).isEmpty ? ["plainLyrics": s] : ["syncedLyrics": s]
    }

    private static func sheet(_ j: [String: Any], credit: String) -> LyricSheet? {
        var out = LyricSheet(plain: j["plainLyrics"] as? String, credit: credit)
        if let s = j["syncedLyrics"] as? String, !s.isEmpty { out.lines = parse(s) }
        return out.lines.isEmpty && (out.plain ?? "").isEmpty ? nil : out
    }

    nonisolated static func parse(_ lrc: String) -> [LyricLine] {
        var out: [LyricLine] = []
        for raw in lrc.split(whereSeparator: \.isNewline) {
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
