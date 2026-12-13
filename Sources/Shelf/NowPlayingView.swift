import SwiftUI
import CoreImage

struct NowPlayingView: View {
    var close: () -> Void
    @EnvironmentObject var player: Player
    @EnvironmentObject var art: Artwork
    @StateObject private var lyrics = Lyrics()
    @State private var tab = 0   // 0 lyrics, 1 queue

    var body: some View {
        let t = player.current
        let accent: Color = t.map { AccentStore.color(id: $0.albumID, image: art.image(for: $0)) } ?? Theme.idle
        ZStack {
            Theme.bg
            Color.clear.overlay { if let t { MotionBackdrop(track: t) } }.clipped()
            GeometryReader { geo in
                ZStack(alignment: .topLeading) {
                    RoundedRectangle(cornerRadius: 16).stroke(Color.white.opacity(0.35), lineWidth: 1)
                    // left: animated cover
                    ZStack(alignment: .bottomLeading) {
                        if let t { AnimatedCover(track: t, playing: player.isPlaying) }
                        Text("#\(player.index + 1)").font(.custom("Snell Roundhand", size: 54)).rotationEffect(.degrees(-6)).padding(.leading, 40).padding(.top, 30)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    }
                    .frame(width: (geo.size.width - 56) * 0.46, height: geo.size.height - 56)
                    // right
                    VStack(alignment: .leading, spacing: 0) {
                        HStack {
                            Text("Now playing").eyebrow()
                            Spacer()
                            Button(action: close) { Image(systemName: "xmark").font(.system(size: 14)).frame(width: 38, height: 38).overlay(Circle().stroke(Color.white.opacity(0.4))).contentShape(Circle()) }.buttonStyle(.plain).keyboardShortcut(.cancelAction)
                        }
                        Text(t?.title ?? "Nothing playing").font(.system(size: 44, weight: .heavy)).tracking(-0.5).textCase(.uppercase).lineLimit(2).minimumScaleFactor(0.5).padding(.top, 8)
                        HStack(spacing: 8) {
                            Text(t.map { "\($0.artist) · \($0.album)" } ?? "")
                            if let t { Text(t.formatLabel).foregroundStyle(accent) }
                        }.font(.system(size: 12)).tracking(1.6).textCase(.uppercase).foregroundStyle(Color.white.opacity(0.65)).padding(.top, 10)
                        HStack(spacing: 22) {
                            tabButton("Lyrics", 0); tabButton("Up next", 1)
                        }.padding(.top, 22).padding(.bottom, 8)
                        Rectangle().fill(Color.white.opacity(0.2)).frame(height: 1)
                        Group {
                            if tab == 0 { LyricsPane(lyrics: lyrics, accent: accent) } else { QueuePane(accent: accent) }
                        }.frame(maxHeight: .infinity)
                        Rectangle().fill(Color.white.opacity(0.2)).frame(height: 1)
                        controls(accent)
                    }
                    .padding(.horizontal, 40).padding(.vertical, 30)
                    .frame(width: (geo.size.width - 56) * 0.54, height: geo.size.height - 56)
                    .offset(x: (geo.size.width - 56) * 0.46)
                }
                .frame(width: geo.size.width - 56, height: geo.size.height - 56)
                .clipShape(RoundedRectangle(cornerRadius: 16))
                .offset(x: 28, y: 28)
            }
        }
        .onAppear { if let t { lyrics.load(for: t) } }
        .onChange(of: player.current?.id) { _ in if let t = player.current { lyrics.load(for: t) } }
    }

    func tabButton(_ s: String, _ i: Int) -> some View {
        Button { tab = i } label: {
            Text(s).font(.system(size: 11, weight: tab == i ? .bold : .medium)).tracking(2).textCase(.uppercase)
                .foregroundStyle(tab == i ? Color.white : Theme.dim).padding(.bottom, 4)
                .overlay(alignment: .bottom) { if tab == i { Rectangle().fill(playingAccent(player.current, art)).frame(height: 2) } }
        }.buttonStyle(.plain)
    }

    func controls(_ accent: Color) -> some View {
        VStack(spacing: 14) {
            PlayerTimeline(accent: accent)
            HStack(spacing: 32) {
                Button { player.previous() } label: { Image(systemName: "backward.fill").font(.system(size: 20)) }
                Button { player.toggle() } label: {
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill").font(.system(size: 18)).foregroundStyle(.black).frame(width: 52, height: 52).background(Circle().fill(.white))
                }
                Button { player.next() } label: { Image(systemName: "forward.fill").font(.system(size: 20)) }
            }.buttonStyle(.plain)
            if player.current != nil {
                Text("\(player.current!.formatLabel) kHz → \(player.outputLabel)".replacingOccurrences(of: " kHz → Output", with: " → Output")).font(.system(size: 10, design: .monospaced)).foregroundStyle(Theme.dim)
            }
        }.padding(.top, 14)
    }
}

/// Soft colour field taken from the cover. Blurred once per album and then just displayed,
/// because blurring a full window on every frame is what made this screen lag.
struct MotionBackdrop: View {
    let track: Track
    @EnvironmentObject var art: Artwork
    var body: some View {
        let _ = art.tick
        Color.clear.overlay {
            if let img = Backdrop.image(id: track.albumID, source: art.image(for: track)) {
                Image(nsImage: img).resizable().interpolation(.high).scaledToFill().opacity(0.55)
            }
        }
        .clipped().allowsHitTesting(false)
        .overlay(Color.black.opacity(0.4))
    }
}

@MainActor
enum Backdrop {
    private static let cache = NSCache<NSString, NSImage>()
    private static let context = CIContext()
    static func image(id: String, source: NSImage?) -> NSImage? {
        if let hit = cache.object(forKey: id as NSString) { return hit }
        guard let cg = source?.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let small = CIImage(cgImage: cg).transformed(by: CGAffineTransform(scaleX: 96 / CGFloat(cg.width), y: 96 / CGFloat(cg.height)))
        let soft = small.clampedToExtent()
            .applyingGaussianBlur(sigma: 9)
            .applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 1.4])
        guard let out = context.createCGImage(soft, from: CGRect(x: 0, y: 0, width: 96, height: 96)) else { return nil }
        let img = NSImage(cgImage: out, size: NSSize(width: 96, height: 96))
        cache.setObject(img, forKey: id as NSString)
        return img
    }
}

/// Cover that breathes slowly while music plays — a light stand-in for motion artwork.
struct AnimatedCover: View {
    let track: Track
    let playing: Bool
    @AppStorage("animateArt") private var animate = true
    @State private var zoomed = false
    var body: some View {
        Cover(id: track.albumID, path: track.path)
            .scaleEffect(zoomed ? 1.08 : 1)
            .animation(zoomed ? .easeInOut(duration: 9).repeatForever(autoreverses: true) : .easeOut(duration: 0.6), value: zoomed)
            .clipped()
            .overlay(LinearGradient(colors: [.clear, .black.opacity(0.45)], startPoint: .center, endPoint: .bottom))
            .overlay(Rectangle().stroke(Color.white.opacity(0.3), lineWidth: 1))
            .padding(20)
            .allowsHitTesting(false)
            .onAppear { zoomed = playing && animate }
            .onChange(of: playing) { zoomed = $0 && animate }
            .onChange(of: animate) { zoomed = playing && $0 }
    }
}

struct PlayerTimeline: View {
    let accent: Color
    @EnvironmentObject var player: Player
    @EnvironmentObject var clock: PlaybackClock
    var body: some View {
        HStack(spacing: 12) {
            Text(Track.fmt(clock.position)).frame(width: 40, alignment: .leading)
            Scrubber(value: player.progress, height: 4, tint: accent) { player.seek(to: $0 * player.duration) }
            Text(Track.fmt(player.duration)).frame(width: 40, alignment: .trailing)
        }.font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.dim)
    }
}

struct LyricsPane: View {
    @ObservedObject var lyrics: Lyrics
    let accent: Color
    @EnvironmentObject var player: Player
    @EnvironmentObject var clock: PlaybackClock

    func currentIndex() -> Int {
        var idx = -1
        for (i, l) in lyrics.lines.enumerated() where l.time <= clock.position + 0.15 { idx = i }
        return idx
    }

    var body: some View {
        if !lyrics.lines.isEmpty {
            let cur = currentIndex()
            ScrollViewReader { proxy in
                ScrollView(showsIndicators: false) {
                    LazyVStack(alignment: .leading, spacing: 18) {
                        Spacer().frame(height: 60)
                        ForEach(Array(lyrics.lines.enumerated()), id: \.offset) { i, l in
                            Button { player.seek(to: l.time) } label: {
                                LyricRow(line: l, next: i + 1 < lyrics.lines.count ? lyrics.lines[i + 1].time : player.duration,
                                         state: i == cur ? 0 : (i < cur ? 1 : 2), distance: abs(i - cur), position: clock.position, accent: accent)
                                    .contentShape(Rectangle())
                            }.buttonStyle(.plain).id(i)
                        }
                        Spacer().frame(height: 200)
                    }
                }
                .onChange(of: cur) { c in if c >= 0 { withAnimation(.easeInOut(duration: 0.6)) { proxy.scrollTo(c, anchor: .init(x: 0.5, y: 0.35)) } } }
            }
        } else if let p = lyrics.plain, !p.isEmpty {
            ScrollView(showsIndicators: false) { Text(p).font(.system(size: 16)).lineSpacing(6).frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 20) }
        } else {
            Text(lyrics.loading ? "Looking for lyrics…" : "No lyrics found").eyebrow().frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

struct LyricRow: View {
    let line: LyricLine
    let next: Double
    let state: Int         // 0 current, 1 past, 2 upcoming
    let distance: Int
    let position: Double
    let accent: Color
    var body: some View {
        let text = line.text.isEmpty ? "♪" : line.text
        let frac = state == 0 ? min(1, max(0, (position - line.time) / max(0.2, next - line.time))) : (state == 1 ? 1 : 0)
        Text(text).font(.system(size: 26, weight: .bold)).foregroundStyle(Color.white.opacity(0.32))
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .leading) {
                Text(text).font(.system(size: 26, weight: .bold)).foregroundStyle(.white).frame(maxWidth: .infinity, alignment: .leading)
                    .mask(alignment: .leading) { GeometryReader { g in Rectangle().frame(width: g.size.width * frac) } }
                    .opacity(state == 0 ? 1 : 0)
            }
            .scaleEffect(state == 0 ? 1.0 : 0.94, anchor: .leading)
            .opacity(state == 0 ? 1 : max(0.35, 1 - Double(distance) * 0.18))
            .animation(.easeOut(duration: 0.35), value: state)
    }
}

struct QueuePane: View {
    let accent: Color
    @EnvironmentObject var player: Player
    var body: some View {
        ScrollView(showsIndicators: false) {
            LazyVStack(spacing: 0) {
                ForEach(Array(player.queue.enumerated()), id: \.element.id) { i, t in
                    Button { player.play(player.queue, at: i, shuffled: false) } label: { TrackRow(index: i + 1, track: t, playing: i == player.index) }.buttonStyle(.plain)
                }
            }
        }
    }
}
