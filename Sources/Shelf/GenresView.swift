import SwiftUI

/// The symbol for a genre tag, whatever language the tag came in.
func genreIcon(_ name: String) -> String {
    let n = name.lowercased()
    let table: [([String], String)] = [
        (["game"], "gamecontroller.fill"),
        (["soundtrack", "bandes originales", "film"], "film.fill"),
        (["hip", "rap"], "music.mic"),
        (["j-pop", "k-pop"], "sun.max.fill"),
        (["pop"], "star.fill"),
        (["alternat", "indie", "indé"], "guitars.fill"),
        (["r&b", "rnb"], "heart.fill"),
        (["soul"], "flame.fill"),
        (["techno"], "dial.medium.fill"),
        (["house"], "hifispeaker.fill"),
        (["dance"], "figure.dance"),
        (["electro", "électro"], "waveform.path"),
        (["metal", "hard rock"], "hammer.fill"),
        (["rock"], "bolt.fill"),
        (["jazz", "blues"], "music.quarternote.3"),
        (["classi"], "pianokeys"),
        (["folk", "country"], "leaf.fill"),
        (["afro", "latin", "world"], "globe.europe.africa.fill"),
        (["reggae"], "beach.umbrella.fill"),
    ]
    return table.first { keys, _ in keys.contains { n.contains($0) } }?.1 ?? "music.note"
}

/// One colour per genre name, shared by its artwork and its buttons.
func genreHue(_ name: String) -> Double { Double((UInt64(stableKey(name), radix: 16) ?? 0) % 1000) / 1000 }

/// Artwork made from the genre's name: a two-tone field with a few scattered shapes, after Petrichor.
struct GenreArt: View {
    let name: String

    var body: some View {
        Canvas { ctx, size in
            var seed = UInt64(stableKey(name), radix: 16) ?? 1
            func roll() -> Double {          // same name, same picture
                seed ^= seed << 13; seed ^= seed >> 7; seed ^= seed << 17
                return Double(seed % 1000) / 1000
            }
            let hue = genreHue(name)
            let next = (hue + 0.09).truncatingRemainder(dividingBy: 1)
            let all = CGRect(origin: .zero, size: size)
            ctx.fill(Path(all), with: .linearGradient(
                Gradient(colors: [Color(hue: hue, saturation: 0.55, brightness: 0.55), Color(hue: next, saturation: 0.65, brightness: 0.26)]),
                startPoint: .zero, endPoint: CGPoint(x: size.width, y: size.height)))
            let unit = min(size.width, size.height)
            for i in 0..<(4 + Int(size.width / max(1, size.height) * 2)) {
                let d = unit * (0.4 + roll() * 0.55)
                let box = CGRect(x: roll() * size.width - d / 2, y: roll() * size.height - d / 2, width: d, height: d)
                let shade = Color(hue: i % 2 == 0 ? next : hue, saturation: 0.45, brightness: 0.85).opacity(0.12 + roll() * 0.12)
                switch Int(roll() * 3) {
                case 0: ctx.fill(Path(ellipseIn: box), with: .color(shade))
                case 1: ctx.fill(Path(roundedRect: box, cornerRadius: d * 0.12), with: .color(shade))
                default:
                    var diamond = Path()
                    diamond.move(to: CGPoint(x: box.midX, y: box.minY)); diamond.addLine(to: CGPoint(x: box.maxX, y: box.midY))
                    diamond.addLine(to: CGPoint(x: box.midX, y: box.maxY)); diamond.addLine(to: CGPoint(x: box.minX, y: box.midY))
                    diamond.closeSubpath()
                    ctx.fill(diamond, with: .color(shade))
                }
            }
        }
        .clipped()
    }
}

struct GenresView: View {
    var start: Jump? = nil
    @EnvironmentObject var library: Library
    @EnvironmentObject var player: Player
    @EnvironmentObject var art: Artwork
    @Environment(\.isEnabled) private var enabled      // false while the full-screen player covers the page
    @State private var sel = 0
    @State private var flipped = false
    @State private var opened: String?       // the genre shown in full
    @State private var slide: CGFloat = 0    // how far the row sits from the chosen card while moving
    @State private var from: Int?            // the card that was chosen when a drag or swipe began

    var body: some View {
        let genres = library.genres
        GeometryReader { geo in
            // as tall as the page allows, unless the window is too narrow for a card that wide
            let height = max(320, min(geo.size.height - 170, geo.size.width * 0.5 / 0.68))
            let card = CGSize(width: (height * 0.68).rounded(), height: height)
            let step = card.width * 0.9
            ZStack {
                if genres.isEmpty { Text("No genres yet").eyebrow() }
                else if let g = genres.first(where: { $0.id == opened }) {
                    GenreDetail(genre: g) { withAnimation(.easeInOut(duration: 0.3)) { opened = nil; flipped = false } }
                        .transition(.opacity)
                } else {
                    let chosen = min(sel, genres.count - 1)
                    let g = genres[chosen]
                    ZStack {
                        ForEach(Array(genres.enumerated()), id: \.element.id) { i, gn in
                            let d = i - chosen
                            let near = CGFloat(d) + slide / step     // place in the row
                            if abs(d) <= 5 {
                                GenreCard(genre: gn, index: i, size: card, front: d == 0, flipped: d == 0 && flipped) {
                                        // A side card only comes to the front. The front one turns over, then opens.
                                        if d != 0 { flipped = false; withAnimation(.spring(response: 0.6, dampingFraction: 0.85)) { sel = i } }
                                        else if !flipped { withAnimation(.easeInOut(duration: 0.55)) { flipped = true } }
                                        else { withAnimation(.easeInOut(duration: 0.3)) { opened = gn.id } }
                                    }
                                    .scaleEffect(x: 1 - 0.2 * min(1, abs(near)), y: 1 - 0.07 * min(abs(near), 3), anchor: .center)
                                    .offset(x: near * step, y: 0)
                                    .zIndex(Double(10 - abs(near)))
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .offset(y: -20)
                    .highPriorityGesture(drag(step: step, count: genres.count))
                    .background(TrackpadSwipe(active: enabled, stuck: { (sel == genres.count - 1 && slide < 0) || (sel == 0 && slide > 0) }, changed: { move($0.width, step: step, count: genres.count) }, ended: { release(step: step, count: genres.count) }))
                    // the big name lies right over the centred icon, so the two invert each other where they cross
                    VStack(spacing: -height * 0.03) {
                        Text(g.name)
                        Text(String(format: "%02d", chosen + 1))
                    }
                    .font(.system(size: height * 0.17, weight: .heavy)).textCase(.uppercase).lineLimit(1).minimumScaleFactor(0.4)
                    .foregroundStyle(.white).padding(.horizontal, 30).offset(y: -20)
                    .blendMode(.difference)
                    .opacity(flipped ? 0 : 1)                  // the card's back has its own text
                    .allowsHitTesting(false)
                    VStack(spacing: 6) {
                        Text("\(g.artists.count) artist\(g.artists.count == 1 ? "" : "s")").font(.system(size: 11)).tracking(2).textCase(.uppercase)
                        Text(g.artists.prefix(4).joined(separator: " · ")).font(.system(size: 10)).tracking(1.6).textCase(.uppercase).foregroundStyle(Color.white.opacity(0.45)).lineLimit(1)
                    }.frame(maxHeight: .infinity, alignment: .bottom).padding(.bottom, 40)
                    HStack(spacing: 14) {
                        Button { go(by: -1, count: genres.count) } label: { Image(systemName: "arrow.left").frame(width: 40, height: 40).overlay(Circle().stroke(Color.white.opacity(0.3))).contentShape(Circle()) }
                        Button { go(by: 1, count: genres.count) } label: { Image(systemName: "arrow.right").frame(width: 40, height: 40).overlay(Circle().stroke(Color.white.opacity(0.3))).contentShape(Circle()) }
                    }.buttonStyle(.plain).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading).padding(.leading, 28).padding(.bottom, 36)
                    Text("Genres").eyebrow().frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).padding(.leading, 28).padding(.top, 26)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .clipped()
        .onAppear {
            if case .genre(let id) = start, let i = library.genres.firstIndex(where: { $0.id == id }) { sel = i; opened = id }
        }
    }

    func go(by n: Int, count: Int) {
        flipped = false
        withAnimation(.spring(response: 0.6, dampingFraction: 0.85)) { sel = min(count - 1, max(0, sel + n)) }
    }

    /// Follows a drag or swipe: the chosen card changes as cards pass the middle.
    func move(_ travel: CGFloat, step: CGFloat, count: Int) {
        let start = from ?? sel
        from = start
        flipped = false
        let at = min(CGFloat(count - 1) + 0.3, max(-0.3, CGFloat(start) - travel / step))
        sel = min(count - 1, max(0, Int(at.rounded())))
        slide = (CGFloat(sel) - at) * step
    }

    /// Lets go: the row settles on a card. `ahead` is how many further a flick would have carried it.
    func release(step: CGFloat, count: Int, ahead: CGFloat = 0) {
        guard from != nil else { return }
        from = nil
        let extra = Int((ahead - slide / step).rounded())
        withAnimation(.spring(response: 0.6, dampingFraction: 0.85)) {
            sel = min(count - 1, max(0, sel + min(4, max(-4, extra))))
            slide = 0
        }
    }

    func drag(step: CGFloat, count: Int) -> some Gesture {
        DragGesture(minimumDistance: 6)
            .onChanged { move($0.translation.width, step: step, count: count) }
            .onEnded { release(step: step, count: count, ahead: -($0.predictedEndTranslation.width - $0.translation.width) / step) }
    }
}

/// A card that really turns over: the front shows until it is edge on, then the back.
struct Flip<Front: View, Back: View>: View, Animatable {
    var angle: Double
    let front: Front
    let back: Back
    var animatableData: Double { get { angle } set { angle = newValue } }
    var body: some View {
        ZStack {
            if angle < 90 { front }
            else { back.rotation3DEffect(.degrees(180), axis: (x: 0, y: 1, z: 0)) }
        }
        .rotation3DEffect(.degrees(angle), axis: (x: 0, y: 1, z: 0), perspective: 0.4)
    }
}

struct GenreCard: View {
    let genre: Genre
    let index: Int
    let size: CGSize
    let front: Bool
    let flipped: Bool
    let tap: () -> Void
    @EnvironmentObject var player: Player
    var body: some View {
        Flip(angle: flipped ? 180 : 0, front: face, back: reverse)
            .frame(width: size.width, height: size.height)
            .brightness(front ? 0 : -0.35)
    }

    /// The icon sits in the middle of every card, chosen or not.
    var face: some View {
        Button(action: tap) {
            ZStack(alignment: .topLeading) {
                GenreArt(name: genre.name)
                LinearGradient(colors: [.clear, .black.opacity(0.7)], startPoint: .center, endPoint: .bottom)
                Text(String(format: "%02d", index + 1)).font(.system(size: 13, weight: .bold)).padding(18)
                Image(systemName: genreIcon(genre.name)).font(.system(size: size.height * 0.17))
                    .shadow(color: .black.opacity(0.35), radius: 14, y: 8)
                    .position(x: size.width / 2, y: size.height / 2)
                VStack(alignment: .leading, spacing: 6) {
                    if !front { Text(genre.name).font(.system(size: 26, weight: .heavy)).textCase(.uppercase).lineLimit(2).minimumScaleFactor(0.6) }
                    Text("\(genre.tracks.count) track\(genre.tracks.count == 1 ? "" : "s")").font(.system(size: 11)).tracking(1.6).textCase(.uppercase).opacity(0.75)
                }
                .multilineTextAlignment(.leading)
                .padding(22).frame(width: size.width, height: size.height, alignment: .bottomLeading)
            }
            .frame(width: size.width, height: size.height).contentShape(Rectangle())
            .overlay(Rectangle().stroke(Color.white.opacity(0.18)))
        }.buttonStyle(.plain)
    }

    var reverse: some View {
        ZStack(alignment: .bottomLeading) {
            Button(action: tap) {
                VStack(alignment: .leading, spacing: 9) {
                    Image(systemName: genreIcon(genre.name)).font(.system(size: 32))
                    Text(genre.name).font(.system(size: 18, weight: .heavy)).textCase(.uppercase)
                    Text("Click again for all tracks").eyebrow()
                    ForEach(genre.artists.prefix(size.height > 480 ? 10 : 7), id: \.self) { n in Text(n).font(.system(size: 13)).lineLimit(1) }
                }
                .padding(24).frame(width: size.width, height: size.height, alignment: .topLeading).background(Color(white: 0.1)).contentShape(Rectangle())
            }.buttonStyle(.plain)
            Button { player.play(genre.tracks.shuffled(), at: 0) } label: {
                Text("Play genre").font(.system(size: 10)).tracking(1.6).textCase(.uppercase).padding(.horizontal, 12).padding(.vertical, 8)
                    .overlay(Rectangle().stroke(Color.white)).contentShape(Rectangle())
            }.buttonStyle(.plain).padding(24)
        }
        .overlay(Rectangle().stroke(Color.white.opacity(0.18)).allowsHitTesting(false))
    }
}

/// Everything in one genre, under its banner.
struct GenreDetail: View {
    let genre: Genre
    let close: () -> Void
    @EnvironmentObject var player: Player

    var body: some View {
        let accent = Color(hue: genreHue(genre.name), saturation: 0.6, brightness: 0.72)
        ZStack(alignment: .topLeading) {
            BarScroll {
                LazyVStack(spacing: 0) {
                    banner(accent: accent)
                    ForEach(Array(genre.tracks.enumerated()), id: \.element.id) { i, t in
                        Button { player.play(genre.tracks, at: i) } label: {
                            TrackListRow(n: i + 1, track: t, playing: player.current?.id == t.id, accent: accent)
                        }
                        .buttonStyle(.plain).padding(.horizontal, 32)
                    }
                }
                .padding(.bottom, 30)
            }
            Button(action: close) {
                Text("← Genres").eyebrow().foregroundStyle(.white).padding(.horizontal, 14).padding(.vertical, 9)
                    .background(Capsule().fill(Color.black.opacity(0.65))).contentShape(Capsule())
            }
            .buttonStyle(.plain).keyboardShortcut(.cancelAction).padding(.leading, 24).padding(.top, 20)
        }
    }

    func banner(accent: Color) -> some View {
        ZStack(alignment: .bottomLeading) {
            GenreArt(name: genre.name)
            Image(systemName: genreIcon(genre.name)).font(.system(size: 170)).opacity(0.22)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing).padding(.trailing, 60)
            LinearGradient(colors: [.clear, Theme.bg.opacity(0.45), Theme.bg], startPoint: .top, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) { Image(systemName: genreIcon(genre.name)).font(.system(size: 16)); Text("Genre") }.eyebrow()
                Text(genre.name).font(.system(size: 64, weight: .heavy)).textCase(.uppercase).lineLimit(1).minimumScaleFactor(0.4)
                Text("\(genre.tracks.count) track\(genre.tracks.count == 1 ? "" : "s") · \(genre.artists.count) artist\(genre.artists.count == 1 ? "" : "s")").eyebrow()
                HStack(spacing: 12) {
                    Button { player.play(genre.tracks, at: 0, shuffled: false) } label: { pill("play.fill", "Play", fill: accent) }
                    Button { player.play(genre.tracks.shuffled(), at: 0) } label: { pill("shuffle", "Shuffle", fill: .white.opacity(0.14)) }
                }
                .buttonStyle(.plain).padding(.top, 6)
            }
            .padding(.horizontal, 32).padding(.bottom, 18)
        }
        .frame(height: 320).clipped()
    }

    func pill(_ icon: String, _ title: String, fill: Color) -> some View {
        HStack(spacing: 8) { Image(systemName: icon); Text(title) }
            .font(.system(size: 11, weight: .bold)).tracking(1.6).textCase(.uppercase).foregroundStyle(.white)
            .padding(.horizontal, 22).padding(.vertical, 11).background(Capsule().fill(fill)).contentShape(Capsule())
    }
}
