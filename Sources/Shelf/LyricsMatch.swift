import Foundation

/// Picks the LRCLIB entry that belongs to the exact recording in a file. The same song is
/// often there as solo, duet and remix versions under one name, some of them mislabelled.
enum LyricsMatch {
    struct Result {
        let json: [String: Any]
        let sure: Bool      // false when a service didn't answer: don't cache, ask again next time
    }

    static func find(title: String, artist: String, album: String, duration: Double, isrc: String?) async -> Result? {
        var sure = true
        var guests = featured(title) + featured(album) + featured(artist)
        // tags often leave the guest out; the recording code still knows who is on it
        if let code = isrc?.filter({ $0.isLetter || $0.isNumber }), code.count == 12 {
            if let names = await credit(code, duration: duration) {
                guests += names.filter { !fold(artist).contains(fold($0)) }
            } else { sure = false }
        }
        guests = guests.map(fold).filter { !$0.isEmpty }

        let name = strip(title)
        let lead = strip(artist).components(separatedBy: CharacterSet(charactersIn: ",;&"))[0].trimmingCharacters(in: .whitespaces)
        var queries = [[URLQueryItem(name: "track_name", value: name), URLQueryItem(name: "artist_name", value: lead)]]
        if let g = guests.first { queries.insert([URLQueryItem(name: "q", value: "\(name) \(lead) \(g)")], at: 0) }

        var found: [Int: [String: Any]] = [:]
        for q in queries {
            var c = URLComponents(string: "https://lrclib.net/api/search")!
            c.queryItems = q
            guard let list = await json(c.url!) as? [[String: Any]] else { sure = false; continue }
            for e in list { if let id = e["id"] as? Int { found[id] = e } }
        }

        let candidates = found.values.compactMap { e -> Candidate? in
            let track = fold(e["trackName"] as? String ?? ""), by = fold(e["artistName"] as? String ?? "")
            guard track.contains(fold(name)), by.contains(fold(lead)) || guests.contains(where: by.contains) else { return nil }
            let synced = e["syncedLyrics"] as? String ?? "", plain = e["plainLyrics"] as? String ?? ""
            let lines = Lyrics.parse(synced).filter { !$0.text.isEmpty }
            guard lines.count >= 5 || plain.count > 80 else { return nil }
            let length = e["duration"] as? Double ?? 0
            let fields = [(by, 4), (track, 2), (fold(e["albumName"] as? String ?? ""), 1)]
            let score = fields.reduce(0) { sum, f in sum + (guests.contains(where: f.0.contains) ? f.1 : 0) }
            let timed = lines.count >= 5 && abs(length - duration) <= 3 && (lines.last?.time ?? 0) <= duration + 3
            return Candidate(json: e, score: score, off: abs(length - duration), timed: timed,
                             phrases: phrases(lines.isEmpty ? plain : lines.map(\.text).joined(separator: " ")))
        }

        // timed lyrics only from a version of the same length, or they would scroll out of step
        var pool = candidates.filter(\.timed)
        let timed = !pool.isEmpty
        if !timed { pool = candidates }
        guard let top = pool.map(\.score).max() else { return nil }
        pool = pool.filter { $0.score == top }
        // uploads disagree, so take the one most of the others agree with
        func agreement(_ c: Candidate) -> Double {
            pool.reduce(0) { $0 + Double(c.phrases.intersection($1.phrases).count) / Double(max(1, c.phrases.union($1.phrases).count)) }
        }
        let ranked = pool.map { (c: $0, a: agreement($0)) }
        guard let best = ranked.max(by: { ($0.a, -$0.c.off) < ($1.a, -$1.c.off) })?.c else { return nil }
        var out = best.json
        if !timed { out["syncedLyrics"] = nil }
        return Result(json: out, sure: sure)
    }

    private struct Candidate {
        let json: [String: Any]
        let score: Int
        let off: Double
        let timed: Bool
        let phrases: Set<String>
    }

    private static func fold(_ s: String) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).trimmingCharacters(in: .whitespaces)
    }

    private static let guestPattern = #"(?i)(?:[(\[]\s*(?:with|feat\.?|ft\.?|featuring)|\s(?:feat\.|ft\.|featuring))\s+([^)\]]+)[)\]]?"#

    /// Names in "(with X)", "[feat. X & Y]" or "… ft. X".
    private static func featured(_ s: String) -> [String] {
        guard let re = try? NSRegularExpression(pattern: guestPattern) else { return [] }
        return re.matches(in: s, range: NSRange(s.startIndex..., in: s)).flatMap { m -> [String] in
            guard let r = Range(m.range(at: 1), in: s) else { return [] }
            return s[r].components(separatedBy: CharacterSet(charactersIn: ",&")).map { $0.trimmingCharacters(in: .whitespaces) }
        }
    }

    private static func strip(_ s: String) -> String {
        s.replacingOccurrences(of: guestPattern, with: "", options: .regularExpression).trimmingCharacters(in: .whitespaces)
    }

    private static func phrases(_ s: String) -> Set<String> {
        let w = s.lowercased().split { !$0.isLetter && $0 != "'" }
        return Set((0..<max(0, w.count - 3)).map { w[$0..<$0 + 4].joined(separator: " ") })
    }

    /// Everyone credited on the recording with this ISRC. nil if MusicBrainz didn't answer.
    private static func credit(_ isrc: String, duration: Double) async -> [String]? {
        let url = URL(string: "https://musicbrainz.org/ws/2/isrc/\(isrc)?inc=artist-credits&fmt=json")!
        for attempt in 0..<3 {      // it often says it is busy
            if attempt > 0 { try? await Task.sleep(nanoseconds: 1_500_000_000) }
            let (object, status) = await fetch(url)
            if status == 404 || status == 400 { return [] }
            guard let recordings = (object as? [String: Any])?["recordings"] as? [[String: Any]] else { continue }
            func off(_ r: [String: Any]) -> Double { abs((r["length"] as? Double ?? 0) / 1000 - duration) }
            let nearest = recordings.min { off($0) < off($1) }
            return (nearest?["artist-credit"] as? [[String: Any]])?.compactMap { $0["name"] as? String } ?? []
        }
        return nil
    }

    private static func json(_ url: URL) async -> Any? { await fetch(url).0 }

    private static func fetch(_ url: URL) async -> (Any?, Int) {
        var r = URLRequest(url: url)
        r.setValue("Shelf/1.0 (local music player)", forHTTPHeaderField: "User-Agent")
        r.timeoutInterval = 15
        guard let (d, resp) = try? await URLSession.shared.data(for: r), let status = (resp as? HTTPURLResponse)?.statusCode else { return (nil, 0) }
        return (status == 200 ? try? JSONSerialization.jsonObject(with: d) : nil, status)
    }
}
