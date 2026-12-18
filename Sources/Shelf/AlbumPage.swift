import SwiftUI
import AppKit

/// One album opened out: cover and description on top, its songs underneath.
/// Used from the crate on the Albums page and from an artist's page.
struct AlbumPage: View {
    let album: Album
    let back: String                    // where the back button returns to
    var close: () -> Void
    @EnvironmentObject var library: Library
    @EnvironmentObject var player: Player
    @EnvironmentObject var art: Artwork
    @ObservedObject private var favorites = Favorites.shared
    @ObservedObject private var notes = AlbumNotes.shared
    @State private var whole = false        // the description is opened past its first lines

    var body: some View {
        let accent = AccentStore.color(id: album.id, image: art.image(for: album))
        GeometryReader { geo in
            let side = min(320, max(220, geo.size.width * 0.27))
            ZStack(alignment: .topLeading) {
                Theme.bg
                RadialGradient(colors: [accent.opacity(0.22), .clear], center: UnitPoint(x: 0.85, y: 0.15), startRadius: 0, endRadius: 620)
                    .allowsHitTesting(false)
                BarScroll(inset: 8) {
                    VStack(alignment: .leading, spacing: 30) {
                        header(side: side, accent: accent)
                        songs(accent)
                    }
                    .padding(.horizontal, 32).padding(.top, 74).padding(.bottom, 34)
                }
                Button(action: close) {
                    Text("← \(back)").eyebrow().foregroundStyle(.white).padding(.horizontal, 14).padding(.vertical, 9)
                        .overlay(Rectangle().stroke(Color.white.opacity(0.3))).background(Theme.bg).contentShape(Rectangle())
                }
                .buttonStyle(.plain).keyboardShortcut(.cancelAction).padding(.leading, 32).padding(.top, 22)
            }
        }
    }

    private func header(side: CGFloat, accent: Color) -> some View {
        HStack(alignment: .bottom, spacing: 30) {
            Cover(id: album.id, path: album.tracks.first?.path, large: true)
                .overlay { if let t = album.tracks.first { MotionCover(track: t) } }
                .frame(width: side, height: side).clipped()
                .overlay(Rectangle().stroke(Color.white.opacity(0.18)))
                .shadow(color: .black.opacity(0.55), radius: 22, y: 14)
            VStack(alignment: .leading, spacing: 12) {
                Text("Album").eyebrow()
                Text(album.title).font(.system(size: 44, weight: .heavy)).textCase(.uppercase).lineLimit(2).minimumScaleFactor(0.45)
                Text("By \(album.artist)").font(.system(size: 13, design: .monospaced)).textCase(.uppercase).foregroundStyle(accent).lineLimit(1)
                Text(facts).eyebrow()
                description
                HStack(spacing: 10) {
                    Button { player.play(album.tracks, at: 0, shuffled: false) } label: { button("play.fill", "Play all", filled: true) }
                    Button { player.play(album.tracks.shuffled(), at: 0) } label: { button("shuffle", "Shuffle", filled: false) }
                    Menu {
                        AddToPlaylistMenu(tracks: album.tracks, title: "Add album to playlist")
                        Button("Add all to Liked") { album.tracks.filter { !favorites.paths.contains($0.path) }.forEach(favorites.toggle) }
                        Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting(album.tracks.map(\.url)) }
                    } label: { button("ellipsis", "More", filled: false) }
                    .menuStyle(.button).menuIndicator(.hidden).fixedSize()
                }
                .buttonStyle(.plain).padding(.top, 4)
            }
            .frame(maxWidth: 560, alignment: .leading)
            Spacer(minLength: 0)
            roundPlay
        }
    }

    private var facts: String {
        let n = album.tracks.count
        return [album.year, album.genre, "\(n) song\(n == 1 ? "" : "s")", album.totalLabel].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    @ViewBuilder private var description: some View {
        let found = notes.text(for: album)
        let text = found ?? fallback
        VStack(alignment: .leading, spacing: 6) {
            Text(text).font(.system(size: 12)).lineSpacing(3).foregroundStyle(.white.opacity(0.7))
                .lineLimit(whole ? nil : 3).fixedSize(horizontal: false, vertical: true)
            if found != nil {
                HStack(spacing: 10) {
                    if text.count > 230 {
                        Button { whole.toggle() } label: { Text(whole ? "Show less" : "Read more").eyebrow().foregroundStyle(.white).contentShape(Rectangle()) }
                            .buttonStyle(.plain)
                    }
                    Text("From Wikipedia").eyebrow()
                }
            }
        }
    }

    /// Said when there is no article: only what the files themselves tell.
    private var fallback: String {
        let n = album.tracks.count
        let kind = n == 1 ? "single" : n < 7 ? "EP" : "album"
        let about = [album.year, album.genre.lowercased()].filter { !$0.isEmpty }.joined(separator: " ")
        let article = about.first.map { "8aeiou".contains($0) } ?? (kind != "single") ? "An" : "A"
        return "\(article) \(about.isEmpty ? "" : about + " ")\(kind) by \(album.artist), opening with “\(album.tracks.first?.title ?? album.title)”."
    }

    private var roundPlay: some View {
        let here = player.current?.albumID == album.id
        return Button { if here { player.toggle() } else { player.play(album.tracks, at: 0, shuffled: false) } } label: {
            Image(systemName: here && player.isPlaying ? "pause.fill" : "play.fill").font(.system(size: 22)).foregroundStyle(.black)
                .frame(width: 66, height: 66).background(Circle().fill(.white)).contentShape(Circle())
        }
        .buttonStyle(.plain)
    }

    private func button(_ icon: String, _ title: String, filled: Bool) -> some View {
        HStack(spacing: 8) { Image(systemName: icon); Text(title) }
            .font(.system(size: 11, weight: .bold)).tracking(1.6).textCase(.uppercase)
            .foregroundStyle(filled ? Color.black : Color.white)
            .padding(.horizontal, 18).frame(height: 36)
            .background(filled ? Color.white : Color.clear)
            .overlay(Rectangle().stroke(Color.white.opacity(0.3))).contentShape(Rectangle())
    }

    private func songs(_ accent: Color) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                Text("#").frame(width: 28, alignment: .leading)
                Text("Name").frame(maxWidth: .infinity, alignment: .leading)
                Text("Quality").frame(width: 110, alignment: .leading)
                Image(systemName: "clock").frame(width: 48, alignment: .trailing)
                Color.clear.frame(width: 36, height: 1)
            }
            .eyebrow().padding(.horizontal, 6).padding(.bottom, 10)
            Rectangle().fill(Color.white.opacity(0.2)).frame(height: 1)
            LazyVStack(spacing: 0) {
                ForEach(Array(album.tracks.enumerated()), id: \.element.id) { i, t in
                    AlbumSongRow(n: i + 1, track: t, playing: player.current?.id == t.id, accent: accent,
                                 liked: favorites.paths.contains(t.path), play: { player.play(album.tracks, at: i) }, like: { favorites.toggle(t) })
                }
            }
        }
    }
}

private struct AlbumSongRow: View {
    let n: Int
    let track: Track
    let playing: Bool
    let accent: Color
    let liked: Bool
    var play: () -> Void
    var like: () -> Void
    @State private var over = false
    var body: some View {
        HStack(spacing: 14) {
            Button(action: play) {
                HStack(spacing: 14) {
                    Group {
                        if playing { Image(systemName: "waveform") } else if over { Image(systemName: "play.fill") }
                        else { Text(String(format: "%02d", n)).foregroundStyle(Color.white.opacity(0.4)) }
                    }
                    .font(.system(size: 10, design: .monospaced)).foregroundStyle(accent).frame(width: 28, alignment: .leading)
                    Cover(id: track.albumID, path: track.path).frame(width: 40, height: 40)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(track.title).font(.system(size: 13, weight: .heavy)).textCase(.uppercase).foregroundStyle(playing ? accent : Color.white).lineLimit(1)
                        Text(track.artist).font(.system(size: 10, design: .monospaced)).textCase(.uppercase).foregroundStyle(Color.white.opacity(0.45)).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Text(track.formatLabel).font(.system(size: 10, design: .monospaced)).foregroundStyle(Theme.dim).frame(width: 110, alignment: .leading)
                    Text(track.timeString).font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.dim).frame(width: 48, alignment: .trailing)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            TrackCardButton(track: track, lit: over)
            Button(action: like) {
                Image(systemName: liked ? "heart.fill" : "heart").font(.system(size: 13)).foregroundStyle(liked ? accent : Theme.dim)
                    .frame(width: 36, height: 56).contentShape(Rectangle())
            }
            .buttonStyle(.plain).help(liked ? "Remove from Liked" : "Add to Liked")
        }
        .frame(height: 58).padding(.horizontal, 6)
        .background(playing || over ? Color.white.opacity(0.05) : Color.clear)
        .overlay(alignment: .bottom) { Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1) }
        .onHover { over = $0 }
        .contextMenu { TrackMenu(track: track) }
    }
}

/// A few sentences about an album from its Wikipedia article (the album and artist names are sent).
/// An article is only used if it is clearly about this release. Saved in `artists/albums.json`.
@MainActor
final class AlbumNotes: ObservableObject {
    static let shared = AlbumNotes()
    @Published private var notes: [String: String]     // "" when there is no article
    private var asking: Set<String> = []
    private var file: URL { Library.supportDir.appendingPathComponent("artists/albums.json") }

    init() {
        let f = Library.supportDir.appendingPathComponent("artists/albums.json")
        notes = (try? Data(contentsOf: f)).flatMap { try? JSONDecoder().decode([String: String].self, from: $0) } ?? [:]
    }

    func reset() { notes = [:] }

    func text(for album: Album) -> String? {
        if let t = notes[album.id] { return t.isEmpty ? nil : t }
        let online = UserDefaults.standard.object(forKey: "onlineLookups") as? Bool ?? true
        guard online, !asking.contains(album.id) else { return nil }
        asking.insert(album.id)
        Task {
            let (text, answered) = await look(album)
            asking.remove(album.id)
            guard answered else { return }      // offline: ask again next time
            notes[album.id] = text ?? ""
            try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? JSONEncoder().encode(notes).write(to: file, options: .atomic)
        }
        return nil
    }

    private func look(_ album: Album) async -> (String?, Bool) {
        func plain(_ s: String) -> String { s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).filter { $0.isLetter || $0.isNumber } }
        // "Dracula (with JENNIE) + Instrumental" and "Name - Single" are written up as "Dracula" and "Name"
        let title = album.title.replacingOccurrences(of: #"\s*([(\[].*|\+ .*|- (Single|EP))$"#, with: "", options: .regularExpression)
        let artist = album.artist.components(separatedBy: CharacterSet(charactersIn: ",;&"))[0].trimmingCharacters(in: .whitespaces)
        guard !plain(title).isEmpty, artist != "Unknown Artist" else { return (nil, true) }
        var c = URLComponents(string: "https://en.wikipedia.org/w/api.php")!
        c.queryItems = [("action", "query"), ("list", "search"), ("srsearch", "\(title) \(artist) \(album.tracks.count > 3 ? "album" : "")"),
                        ("srlimit", "6"), ("format", "json")].map { URLQueryItem(name: $0.0, value: $0.1) }
        guard let found = await get(c.url!), let hits = (found["query"] as? [String: Any])?["search"] as? [[String: Any]] else { return (nil, false) }
        var answered = true
        for hit in hits {
            guard let name = hit["title"] as? String,
                  plain(name.replacingOccurrences(of: #"\s*\(.*\)$"#, with: "", options: .regularExpression)) == plain(title),
                  let t = name.replacingOccurrences(of: " ", with: "_").addingPercentEncoding(withAllowedCharacters: .urlPathAllowed.subtracting(CharacterSet(charactersIn: "/?"))),
                  let url = URL(string: "https://en.wikipedia.org/api/rest_v1/page/summary/\(t)") else { continue }
            guard let page = await get(url) else { answered = false; continue }
            let text = page["extract"] as? String ?? ""
            let about = (page["description"] as? String ?? "") + " " + text.prefix(200)
            let release = about.range(of: #"(?i)\b(album|EP|soundtrack|mixtape|single|song|compilation)\b"#, options: .regularExpression) != nil
            if page["type"] as? String == "standard", release, plain(text).contains(plain(artist)) { return (text, true) }
        }
        return (nil, answered)
    }

    private func get(_ url: URL) async -> [String: Any]? {
        var r = URLRequest(url: url)
        r.setValue("Shelf/1.0 (local music player)", forHTTPHeaderField: "User-Agent")
        r.timeoutInterval = 15
        guard let (d, resp) = try? await URLSession.shared.data(for: r), (resp as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return try? JSONSerialization.jsonObject(with: d) as? [String: Any]
    }
}
