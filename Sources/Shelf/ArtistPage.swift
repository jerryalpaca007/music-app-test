import SwiftUI

/// The full artist page, built like the genre page: a photo banner, then the songs with the top
/// songs beside them, the albums, and a row of other artists to try.
struct ArtistDetail: View {
    let artist: Artist
    let accent: Color
    var show: (String) -> Void          // open another artist's page
    var close: () -> Void
    @EnvironmentObject var library: Library
    @EnvironmentObject var player: Player
    @EnvironmentObject var online: OnlineArt
    @ObservedObject private var favorites = Favorites.shared
    @ObservedObject private var listeners = Listeners.shared
    @State private var everySong = false
    @State private var everyAlbum = false
    @State private var opened: Album?
    @Environment(\.isEnabled) private var enabled      // false while the full-screen player covers the page

    var body: some View {
        let _ = online.tick
        let songs = artist.tracks
        GeometryReader { geo in
            let side = min(340, max(260, geo.size.width * 0.28))
            ZStack(alignment: .topLeading) {
                Theme.bg
                BarScroll(inset: 8) {
                    VStack(alignment: .leading, spacing: 34) {
                        banner(width: geo.size.width, height: min(600, max(380, geo.size.height * 0.68)), songs: songs)
                        HStack(alignment: .top, spacing: 34) {
                            songList(songs).frame(maxWidth: .infinity)
                            topSongs(songs).frame(width: side)
                        }
                        .padding(.horizontal, 32)
                        albums.padding(.horizontal, 32)
                        ArtistAbout(artist: artist, accent: accent, width: geo.size.width - 72, playing: opened == nil && enabled, show: show)
                            .padding(.horizontal, 32)
                        others
                    }
                    .padding(.bottom, 34)
                }
                .id(artist.id)          // a new artist starts at the top
                Button(action: close) {
                    Text("← Artists").eyebrow().foregroundStyle(.white).padding(.horizontal, 14).padding(.vertical, 9)
                        .background(Color.black.opacity(0.65)).overlay(Rectangle().stroke(Color.white.opacity(0.3))).contentShape(Rectangle())
                }
                .buttonStyle(.plain).keyboardShortcut(.cancelAction).padding(.leading, 24).padding(.top, 20)
                .disabled(opened != nil)        // esc closes the open album first
                if let a = opened {
                    AlbumPage(album: a, back: artist.name) { withAnimation(.easeInOut(duration: 0.3)) { opened = nil } }
                        .transition(.opacity)
                }
            }
        }
        .onChange(of: artist.id) { everySong = false; everyAlbum = false; opened = nil }
    }

    private func banner(width: CGFloat, height: CGFloat, songs: [Track]) -> some View {
        let minutes = Int(songs.reduce(0) { $0 + $1.duration } / 60)
        return ZStack(alignment: .bottomLeading) {
            LinearGradient(colors: [Theme.bg, accent.opacity(0.16)], startPoint: .leading, endPoint: .trailing)
            // the whole picture, as tall as the banner, fading in from its left edge
            Group {
                if let img = online.image(for: artist.name) { Image(nsImage: img).resizable().aspectRatio(contentMode: .fit) }
                else { Cover(id: artist.albums[0].id, path: artist.albums[0].tracks.first?.path, large: true).aspectRatio(1, contentMode: .fit) }
            }
            .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.22)], startPoint: .leading, endPoint: .trailing))
            .frame(maxWidth: width * 0.7, maxHeight: height, alignment: .trailing)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
            .allowsHitTesting(false)
            LinearGradient(stops: [.init(color: .clear, location: 0.5), .init(color: Theme.bg, location: 1)], startPoint: .top, endPoint: .bottom)
                .allowsHitTesting(false)
            VStack(alignment: .leading, spacing: 10) {
                Text("Artist").eyebrow()
                Text(artist.name).font(.system(size: 64, weight: .heavy)).textCase(.uppercase).lineLimit(2).minimumScaleFactor(0.4)
                if let n = listeners.count(for: artist.name) {
                    HStack(spacing: 8) {
                        Text(n).font(.system(size: 22, weight: .heavy)).foregroundStyle(accent)
                        Text("monthly listeners on Spotify").eyebrow()
                    }
                }
                Text("\(count(artist.albums.count, "album")) · \(count(songs.count, "song")) · \(minutes) min").eyebrow()
                Text(online.bio(for: artist.name) ?? "").font(.system(size: 12)).foregroundStyle(.white.opacity(0.65)).lineLimit(3)
                HStack(spacing: 12) {
                    Button { player.play(songs, at: 0, shuffled: false) } label: { pill("play.fill", "Play", filled: true) }
                    Button { player.play(songs.shuffled(), at: 0) } label: { pill("shuffle", "Shuffle", filled: false) }
                }
                .buttonStyle(.plain).padding(.top, 6)
            }
            .frame(width: min(520, width * 0.48), alignment: .leading)
            .padding(.horizontal, 32).padding(.bottom, 14)
        }
        .frame(width: width, height: height)
        .clipped()
    }

    private func songList(_ songs: [Track]) -> some View {
        VStack(spacing: 0) {
            heading("Songs") {
                if songs.count > 5 { chip(everySong ? "Show less" : "See all \(songs.count)") { everySong.toggle() } }
            }
            LazyVStack(spacing: 0) {
                ForEach(Array(songs.prefix(everySong ? songs.count : 5).enumerated()), id: \.element.id) { i, t in
                    SongRow(n: i + 1, track: t, playing: player.current?.id == t.id, accent: accent, play: { player.play(songs, at: i) })
                }
            }
        }
    }

    /// Liked songs come first; there are no play counts to rank by.
    private func topSongs(_ songs: [Track]) -> some View {
        let top = Array((songs.filter { favorites.paths.contains($0.path) } + songs.filter { !favorites.paths.contains($0.path) }).prefix(3))
        return VStack(alignment: .leading, spacing: 0) {
            heading("Top songs") { EmptyView() }
            ForEach(Array(top.enumerated()), id: \.element.id) { i, t in
                Button { player.play(songs, at: songs.firstIndex(of: t) ?? 0) } label: {
                    HStack(spacing: 14) {
                        Text(String(format: "%02d", i + 1)).font(.system(size: 30, weight: .heavy)).foregroundStyle(i == 0 ? accent : Color.white.opacity(0.35))
                            .frame(width: 44, alignment: .leading)
                        Cover(id: t.albumID, path: t.path).frame(width: 52, height: 52)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(t.title).font(.system(size: 12, weight: .heavy)).textCase(.uppercase).lineLimit(1)
                            Text(t.album).font(.system(size: 10, design: .monospaced)).textCase(.uppercase).foregroundStyle(Color.white.opacity(0.45)).lineLimit(1)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        Image(systemName: player.current?.id == t.id && player.isPlaying ? "waveform" : "play.fill").font(.system(size: 10))
                    }
                    .frame(height: 72)
                    .overlay(alignment: .bottom) { Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1) }
                    .contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
        }
    }

    private var albums: some View {
        let all = artist.albums.sorted { $0.year > $1.year }
        return VStack(alignment: .leading, spacing: 0) {
            heading("Albums") {
                if all.count > 1 { chip(everyAlbum ? "Show less" : "View all \(all.count)") { everyAlbum.toggle() } }
            }
            if everyAlbum {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 170, maximum: 230), spacing: 18, alignment: .top)], alignment: .leading, spacing: 22) {
                    ForEach(all) { album($0) }
                }
                .padding(.top, 16)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 18) {
                        ForEach(all) { album($0).frame(width: 170) }
                    }
                }
                .frame(height: 216).padding(.top, 16)
            }
        }
    }

    private func album(_ a: Album) -> some View {
        Button { withAnimation(.easeInOut(duration: 0.3)) { opened = a } } label: {
            VStack(alignment: .leading, spacing: 7) {
                Color.clear.aspectRatio(1, contentMode: .fit).overlay { Cover(id: a.id, path: a.tracks.first?.path) }.clipped()
                    .overlay(Rectangle().stroke(Color.white.opacity(0.18)))
                Text(a.title).font(.system(size: 12, weight: .heavy)).textCase(.uppercase).lineLimit(1)
                Text(a.year).font(.system(size: 10, design: .monospaced)).foregroundStyle(Theme.dim)
            }
            .contentShape(Rectangle())
        }.buttonStyle(.plain).help("Open \(a.title)")
    }

    /// Others in your library who share this artist's main genre, in one row.
    @ViewBuilder private var others: some View {
        let genre = mainGenre(artist)
        let alike = library.artists.filter { $0.id != artist.id && !genre.isEmpty && mainGenre($0) == genre }
            .sorted { $0.tracks.count > $1.tracks.count }
        if !alike.isEmpty {
            VStack(alignment: .leading, spacing: 16) {
                heading("More \(genre)") { EmptyView() }.padding(.horizontal, 32)
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 14) {
                        ForEach(alike.prefix(24)) { a in
                            Button { show(a.id) } label: {
                                ZStack(alignment: .bottomLeading) {
                                    Color(white: 0.1)
                                    Color.clear.overlay {
                                        if let img = online.image(for: a.name) { Image(nsImage: img).resizable().scaledToFill() }
                                        else { Cover(id: a.albums[0].id, path: a.albums[0].tracks.first?.path) }
                                    }
                                    LinearGradient(colors: [.clear, .black.opacity(0.8)], startPoint: .center, endPoint: .bottom)
                                    Text(a.name).font(.system(size: 13, weight: .heavy)).textCase(.uppercase).lineLimit(2).padding(12)
                                }
                                .frame(width: 150, height: 200).clipped()
                                .overlay(Rectangle().stroke(Color.white.opacity(0.18)))
                                .contentShape(Rectangle())
                            }.buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 32)
                }
                .frame(height: 200)
            }
        }
    }

    /// A small spaced label over a hairline, with room for a button at the far end.
    private func heading<T: View>(_ title: String, @ViewBuilder _ trailing: () -> T) -> some View {
        VStack(spacing: 8) {
            HStack { Text(title).eyebrow(); Spacer(); trailing() }.frame(height: 28)
            Rectangle().fill(Color.white.opacity(0.2)).frame(height: 1)
        }
    }
    private func chip(_ title: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.system(size: 10, weight: .medium)).tracking(1.2).textCase(.uppercase)
                .padding(.horizontal, 10).padding(.vertical, 7)
                .overlay(Rectangle().stroke(Color.white.opacity(0.3))).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
    /// Square like the album page's: the accent for Play, a hairline outline for the rest.
    private func pill(_ icon: String, _ title: String, filled: Bool) -> some View {
        HStack(spacing: 8) { Image(systemName: icon); Text(title) }
            .font(.system(size: 11, weight: .bold)).tracking(1.6).textCase(.uppercase)
            .foregroundStyle(filled ? Color(white: 0.04) : Color.white)
            .padding(.horizontal, 18).frame(height: 36)
            .background(filled ? accent : Color.black.opacity(0.35))
            .overlay(Rectangle().stroke(filled ? accent : Color.white.opacity(0.3))).contentShape(Rectangle())
    }
    private func count(_ n: Int, _ word: String) -> String { "\(n) \(word)\(n == 1 ? "" : "s")" }
    private func mainGenre(_ a: Artist) -> String {
        var n: [String: Int] = [:]
        for t in a.tracks where !t.genre.isEmpty { n[t.genre, default: 0] += 1 }
        return n.max { $0.value < $1.value }?.key ?? ""
    }
}

/// A song on the artist page: the same row as the Tracks list, with a heart at the end.
struct SongRow: View {
    let n: Int
    let track: Track
    let playing: Bool
    let accent: Color
    var play: () -> Void
    var body: some View {
        Button(action: play) { TrackListRow(n: n, track: track, playing: playing, accent: accent) }     // the row brings its own heart and plus
            .buttonStyle(.plain)
    }
}
