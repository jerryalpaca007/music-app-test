import SwiftUI

struct GenresView: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var player: Player
    @EnvironmentObject var art: Artwork
    @State private var sel = 0
    @State private var flipped = false

    var body: some View {
        let genres = library.genres
        GeometryReader { geo in
            ZStack {
                if genres.isEmpty { Text("No genres yet").eyebrow() } else {
                    let g = genres[min(sel, genres.count - 1)]
                    ZStack {
                        ForEach(Array(genres.enumerated()), id: \.element.id) { i, gn in
                            let d = i - sel
                            if abs(d) <= 4 {
                                GenreCard(genre: gn, index: i, front: d == 0, flipped: d == 0 && flipped) {
                                        if d == 0 { withAnimation(.easeInOut(duration: 0.5)) { flipped.toggle() } }
                                        else { flipped = false; withAnimation(.spring(response: 0.6, dampingFraction: 0.85)) { sel = i } }
                                    }
                                    .scaleEffect(x: d == 0 ? 1 : 0.8, y: d == 0 ? 1 : 1 - 0.07 * CGFloat(min(abs(d), 3)), anchor: .center)
                                    .offset(x: CGFloat(d) * 175, y: 0)
                                    .zIndex(Double(10 - abs(d)))
                            }
                        }
                    }
                    .animation(.spring(response: 0.6, dampingFraction: 0.85), value: sel)
                    .offset(y: -20)
                    Text(g.name).font(.system(size: 92, weight: .heavy)).textCase(.uppercase).minimumScaleFactor(0.4).lineLimit(1)
                        .blendMode(.difference).opacity(flipped ? 0 : 1).allowsHitTesting(false).padding(.horizontal, 30).offset(y: -20)
                    VStack(spacing: 6) {
                        Text("\(g.tracks.count) tracks · \(g.artists.count) artists").font(.system(size: 11)).tracking(2).textCase(.uppercase)
                        Text(g.artists.prefix(4).joined(separator: " · ")).font(.system(size: 10)).tracking(1.6).textCase(.uppercase).foregroundStyle(Color.white.opacity(0.45)).lineLimit(1)
                    }.frame(maxHeight: .infinity, alignment: .bottom).padding(.bottom, 40)
                    HStack(spacing: 14) {
                        Button { flipped = false; withAnimation(.spring(response: 0.6, dampingFraction: 0.85)) { sel = max(0, sel - 1) } } label: { Image(systemName: "arrow.left").frame(width: 40, height: 40).overlay(Circle().stroke(Color.white.opacity(0.3))).contentShape(Circle()) }
                        Button { flipped = false; withAnimation(.spring(response: 0.6, dampingFraction: 0.85)) { sel = min(genres.count - 1, sel + 1) } } label: { Image(systemName: "arrow.right").frame(width: 40, height: 40).overlay(Circle().stroke(Color.white.opacity(0.3))).contentShape(Circle()) }
                    }.buttonStyle(.plain).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading).padding(.leading, 28).padding(.bottom, 36)
                    Text("Genres").eyebrow().frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).padding(.leading, 28).padding(.top, 26)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .clipped()
    }
}

struct GenreCard: View {
    let genre: Genre
    let index: Int
    let front: Bool
    let flipped: Bool
    let tap: () -> Void
    @EnvironmentObject var player: Player
    @EnvironmentObject var art: Artwork
    var body: some View {
        let t = genre.tracks[0]
        ZStack {
            if flipped {
                ZStack(alignment: .bottomLeading) {
                    Button(action: tap) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(genre.name).font(.system(size: 14, weight: .heavy)).textCase(.uppercase)
                            Text("Artists").eyebrow()
                            ForEach(genre.artists.prefix(9), id: \.self) { n in Text(n).font(.system(size: 12)).lineLimit(1) }
                        }
                        .padding(18).frame(width: 260, height: 360, alignment: .topLeading).background(Color(white: 0.1)).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                    Button { player.play(genre.tracks.shuffled(), at: 0) } label: {
                        Text("Play genre").font(.system(size: 10)).tracking(1.6).textCase(.uppercase).padding(.horizontal, 12).padding(.vertical, 8)
                            .overlay(Rectangle().stroke(Color.white)).contentShape(Rectangle())
                    }.buttonStyle(.plain).padding(18)
                }
                .scaleEffect(x: -1, y: 1)      // cancels the card's mirror, so the back reads normally
            } else {
                Button(action: tap) {
                    ZStack(alignment: .topLeading) {
                        Cover(id: t.albumID, path: t.path).frame(width: 260, height: 360)
                        LinearGradient(colors: [.black.opacity(0.1), .black.opacity(0.55)], startPoint: .top, endPoint: .bottom)
                        Text(String(format: "%02d", index + 1)).font(.system(size: 12, weight: .bold)).padding(14)
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
        }
        .frame(width: 260, height: 360)
        .overlay(Rectangle().stroke(Color.white.opacity(0.18)).allowsHitTesting(false))
        .brightness(front ? 0 : -0.35)
        .scaleEffect(x: flipped ? -1 : 1, y: 1)
    }
}
