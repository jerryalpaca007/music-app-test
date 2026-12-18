import SwiftUI

/// Where one card of the wheel lands on screen: the design's 3D transform chain, worked out by hand.
/// rotateY(angle) translateZ(250) on a wheel leaning rotateZ(14°), viewed level, from 1500 away.
enum Wheel {
    static let card = CGSize(width: 140, height: 190)
    static let step = 36.0                     // ten cards to a turn
    static let radius = 250.0
    static let tip = 0.0                       // looked at straight on

    static func project(_ x: Double, _ y: Double, angle: Double, scale: Double, tip degrees: Double = Wheel.tip) -> CGPoint {
        let a = angle * .pi / 180, roll = 14 * Double.pi / 180, tip = degrees * .pi / 180
        let x0 = x * scale, y0 = y * scale
        // around the wheel
        let x1 = x0 * cos(a) + radius * sin(a)
        let z1 = -x0 * sin(a) + radius * cos(a)
        // lean the wheel
        let x2 = x1 * cos(roll) - y0 * sin(roll)
        let y2 = x1 * sin(roll) + y0 * cos(roll)
        let y3 = y2 * cos(tip) - z1 * sin(tip)
        let z3 = y2 * sin(tip) + z1 * cos(tip)
        // perspective, from the point the design looks from
        let k = 1500 / (1500 - z3)
        let px = 288 + x2, py = 410 + y3
        return CGPoint(x: 236 + (px - 236) * k, y: 320 + (py - 320) * k)
    }

    /// Nearness of a card's centre, for stacking order.
    static func depth(angle: Double, tip degrees: Double = Wheel.tip) -> Double {
        let a = angle * .pi / 180, roll = 14 * Double.pi / 180, tip = degrees * .pi / 180
        let x = radius * sin(a), z = radius * cos(a)
        return x * sin(roll) * sin(tip) + z * cos(tip)
    }
}

/// Puts a card on the wheel. Animating `angle` swings it round the curve.
struct OnWheel: GeometryEffect {
    var angle: Double
    var scale: Double
    var fit: Double                            // the page's size relative to the design
    var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(angle, scale) }
        set { angle = newValue.first; scale = newValue.second }
    }

    func effectValue(size: CGSize) -> ProjectionTransform {
        let w = Double(size.width), h = Double(size.height)
        let p = [(-0.5, -0.5), (0.5, -0.5), (0.5, 0.5), (-0.5, 0.5)].map { c -> CGPoint in
            let q = Wheel.project(c.0 * w, c.1 * h, angle: angle, scale: scale)
            return CGPoint(x: q.x * fit, y: q.y * fit)
        }
        // the projective map that takes the card's rectangle onto those four corners
        let x0 = Double(p[0].x), x1 = Double(p[1].x), x2 = Double(p[2].x), x3 = Double(p[3].x)
        let y0 = Double(p[0].y), y1 = Double(p[1].y), y2 = Double(p[2].y), y3 = Double(p[3].y)
        let dx1 = x1 - x2, dx2 = x3 - x2, dx3 = x0 - x1 + x2 - x3
        let dy1 = y1 - y2, dy2 = y3 - y2, dy3 = y0 - y1 + y2 - y3
        var det = dx1 * dy2 - dx2 * dy1
        if abs(det) < 0.001 { det = 0.001 }    // a card seen exactly edge on
        let g = (dx3 * dy2 - dx2 * dy3) / det
        let k = (dx1 * dy3 - dx3 * dy1) / det
        var m = ProjectionTransform()
        m.m11 = CGFloat((x1 - x0 + g * x1) / w); m.m12 = CGFloat((y1 - y0 + g * y1) / w); m.m13 = CGFloat(g / w)
        m.m21 = CGFloat((x3 - x0 + k * x3) / h); m.m22 = CGFloat((y3 - y0 + k * y3) / h); m.m23 = CGFloat(k / h)
        m.m31 = CGFloat(x0); m.m32 = CGFloat(y0); m.m33 = 1
        return m
    }
}

struct ArtistsView: View {
    var start: Jump? = nil
    @EnvironmentObject var library: Library
    @EnvironmentObject var player: Player
    @EnvironmentObject var online: OnlineArt
    @Environment(\.isEnabled) private var enabled      // false while the full-screen player covers the page
    @State private var turn = 0.0              // in cards; counts on past the ends, so the wheel takes the short way
    @State private var grab: Double?           // where the wheel was when a drag or swipe began
    @State private var detail = false
    @State private var rested: Int?            // the artist the side panel shows: the front one once the wheel slows
    @AppStorage("artistsAsList") private var asList = false
    @State private var picked: String?         // the artist opened from the list

    var body: some View {
        let artists = library.artists
        GeometryReader { geo in
            let fit = min(geo.size.width / 1196, geo.size.height / 728)
            ZStack(alignment: .topLeading) {
                if artists.isEmpty { Text("No artists yet").eyebrow().padding(40) } else {
                    let n = artists.count
                    let at = Int(turn.rounded())       // the card nearest the front
                    let index = ((at % n) + n) % n
                    let a = artists[min(n - 1, rested ?? index)]
                    let accent = AccentStore.color(id: a.albums.first?.id ?? a.id, image: Artwork.shared.image(for: a.albums[0]))
                    let shown = asList ? artists.first { $0.id == picked } ?? a : a
                    if asList {
                        ArtistList(artists: artists) { id in picked = id; withAnimation(.easeInOut(duration: 0.3)) { detail = true } }
                            .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
                    } else {
                    RadialGradient(colors: [accent.opacity(0.25), .clear], center: UnitPoint(x: 0.28, y: 0.55), startRadius: 0, endRadius: 560)
                        .allowsHitTesting(false).animation(.easeInOut(duration: 0.8), value: a.id)
                    Text("Artists").eyebrow().padding(.leading, 28).padding(.top, 26)
                    wheel(artists, fit: fit)
                        .highPriorityGesture(drag(fit: fit))    // a click still reaches the card
                    ArtistSide(artist: a, width: max(380, geo.size.width - 606 * fit - 36), height: geo.size.height) {
                        withAnimation(.easeInOut(duration: 0.3)) { detail = true }
                    }
                    .equatable()                // left alone while the wheel moves
                    .offset(x: 606 * fit, y: 22)
                    // filling the panel takes a few frames, so it waits for a pause
                    .task(id: index) {
                        if rested != nil { try? await Task.sleep(nanoseconds: 220_000_000) }
                        if !Task.isCancelled { rested = index }
                    }
                    HStack(spacing: 14) {
                        arrow("arrow.left") { turn = turn.rounded() - 1 }.keyboardShortcut(.leftArrow, modifiers: [])
                        arrow("arrow.right") { turn = turn.rounded() + 1 }.keyboardShortcut(.rightArrow, modifiers: [])
                        Text(String(format: "%03d / %03d", index + 1, n)).eyebrow()
                    }.offset(x: 28, y: geo.size.height - 62)
                    }
                    layoutPicker.padding(.top, 20).padding(.trailing, 28).frame(width: geo.size.width, alignment: .trailing)
                    if detail { ArtistDetail(artist: shown, accent: AccentStore.color(id: shown.albums.first?.id ?? shown.id, image: Artwork.shared.image(for: shown.albums[0])),
                                             show: { id in picked = id; if let i = artists.firstIndex(where: { $0.id == id }) { turn = Double(i) } },
                                             close: { withAnimation(.easeInOut(duration: 0.3)) { detail = false } }).transition(.opacity) }
                }
            }
        }
        .clipped()
        .onAppear {
            if case .artist(let id) = start, let i = library.artists.firstIndex(where: { $0.id == id }) { turn = Double(i); picked = id; detail = true }
        }
    }

    private var layoutPicker: some View {
        HStack(spacing: 0) {
            ForEach([false, true], id: \.self) { list in
                Button { asList = list } label: {
                    Image(systemName: list ? "list.bullet" : "circle.dashed").font(.system(size: 13, weight: .semibold))
                        .frame(width: 36, height: 30)
                        .foregroundStyle(asList == list ? Color.black : Color.white)
                        .background(Rectangle().fill(asList == list ? Color.white : Color.clear))
                        .contentShape(Rectangle())
                }.buttonStyle(.plain).help(list ? "Show as a list" : "Show as a wheel")
            }
        }.overlay(Rectangle().stroke(Color.white.opacity(0.3)))
    }

    func arrow(_ name: String, _ f: @escaping () -> Void) -> some View {
        Button { withAnimation(.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.9)) { f() } } label: {
            Image(systemName: name).font(.system(size: 13)).frame(width: 44, height: 44).overlay(Circle().stroke(Color.white.opacity(0.3))).contentShape(Circle())
        }.buttonStyle(.plain)
    }

    /// Dragging or swiping sideways spins the wheel.
    func move(_ by: CGSize, perCard: Double) {
        let from = grab ?? turn
        grab = from
        turn = from - Double(by.width) / perCard
    }

    /// Lets go: the wheel settles on one card. `ahead` is how much further a flick would have carried it.
    func release(ahead: Double = 0) {
        guard grab != nil else { return }
        grab = nil
        let target = (turn + min(4, max(-4, ahead))).rounded()
        withAnimation(.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.7)) { turn = target }
    }

    func drag(fit: CGFloat) -> some Gesture {
        let perCard = 120 * Double(fit)                // points of travel for one artist
        return DragGesture(minimumDistance: 6)
            .onChanged { move($0.translation, perCard: perCard) }
            .onEnded { release(ahead: -Double($0.predictedEndTranslation.width - $0.translation.width) / perCard) }
    }

    func wheel(_ artists: [Artist], fit: CGFloat) -> some View {
        let n = artists.count
        let at = Int(turn.rounded())
        return ZStack(alignment: .topLeading) {
            // positions are numbered around the wheel without end; each keeps its artist while it turns
            ForEach((at - 4)...(at + 5), id: \.self) { slot in
                let d = Double(slot) - turn
                let artist = artists[((slot % n) + n) % n]
                let angle = d * Wheel.step
                Button {
                    if slot == at { withAnimation(.easeInOut(duration: 0.3)) { detail = true } }
                    else { withAnimation(.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.9)) { turn = Double(slot) } }
                } label: {
                    // cards on the far side show their dimmed backs
                    ArtistTile(artist: artist, front: slot == at, away: abs(slot - at) > 2)
                }
                .buttonStyle(.plain)
                .modifier(OnWheel(angle: angle, scale: 1 + 0.12 * max(0, 1 - abs(d)), fit: fit))
                .zIndex(Wheel.depth(angle: angle))
                .transition(.opacity)
            }
        }
        .frame(width: 606 * fit, alignment: .topLeading)
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .contentShape(Rectangle())                  // drag from the space around the cards too
        .background(TrackpadSwipe(active: enabled && !detail, changed: { move($0, perCard: 160 * Double(fit)) }, ended: { release() }))
    }
}

/// Beside the wheel: the front artist's genre, bio, albums and first tracks.
struct ArtistSide: View, Equatable {
    let artist: Artist
    let width: CGFloat
    let height: CGFloat
    let open: () -> Void
    @EnvironmentObject var player: Player
    @EnvironmentObject var online: OnlineArt
    nonisolated static func == (a: ArtistSide, b: ArtistSide) -> Bool {
        a.artist == b.artist && a.width == b.width && a.height == b.height
    }

    func genre(of a: Artist) -> String {
        var n: [String: Int] = [:]
        for t in a.tracks where !t.genre.isEmpty { n[t.genre, default: 0] += 1 }
        return n.max { $0.value < $1.value }?.key ?? ""
    }

    var body: some View {
        let a = artist
        let room = max(2, Int((height - 470) / 38))     // as many top tracks as fit
        return VStack(alignment: .leading, spacing: 0) {
            Button(action: open) {
                Text("View full artist →").font(.system(size: 10)).tracking(1.6).textCase(.uppercase)
                    .padding(.horizontal, 14).padding(.vertical, 8).overlay(Rectangle().stroke(Color.white.opacity(0.3))).contentShape(Rectangle())
            }.buttonStyle(.plain).padding(.bottom, 18)
            Text([genre(of: a), "\(a.albums.count) album\(a.albums.count == 1 ? "" : "s")", "\(a.tracks.count) track\(a.tracks.count == 1 ? "" : "s")"].filter { !$0.isEmpty }.joined(separator: " · ")).eyebrow()
            Text(a.name).font(.system(size: 52, weight: .heavy)).tracking(-0.5).textCase(.uppercase).lineLimit(1).minimumScaleFactor(0.4).padding(.top, 10)
            Text(online.bio(for: a.name) ?? "").font(.system(size: 14)).foregroundStyle(Color.white.opacity(0.72)).lineSpacing(4).lineLimit(3).padding(.top, 16).frame(maxWidth: 520, alignment: .leading)
            HStack { Text("Albums"); Spacer(); Text("\(a.albums.count)") }.eyebrow().padding(.top, 24).padding(.bottom, 10).overlay(alignment: .bottom) { Rectangle().fill(Color.white.opacity(0.2)).frame(height: 1) }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 16) {
                    ForEach(a.albums) { al in
                        Button { player.play(al.tracks, at: 0) } label: { VStack(alignment: .leading, spacing: 0) {
                            Cover(id: al.id, path: al.tracks.first?.path).frame(width: 112, height: 112).clipped().overlay(Rectangle().stroke(Color.white.opacity(0.18)))
                            Text(al.title).font(.system(size: 11, weight: .bold)).tracking(0.6).textCase(.uppercase).lineLimit(2).padding(.top, 8).frame(width: 112, alignment: .leading)
                            Text(al.year).font(.system(size: 10)).tracking(1.2).foregroundStyle(Theme.dim)
                        }.contentShape(Rectangle()) }.buttonStyle(.plain).help("Play \(al.title)")
                    }
                }.padding(.top, 14)
            }.frame(height: 176)
            HStack { Text("Top tracks"); Spacer(); Text("\(a.tracks.count)") }.eyebrow().padding(.top, 14).padding(.bottom, 4).overlay(alignment: .bottom) { Rectangle().fill(Color.white.opacity(0.2)).frame(height: 1) }
            ForEach(Array(a.tracks.prefix(min(5, room)).enumerated()), id: \.element.id) { i, t in
                Button { player.play(a.tracks, at: i) } label: { WheelTrackRow(n: i + 1, track: t, playing: player.current?.id == t.id) }
                    .buttonStyle(.plain)
            }
            Spacer(minLength: 0)
        }
        .frame(width: width, height: height - 22, alignment: .topLeading)
    }
}

struct WheelTrackRow: View {
    let n: Int
    let track: Track
    let playing: Bool
    @Environment(\.accent) private var accent
    var body: some View {
        HStack(spacing: 14) {
            Text(String(format: "%02d", n)).font(.system(size: 10).monospacedDigit()).foregroundStyle(Color.white.opacity(0.4)).frame(width: 22, alignment: .leading)
            Text(track.title).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
            Text(track.album).font(.system(size: 10)).foregroundStyle(Color.white.opacity(0.45)).lineLimit(1).frame(width: 150, alignment: .leading)
            Text(track.timeString).font(.system(size: 11).monospacedDigit()).foregroundStyle(Theme.dim).frame(width: 40, alignment: .trailing)
        }
        .font(.system(size: 12)).tracking(1).textCase(.uppercase)
        .foregroundStyle(playing ? accent : Color.white.opacity(0.75))
        .frame(height: 38)
        .overlay(alignment: .bottom) { Rectangle().fill(Color.white.opacity(0.1)).frame(height: 1) }
        .contentShape(Rectangle())
    }
}

struct ArtistTile: View {
    let artist: Artist
    let front: Bool
    var away = false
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
            if !away {
                LinearGradient(colors: [.clear, .black.opacity(0.65)], startPoint: .center, endPoint: .bottom)
                Text(artist.name).font(.system(size: 10, weight: .bold)).tracking(1.4).textCase(.uppercase).lineLimit(2).padding(10)
            }
        }
        .frame(width: Wheel.card.width, height: Wheel.card.height).clipped()
        .contentShape(Rectangle())
        .overlay(Rectangle().stroke(Color.white.opacity(0.18)))
        .brightness(front ? 0 : away ? -0.62 : -0.35)
    }
}
