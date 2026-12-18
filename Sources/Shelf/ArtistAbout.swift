import SwiftUI
import AppKit

/// What the "About" card needs beyond the photo and biography: a few facts and the artist's own links
/// from MusicBrainz, and the looping video some artists have on their public Apple Music page.
/// Only the artist's name is sent. Both are kept so they are asked for once.
@MainActor
final class ArtistDetails: ObservableObject {
    static let shared = ArtistDetails()

    struct Link: Codable, Hashable { var name: String; var url: URL }
    struct Entry: Codable { var type: String; var from: String; var since: String; var links: [Link] }

    @Published private var known: [String: Entry]
    @Published private var videos: [String: URL] = [:]
    private var asked: Set<String> = []
    private var askedVideo: Set<String> = []

    private nonisolated static var file: URL { Library.supportDir.appendingPathComponent("artists/details.json") }
    private nonisolated static var videoFolder: URL {
        let d = Library.supportDir.appendingPathComponent("artists/videos")
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true); return d
    }

    private init() { known = (try? Data(contentsOf: Self.file)).flatMap { try? JSONDecoder().decode([String: Entry].self, from: $0) } ?? [:] }

    func reset() { known = [:]; videos = [:]; asked = []; askedVideo = [] }

    func entry(for name: String) -> Entry? {
        if let e = known[name] { return e }
        if OnlineArt.shared.enabled, name != "Unknown Artist", !asked.contains(name) { asked.insert(name); Task { await look(name) } }
        return nil
    }

    func video(for name: String) -> URL? {
        if let v = videos[name] { return v }
        guard !askedVideo.contains(name), name != "Unknown Artist" else { return nil }
        askedVideo.insert(name)
        let saved = Self.videoFolder.appendingPathComponent(stableKey(name) + ".mp4")
        let none = Self.videoFolder.appendingPathComponent(stableKey(name) + ".none")
        if FileManager.default.fileExists(atPath: saved.path) { DispatchQueue.main.async { self.videos[name] = saved } }
        else if OnlineArt.shared.enabled, !FileManager.default.fileExists(atPath: none.path) {
            Task.detached(priority: .utility) {
                switch await MotionArt.artistVideo(name, to: saved) {
                case .saved: await MainActor.run { self.videos[name] = saved }
                case .none: try? Data().write(to: none)
                case .unreachable: break
                }
            }
        }
        return nil
    }

    private func look(_ name: String) async {
        func plain(_ s: String) -> String { s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) }
        var search = URLComponents(string: "https://musicbrainz.org/ws/2/artist")!
        search.queryItems = [URLQueryItem(name: "query", value: "artist:\"\(name.replacingOccurrences(of: "\"", with: ""))\""),
                             URLQueryItem(name: "fmt", value: "json"), URLQueryItem(name: "limit", value: "5")]
        guard let first = await Listeners.shared.musicBrainz(search.url!), let found = first["artists"] as? [[String: Any]] else { return }
        // the same name exactly; a near miss would show somebody else's accounts
        guard let id = found.first(where: { plain($0["name"] as? String ?? "") == plain(name) })?["id"] as? String,
              let url = URL(string: "https://musicbrainz.org/ws/2/artist/\(id)?inc=url-rels&fmt=json") else {
            return keep(name, Entry(type: "", from: "", since: "", links: []))
        }
        guard let a = await Listeners.shared.musicBrainz(url) else { return }
        var links: [Link] = []
        for r in a["relations"] as? [[String: Any]] ?? [] where r["ended"] as? Bool != true {
            guard let s = (r["url"] as? [String: Any])?["resource"] as? String, let u = URL(string: s), u.scheme == "https" || u.scheme == "http",
                  let host = u.host else { continue }
            func on(_ domain: String) -> Bool { host == domain || host.hasSuffix("." + domain) }
            let label: String? = r["type"] as? String == "official homepage" ? "Website"
                : on("instagram.com") ? "Instagram" : on("twitter.com") || on("x.com") ? "X" : on("tiktok.com") ? "TikTok"
                : on("youtube.com") ? "YouTube" : on("facebook.com") ? "Facebook" : on("soundcloud.com") ? "SoundCloud"
                : host == "open.spotify.com" ? "Spotify" : host == "music.apple.com" ? "Apple Music" : nil
            if let label, !links.contains(where: { $0.name == label }) { links.append(Link(name: label, url: u)) }
        }
        let order = ["Website", "Instagram", "X", "TikTok", "YouTube", "Facebook", "SoundCloud", "Spotify", "Apple Music"]
        links.sort { order.firstIndex(of: $0.name)! < order.firstIndex(of: $1.name)! }
        let span = a["life-span"] as? [String: Any]
        keep(name, Entry(type: a["type"] as? String ?? "", from: (a["area"] as? [String: Any])?["name"] as? String ?? "",
                         since: String((span?["begin"] as? String ?? "").prefix(4)), links: links))
    }

    private func keep(_ name: String, _ entry: Entry) {
        known[name] = entry
        try? JSONEncoder().encode(known).write(to: Self.file, options: .atomic)
    }
}

/// The card near the foot of an artist's page: video or photo, then who they are and how they compare.
struct ArtistAbout: View {
    let artist: Artist
    let accent: Color
    let width: CGFloat
    let playing: Bool
    var show: (String) -> Void
    @EnvironmentObject var library: Library
    @EnvironmentObject var online: OnlineArt
    @ObservedObject private var details = ArtistDetails.shared
    @ObservedObject private var listeners = Listeners.shared
    @AppStorage("motionArt") private var motion = true

    private struct Place: Identifiable { let artist: Artist; let count: String; let value: Double; var id: String { artist.id } }

    /// "96.1M" as a number, for putting artists in order.
    private static func value(_ s: String) -> Double {
        let scale: Double = s.hasSuffix("B") ? 1e9 : s.hasSuffix("M") ? 1e6 : s.hasSuffix("K") ? 1e3 : 1
        return (Double(s.filter { $0.isNumber || $0 == "." }) ?? 0) * scale
    }

    var body: some View {
        let _ = online.tick
        let entry = details.entry(for: artist.name)
        let places = library.artists.compactMap { a -> Place? in
            guard let e = listeners.known[a.name], !e.count.isEmpty else { return nil }
            return Place(artist: a, count: e.count, value: Self.value(e.count))
        }.sorted { $0.value > $1.value }
        let rank = places.firstIndex { $0.id == artist.id }
        let waiting = library.artists.filter { listeners.known[$0.name] == nil && $0.name != "Unknown Artist" }.count

        VStack(alignment: .leading, spacing: 0) {
            picture(height: min(500, max(300, width * 0.44)), count: rank.map { places[$0].count } ?? listeners.count(for: artist.name))
            HStack(alignment: .top, spacing: 34) {
                VStack(alignment: .leading, spacing: 18) {
                    if let bio = online.bio(for: artist.name) {
                        Text(bio).font(.system(size: 13)).lineSpacing(5).foregroundStyle(.white.opacity(0.75)).fixedSize(horizontal: false, vertical: true)
                        Text("From Wikipedia").eyebrow()
                    }
                    if let e = entry {
                        HStack(alignment: .top, spacing: 30) {
                            fact("Type", e.type); fact("From", e.from); fact(e.type == "Person" ? "Born" : "Since", e.since)
                        }
                        if !e.links.isEmpty {
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 8)], alignment: .leading, spacing: 8) {
                                ForEach(e.links, id: \.self) { l in
                                    Button { NSWorkspace.shared.open(l.url) } label: {
                                        Text("\(l.name) ↗").font(.system(size: 10, weight: .medium)).tracking(1.2).textCase(.uppercase).lineLimit(1)
                                            .frame(maxWidth: .infinity).padding(.vertical, 9)
                                            .overlay(Rectangle().stroke(Color.white.opacity(0.3))).contentShape(Rectangle())
                                    }.buttonStyle(.plain).help(l.url.absoluteString)
                                }
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                standing(places, rank, waiting).frame(width: min(360, max(260, width * 0.32)))
            }
            .padding(26)
        }
        .background(Color.white.opacity(0.035))
        .overlay(Rectangle().stroke(Color.white.opacity(0.16)))
        .onAppear { listeners.countAll([artist.name] + library.artists.map(\.name)) }
    }

    private func picture(height: CGFloat, count: String?) -> some View {
        let video = motion ? details.video(for: artist.name) : nil
        return ZStack(alignment: .bottomLeading) {
            Color.black
            Color.clear.overlay {
                if let video { LoopingVideo(url: video, playing: playing).id(video) }
                else if let img = online.image(for: artist.name) { Image(nsImage: img).resizable().scaledToFill() }
                else { Cover(id: artist.albums[0].id, path: artist.albums[0].tracks.first?.path, large: true) }
            }
            .clipped().allowsHitTesting(false)
            LinearGradient(colors: [.clear, .black.opacity(0.85)], startPoint: .center, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 8) {
                Text("About").eyebrow().foregroundStyle(.white)
                Text(artist.name).font(.system(size: 34, weight: .heavy)).textCase(.uppercase).lineLimit(1).minimumScaleFactor(0.5)
                if let count {
                    HStack(spacing: 8) {
                        Text(count).font(.system(size: 22, weight: .heavy)).foregroundStyle(accent)
                        Text("monthly listeners on Spotify").eyebrow().foregroundStyle(.white)
                    }
                }
            }.padding(26)
        }
        .frame(height: height).clipped()
    }

    @ViewBuilder private func fact(_ title: String, _ value: String) -> some View {
        if !value.isEmpty {
            VStack(alignment: .leading, spacing: 5) {
                Text(title).eyebrow()
                Text(value).font(.system(size: 13, weight: .bold)).textCase(.uppercase)
            }
        }
    }

    /// The artist's place among everyone in the library by listeners, with the neighbours above and below.
    private func standing(_ places: [Place], _ rank: Int?, _ waiting: Int) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("In your library").eyebrow()
            if let rank {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("#\(rank + 1)").font(.system(size: 46, weight: .heavy)).foregroundStyle(accent)
                    Text("of \(places.count) by listeners").eyebrow()
                }.padding(.top, 6).padding(.bottom, 10)
                let first = max(0, min(rank - 2, places.count - 5))
                ForEach(Array(places.enumerated())[first..<min(places.count, first + 5)], id: \.element.id) { i, p in
                    Button { show(p.id) } label: {
                        HStack(spacing: 12) {
                            Text("\(i + 1)").frame(width: 30, alignment: .leading).foregroundStyle(Color.white.opacity(0.45))
                            Text(p.artist.name).textCase(.uppercase).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                            Text(p.count)
                        }
                        .font(.system(size: 11, weight: i == rank ? .bold : .regular, design: .monospaced))
                        .foregroundStyle(i == rank ? accent : Color.white.opacity(0.8))
                        .frame(height: 34)
                        .overlay(alignment: .bottom) { Rectangle().fill(Color.white.opacity(0.1)).frame(height: 1) }
                        .contentShape(Rectangle())
                    }.buttonStyle(.plain).disabled(i == rank)
                }
            } else {
                Text(listeners.known[artist.name] == nil ? "Counting…" : "No listener figure for this artist")
                    .font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.dim).padding(.top, 10)
            }
            if waiting > 0, OnlineArt.shared.enabled {
                Text("\(waiting) artists still to be counted").font(.system(size: 10, design: .monospaced)).foregroundStyle(Theme.dim).padding(.top, 10)
            }
        }
    }
}
