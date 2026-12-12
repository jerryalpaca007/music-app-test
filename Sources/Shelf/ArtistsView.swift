import SwiftUI

struct ArtistsView: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var player: Player
    @EnvironmentObject var online: OnlineArt
    @State private var sel = 0
    @State private var detail = false

    var body: some View {
        let artists = library.artists
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                if artists.isEmpty { Text("No artists yet").eyebrow().padding(40) } else {
                    let a = artists[sel % artists.count]
                    let accent = AccentStore.color(id: a.albums.first?.id ?? a.id, image: Artwork.shared.image(for: a.albums[0]))
                    RadialGradient(colors: [accent.opacity(0.22), .clear], center: UnitPoint(x: 0.28, y: 0.55), startRadius: 0, endRadius: 560).allowsHitTesting(false)
                    Text("Artists").eyebrow().padding(.leading, 28).padding(.top, 26)
                    ring(artists, geo: geo)
                    side(a, geo: geo)
                    HStack(spacing: 14) {
                        arrow("arrow.left") { sel = (sel - 1 + artists.count) % artists.count }
                        arrow("arrow.right") { sel = (sel + 1) % artists.count }
                        Text(String(format: "%03d / %03d", sel + 1, artists.count)).eyebrow()
                    }.offset(x: 28, y: geo.size.height - 70)
                    if detail { ArtistDetail(artist: a, accent: accent, close: { withAnimation(.easeInOut(duration: 0.3)) { detail = false } }).transition(.opacity) }
                }
            }
        }
        .clipped()
    }

    func arrow(_ name: String, _ f: @escaping () -> Void) -> some View {
        Button(action: f) { Image(systemName: name).font(.system(size: 13)).frame(width: 40, height: 40).overlay(Circle().stroke(Color.white.opacity(0.3))) }.buttonStyle(.plain)
    }

    func ring(_ artists: [Artist], geo: GeometryProxy) -> some View {
        let step = 30.0, radius: CGFloat = 250
        return ZStack {
            ForEach(-5..<7, id: \.self) { d in
                let idx = ((sel + d) % artists.count + artists.count) % artists.count
                let a = Double(d) * step * .pi / 180
                let depth = (cos(a) + 1) / 2                  // 1 at the front, 0 at the back
                Button {
                    if d == 0 { withAnimation(.easeInOut(duration: 0.3)) { detail = true } } else { withAnimation(.spring(response: 0.6, dampingFraction: 0.85)) { sel = idx } }
                } label: { ArtistTile(artist: artists[idx], front: d == 0) }
                    .buttonStyle(.plain)
                    .scaleEffect(x: CGFloat(0.3 + 0.7 * max(0, cos(a))), y: CGFloat(0.62 + 0.38 * depth))
                    .offset(x: radius * CGFloat(sin(a)), y: CGFloat(-18 * (1 - depth)))
                    .zIndex(depth)
            }
        }
        .animation(.spring(response: 0.7, dampingFraction: 0.85), value: sel)
        .frame(width: 520, height: geo.size.height - 90)
        .offset(x: 30, y: 50)
    }

    func side(_ a: Artist, geo: GeometryProxy) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("\(a.albums.count) album\(a.albums.count == 1 ? "" : "s") · \(a.tracks.count) track\(a.tracks.count == 1 ? "" : "s")").eyebrow()
            Text(a.name).font(.system(size: 50, weight: .heavy)).tracking(-0.5).textCase(.uppercase).lineLimit(2).minimumScaleFactor(0.5).padding(.top, 10)
            Text(online.bio(for: a.name) ?? "").font(.system(size: 13)).foregroundStyle(Color.white.opacity(0.72)).lineSpacing(3).lineLimit(4).padding(.top, 14).frame(maxWidth: 500, alignment: .leading)
            HStack { Text("Albums"); Spacer(); Text("\(a.albums.count)") }.eyebrow().padding(.top, 24).padding(.bottom, 8).overlay(alignment: .bottom) { Rectangle().fill(Color.white.opacity(0.2)).frame(height: 1) }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 14) {
                    ForEach(a.albums.prefix(8)) { al in
                        Button { player.play(al.tracks, at: 0) } label: { VStack(alignment: .leading, spacing: 6) {
                            Cover(id: al.id, path: al.tracks.first?.path).frame(width: 104, height: 104).clipped()
                            Text(al.title).font(.system(size: 10, weight: .bold)).tracking(0.6).textCase(.uppercase).lineLimit(2).frame(width: 104, alignment: .leading)
                            Text(al.year).font(.system(size: 10)).foregroundStyle(Theme.dim)
                        }.contentShape(Rectangle()) }.buttonStyle(.plain).help("Play \(al.title)")
                    }
                }.padding(.top, 12)
            }.frame(height: 170)
            HStack { Text("Top tracks"); Spacer(); Text("\(a.tracks.count)") }.eyebrow().padding(.top, 10).padding(.bottom, 4).overlay(alignment: .bottom) { Rectangle().fill(Color.white.opacity(0.2)).frame(height: 1) }
            ForEach(Array(a.tracks.prefix(5).enumerated()), id: \.element.id) { i, t in
                Button { player.play(a.tracks, at: i) } label: { TrackRow(index: i + 1, track: t, playing: player.current?.id == t.id).frame(height: 38).contentShape(Rectangle()) }
                    .buttonStyle(.plain)
            }
            Spacer(minLength: 0)
        }
        .padding(.trailing, 40)
        .frame(width: max(420, geo.size.width - 600), height: geo.size.height - 70, alignment: .topLeading)
        .offset(x: 590, y: 58)
    }
}

struct ArtistTile: View {
    let artist: Artist
    let front: Bool
    @EnvironmentObject var online: OnlineArt
    var body: some View {
        let _ = online.tick
        ZStack(alignment: .bottomLeading) {
            if let img = online.image(for: artist.name) {
                // overlaid so a wide photo can't widen the card and push the name off its edge
                Color.clear.overlay { Image(nsImage: img).resizable().scaledToFill() }.clipped().allowsHitTesting(false)
            } else {
                Cover(id: artist.albums[0].id, path: artist.albums[0].tracks.first?.path)
            }
            LinearGradient(colors: [.clear, .black.opacity(0.65)], startPoint: .center, endPoint: .bottom)
            Text(artist.name).font(.system(size: 10, weight: .bold)).tracking(1.4).textCase(.uppercase).lineLimit(2).padding(10)
        }
        .frame(width: 150, height: 200).clipped()
        .contentShape(Rectangle())
        .overlay(Rectangle().stroke(Color.white.opacity(0.18)))
        .brightness(front ? 0 : -0.4)
        .scaleEffect(front ? 1.12 : 1)
    }
}

struct ArtistDetail: View {
    let artist: Artist
    let accent: Color
    var close: () -> Void
    @EnvironmentObject var player: Player
    @EnvironmentObject var online: OnlineArt
    var body: some View {
        let _ = online.tick
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                Theme.bg
                RadialGradient(colors: [accent.opacity(0.3), .clear], center: UnitPoint(x: 0.78, y: 0.3), startRadius: 0, endRadius: 520)
                HStack(spacing: 14) {
                    Button(action: close) { HStack(spacing: 14) { Image(systemName: "arrow.left").font(.system(size: 16)); Text("Artists").foregroundStyle(Theme.dim) }.frame(height: 30).contentShape(Rectangle()) }.buttonStyle(.plain)
                    ; Text("›").foregroundStyle(Theme.dim); Text(artist.name)
                }.font(.system(size: 12)).padding(.leading, 40).padding(.top, 36)
                VStack(alignment: .leading, spacing: 0) {
                    Text("Artist").font(.system(size: 12)).tracking(1.5).textCase(.uppercase)
                    Text(artist.name).font(.system(size: 64, weight: .heavy)).tracking(-2).lineLimit(2).minimumScaleFactor(0.5).padding(.top, 8)
                    Text(online.bio(for: artist.name) ?? "").font(.system(size: 13)).foregroundStyle(Color.white.opacity(0.62)).lineSpacing(3).lineLimit(4).padding(.top, 14).frame(maxWidth: 440, alignment: .leading)
                    Text("\(artist.albums.count) album\(artist.albums.count == 1 ? "" : "s") · \(artist.tracks.count) song\(artist.tracks.count == 1 ? "" : "s") · \(Int(artist.tracks.reduce(0) { $0 + $1.duration } / 60)) min").font(.system(size: 12)).padding(.top, 12)
                    HStack(spacing: 22) {
                        Button { player.play(artist.tracks, at: 0, shuffled: false) } label: {
                            Image(systemName: "play.fill").font(.system(size: 16)).frame(width: 52, height: 52).background(Circle().fill(accent))
                        }.buttonStyle(.plain)
                        Button { player.play(artist.tracks.shuffled(), at: 0) } label: { Image(systemName: "shuffle").font(.system(size: 18)).frame(width: 40, height: 40).contentShape(Rectangle()) }.buttonStyle(.plain)
                    }.padding(.top, 22)
                }.frame(width: 560, alignment: .leading).offset(x: 60, y: 100)
                // arch portrait
                ZStack {
                    if let img = online.image(for: artist.name) { Image(nsImage: img).resizable().scaledToFill() }
                    else { Cover(id: artist.albums[0].id, path: artist.albums[0].tracks.first?.path) }
                    LinearGradient(colors: [.clear, Theme.bg], startPoint: .init(x: 0.5, y: 0.55), endPoint: .bottom)
                }
                .frame(width: 330, height: 400).clipShape(UnevenRoundedRectangle(topLeadingRadius: 165, topTrailingRadius: 165))
                .allowsHitTesting(false)
                .offset(x: geo.size.width - 420, y: 40)
                // table
                VStack(spacing: 0) {
                    HStack { Text("#").frame(width: 30, alignment: .leading); Text("Title").frame(maxWidth: .infinity, alignment: .leading); Text("Album").frame(width: 220, alignment: .leading); Text("Time").frame(width: 60, alignment: .trailing) }
                        .font(.system(size: 10)).tracking(1.4).textCase(.uppercase).foregroundStyle(Color.white.opacity(0.7)).frame(height: 38)
                        .overlay(alignment: .bottom) { Rectangle().fill(Color.white.opacity(0.2)).frame(height: 1) }
                    BarScroll(inset: 16) {
                        VStack(spacing: 0) {
                            ForEach(Array(artist.tracks.enumerated()), id: \.element.id) { i, t in
                                Button { player.play(artist.tracks, at: i) } label: { HStack(spacing: 14) {
                                    Text(String(format: "%02d", i + 1)).font(.system(size: 10, design: .monospaced)).foregroundStyle(Theme.dim).frame(width: 30, alignment: .leading)
                                    Cover(id: t.albumID, path: t.path).frame(width: 38, height: 38).clipped()
                                    VStack(alignment: .leading, spacing: 3) { Text(t.title).font(.system(size: 13)).lineLimit(1); Text(artist.name).font(.system(size: 11)).foregroundStyle(Theme.dim) }
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                    Text(t.album).font(.system(size: 12)).foregroundStyle(Theme.dim).lineLimit(1).frame(width: 220, alignment: .leading)
                                    Text(t.timeString).font(.system(size: 12, design: .monospaced)).foregroundStyle(Theme.dim).frame(width: 60, alignment: .trailing)
                                }
                                .frame(height: 52).contentShape(Rectangle())
                                .overlay(alignment: .bottom) { Rectangle().fill(Color.white.opacity(0.07)).frame(height: 1) } }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .padding(.horizontal, 50).frame(width: geo.size.width, height: max(120, geo.size.height - 500))
                .offset(y: 490)
            }
        }
    }
}
