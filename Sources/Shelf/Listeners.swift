import Foundation

/// Spotify monthly listeners. There is no official way to ask for the number, so it is read from the
/// line under the artist's name on their public page. MusicBrainz, an open music database, says which
/// page is theirs. Kept for a month. Only artist names are sent.
@MainActor
final class Listeners: ObservableObject {
    static let shared = Listeners()

    struct Entry: Codable { var count: String; var page: URL?; var date: Date }
    @Published private(set) var known: [String: Entry]
    private var asked: Set<String> = []
    private var nextSlot = Date.distantPast        // MusicBrainz allows about one request a second

    private nonisolated static var file: URL { Library.supportDir.appendingPathComponent("artists/listeners.json") }
    private static let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.httpAdditionalHeaders = ["User-Agent": "Shelf/1.0 (local music player)"]
        c.timeoutIntervalForRequest = 15
        return URLSession(configuration: c)
    }()

    private init() {
        known = (try? Data(contentsOf: Self.file)).flatMap { try? JSONDecoder().decode([String: Entry].self, from: $0) } ?? [:]
    }

    /// "96.1M", once it is known.
    func count(for name: String) -> String? {
        let had = known[name]
        if had == nil || Date().timeIntervalSince(had!.date) > 30 * 86400,
           OnlineArt.shared.enabled, name != "Unknown Artist", !asked.contains(name) {
            asked.insert(name)          // once per run, whatever happens
            Task { await fetch(name) }
        }
        return had.flatMap { $0.count.isEmpty ? nil : $0.count }
    }

    func reset() { known = [:]; asked = [] }

    private var counting = false

    /// Fills in everybody, one after another, so the artists can be put in order. Takes some minutes
    /// the first time; artists opened meanwhile don't wait behind the rest.
    func countAll(_ names: [String]) {
        guard !counting, OnlineArt.shared.enabled else { return }
        counting = true
        Task {
            for name in names where known[name] == nil && name != "Unknown Artist" && !asked.contains(name) {
                guard OnlineArt.shared.enabled else { break }
                asked.insert(name)
                await fetch(name)
            }
            counting = false
        }
    }

    private func fetch(_ name: String) async {
        var page = known[name]?.page
        if page == nil {
            guard let found = await spotifyPage(name) else { return }      // no answer: try another time
            page = found.page
            if page == nil { save(name, Entry(count: "", page: nil, date: Date())); return }
        }
        guard let page, let data = await get(page), let html = String(data: data, encoding: .utf8),
              let line = html.range(of: #"og:description" content="[^"]*monthly listeners"#, options: .regularExpression),
              let number = html[line].range(of: #"[0-9][0-9.,]*[KMB]?(?= monthly)"#, options: .regularExpression) else { return }
        save(name, Entry(count: String(html[line][number]), page: page, date: Date()))
    }

    /// nil if MusicBrainz didn't answer; a nil page if it has none for this artist.
    private func spotifyPage(_ name: String) async -> (page: URL?, Void)? {
        func plain(_ s: String) -> String { s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) }
        var search = URLComponents(string: "https://musicbrainz.org/ws/2/artist")!
        search.queryItems = [URLQueryItem(name: "query", value: "artist:\"\(name.replacingOccurrences(of: "\"", with: ""))\""),
                             URLQueryItem(name: "fmt", value: "json"), URLQueryItem(name: "limit", value: "5")]
        guard let first = await musicBrainz(search.url!), let artists = first["artists"] as? [[String: Any]] else { return nil }
        // the same name exactly; a near miss would show somebody else's number
        guard let id = artists.first(where: { plain($0["name"] as? String ?? "") == plain(name) })?["id"] as? String,
              let url = URL(string: "https://musicbrainz.org/ws/2/artist/\(id)?inc=url-rels&fmt=json") else { return (nil, ()) }
        guard let second = await musicBrainz(url), let links = second["relations"] as? [[String: Any]] else { return nil }
        let spotify = links.compactMap { ($0["url"] as? [String: Any])?["resource"] as? String }.first { $0.hasPrefix("https://open.spotify.com/artist/") }
        return (spotify.flatMap(URL.init), ())
    }

    func musicBrainz(_ url: URL) async -> [String: Any]? {
        for _ in 1...3 {        // it often says it is busy
            let slot = max(Date(), nextSlot)
            nextSlot = slot.addingTimeInterval(1.5)
            try? await Task.sleep(nanoseconds: UInt64(max(0, slot.timeIntervalSinceNow) * 1e9))
            if let data = await get(url) { return try? JSONSerialization.jsonObject(with: data) as? [String: Any] }
        }
        return nil
    }

    private func get(_ url: URL) async -> Data? {
        guard let (data, response) = try? await Self.session.data(from: url), (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return data
    }

    private func save(_ name: String, _ entry: Entry) {
        known[name] = entry
        try? JSONEncoder().encode(known).write(to: Self.file, options: .atomic)
    }
}
