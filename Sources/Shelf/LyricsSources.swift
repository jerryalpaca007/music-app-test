import Foundation

struct LyricWord: Hashable {
    let text: String        // a word, or one syllable of it
    let time: Double
    let end: Double
    let space: Bool         // a space follows
}

struct LyricLine: Hashable {
    let time: Double
    let text: String
    var end: Double? = nil                  // only known to sources that time each word
    var words: [LyricWord] = []
    var backing: [LyricWord] = []           // background vocals sung under the line
    var right = false                       // the second singer of a duet
    var until: Double { max(end ?? time, backing.last?.end ?? time) }
}

/// Where lyrics are looked for. Chosen in Settings.
enum LyricsSource: String, CaseIterable {
    case auto, lrcred, lrclib, file
    static let key = "lyricsSource"
    static var chosen: LyricsSource { UserDefaults.standard.string(forKey: key).flatMap(LyricsSource.init) ?? .auto }
    var label: String {
        switch self { case .auto: "Automatic"; case .lrcred: "lrc.red"; case .lrclib: "LRCLIB"; case .file: "From the file" }
    }
    var detail: String {
        switch self {
        case .auto: "lrc.red first, then LRCLIB, then whatever is inside the file."
        case .lrcred: "Word-by-word timing for most songs, matched to the exact recording. An unofficial site."
        case .lrclib: "A free community database, timed line by line."
        case .file: "Only the lyrics saved in the music file. Nothing is looked up."
        }
    }
}

/// What one source had for a song.
struct LyricSheet {
    var lines: [LyricLine] = []
    var plain: String?
    var credit = ""             // shown under the lyrics
}

/// lrc.red times every word, and files songs under their recording code. The code (or the
/// title, artist and length) is sent to it.
enum LrcRed {
    private static let retryAfter: Double = 7 * 86400     // a song it didn't have may turn up later

    static func sheet(title: String, artist: String, duration: Double, isrc: String?, cache: URL, online: Bool) async -> LyricSheet? {
        let saved = (try? Data(contentsOf: cache)).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
        if let saved {
            if let missed = saved["missed"] as? Double {
                if Date().timeIntervalSince1970 - missed < retryAfter { return nil }
            } else { return parse(saved) }
        }
        guard online else { return nil }

        var code = isrc?.filter { $0.isLetter || $0.isNumber }.uppercased() ?? ""
        var (song, answered) = code.count == 12 ? await get("https://lrc.red/s/\(code).song.json") : (nil, true)
        if song == nil, answered {                  // no code in the file, or not filed under it
            var c = URLComponents(string: "https://lrc.red/match.json")!
            c.queryItems = [URLQueryItem(name: "track", value: title), URLQueryItem(name: "artist", value: artist),
                            URLQueryItem(name: "duration", value: String(Int(duration.rounded())))]
            let (found, ok) = await get(c.url!.absoluteString)
            answered = ok
            // only the same title at the same length, so another version's words are never shown
            let hits = (found?["hits"] as? [[String: Any]] ?? []).filter {
                plainName($0["title"] as? String) == plainName(title)
                    && plainName($0["artist"] as? String).contains(plainName(artist.components(separatedBy: CharacterSet(charactersIn: ",;&"))[0]))
                    && abs(($0["duration"] as? Double ?? 0) - duration) <= 3
            }
            func off(_ h: [String: Any]) -> Double { abs((h["duration"] as? Double ?? 0) - duration) }
            code = hits.min { off($0) < off($1) }?["isrc"] as? String ?? ""
            if !code.isEmpty, code.allSatisfy({ $0.isLetter || $0.isNumber }) { (song, answered) = await get("https://lrc.red/s/\(code).song.json") }
        }

        var keep = song ?? ["missed": Date().timeIntervalSince1970]
        keep["source"] = nil                        // a second copy of the lyrics, not used
        if song != nil || answered, let d = try? JSONSerialization.data(withJSONObject: keep) {
            try? FileManager.default.createDirectory(at: cache.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? d.write(to: cache)
        }
        return song.flatMap(parse)
    }

    private static func plainName(_ s: String?) -> String {
        let bare = (s ?? "").replacingOccurrences(of: #"(?i)[(\[]\s*(with|feat|ft)\b[^)\]]*[)\]]"#, with: "", options: .regularExpression)
        return String(bare.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).filter { $0.isLetter || $0.isNumber })
    }

    /// The reply, and whether the site could be asked at all (a "not found" counts as asked).
    private static func get(_ address: String) async -> ([String: Any]?, Bool) {
        guard let url = URL(string: address) else { return (nil, true) }
        var r = URLRequest(url: url)
        r.setValue("Shelf/1.0 (local music player)", forHTTPHeaderField: "User-Agent")
        r.timeoutInterval = 10
        guard let (d, resp) = try? await URLSession.shared.data(for: r), let status = (resp as? HTTPURLResponse)?.statusCode else { return (nil, false) }
        if status == 404 { return (nil, true) }
        guard status == 200, let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return (nil, false) }
        return (j, true)
    }

    static func parse(_ song: [String: Any]) -> LyricSheet? {
        guard let lyrics = song["lyrics"] as? [String: Any], let raw = lyrics["lines"] as? [[String: Any]] else { return nil }
        func words(_ list: Any?) -> [LyricWord] {
            let groups = list as? [[[String: Any]]] ?? []
            return groups.enumerated().flatMap { g, syllables in
                syllables.enumerated().compactMap { i, s in
                    guard let text = s["text"] as? String, let begin = s["begin"] as? Double else { return nil }
                    return LyricWord(text: text, time: begin, end: s["end"] as? Double ?? begin,
                                     space: i == syllables.count - 1 && g < groups.count - 1)
                }
            }
        }
        var sheet = LyricSheet()
        let duet = Set(raw.compactMap { $0["voice"] as? String }).isSuperset(of: ["a", "b"])
        var untimed: [String] = []
        for l in raw {
            guard let text = l["text"] as? String, !text.isEmpty else { continue }
            untimed.append(text)
            guard let begin = l["begin"] as? Double else { continue }
            var line = LyricLine(time: begin, text: text)
            line.end = l["end"] as? Double
            line.words = words(l["words"])
            line.backing = words((l["bg"] as? [String: Any])?["words"])
            line.right = duet && l["voice"] as? String == "b"
            sheet.lines.append(line)
        }
        sheet.lines.sort { $0.time < $1.time }
        sheet.lines = withBreaks(sheet.lines)
        if sheet.lines.isEmpty { sheet.plain = untimed.joined(separator: "\n") }
        if sheet.lines.isEmpty && untimed.isEmpty { return nil }
        let writers = (song["songwriters"] as? [String] ?? []).joined(separator: ", ")
        sheet.credit = "Lyrics from lrc.red" + (writers.isEmpty ? "" : "\nWritten by \(writers)")
        return sheet
    }

    /// Long stretches without singing get their own line of dots that fills as they pass.
    private static func withBreaks(_ lines: [LyricLine]) -> [LyricLine] {
        var out: [LyricLine] = []
        var sung = 0.0
        for l in lines {
            if l.time - sung > 6 {
                var rest = LyricLine(time: sung, text: "")
                rest.end = l.time - 0.3
                out.append(rest)
            }
            out.append(l)
            sung = max(sung, l.end == nil ? l.time : l.until)
        }
        return lines.allSatisfy({ $0.end != nil }) ? out : lines
    }
}
