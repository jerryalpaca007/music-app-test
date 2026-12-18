import SwiftUI
import CoreImage

/// The full player: the cover as large as the window allows, with a column beside it for the
/// controls in one row, and lyrics or the queue above them when asked for.
struct NowPlayingView: View {
    var close: () -> Void
    @EnvironmentObject var player: Player
    @EnvironmentObject var art: Artwork
    @StateObject private var lyrics = Lyrics()
    @State private var panel: Int?          // beside the cover: nothing, lyrics or the queue
    @AppStorage(LyricsSource.key) private var source = LyricsSource.auto.rawValue

    var body: some View {
        let t = player.current
        let accent: Color = t.map { AccentStore.color(id: $0.albumID, image: art.image(for: $0)) } ?? Theme.idle
        ZStack {
            Theme.bg
            Color.clear.overlay { if let t { MotionBackdrop(track: t) } }.clipped()
            layout(accent)
        }
        .onAppear { if let t { lyrics.load(for: t) } }
        .onChange(of: player.current?.id) { _ in if let t = player.current { lyrics.load(for: t) } }
        .onChange(of: source) { _ in if let t = player.current { lyrics.load(for: t) } }
    }

    private func layout(_ accent: Color) -> some View {
        let t = player.current
        return GeometryReader { geo in
            let side = max(200, min(geo.size.height - 56, geo.size.width - 56 - 396))
            HStack(spacing: 32) {
                Group {
                    if let t {
                        Cover(id: t.albumID, path: t.path, large: true).overlay { MotionCover(track: t) }
                    } else { Color.white.opacity(0.06) }
                }
                .frame(width: side, height: side)
                .overlay(alignment: .topLeading) {          // its place in the queue
                    if t != nil {
                        Text("#\(player.index + 1)").font(.custom("Snell Roundhand", size: 54)).rotationEffect(.degrees(-6))
                            .shadow(color: .black.opacity(0.7), radius: 6)    // readable on a pale cover
                            .padding(.leading, 30).padding(.top, 18)
                    }
                }
                .clipped()
                .overlay(Rectangle().stroke(Color.white.opacity(0.18)).allowsHitTesting(false))
                .shadow(color: .black.opacity(0.6), radius: 30, y: 16)
                .allowsHitTesting(false)

                VStack(alignment: .leading, spacing: 0) {
                    HStack {
                        Text("Now playing").eyebrow()
                        Spacer()
                        chip("✕ Close", on: false, close).keyboardShortcut(.cancelAction)
                    }
                    .padding(.bottom, 10)
                    hairline
                    if panel == nil { Spacer(minLength: 16) }
                    Text(t?.title ?? "Nothing playing").font(.system(size: panel == nil ? 44 : 24, weight: .heavy)).tracking(-0.5).textCase(.uppercase)
                        .lineLimit(panel == nil ? 3 : 1).minimumScaleFactor(0.5).padding(.top, 14)
                    HStack(spacing: 8) {
                        Text(t.map { "\($0.artist) · \($0.album)" } ?? "").lineLimit(2)
                        if let t { Text(t.formatLabel).foregroundStyle(accent).fixedSize() }
                        Spacer(minLength: 8)
                        PlayingActions(accent: accent)
                    }
                    .font(.system(size: 11)).tracking(1.6).textCase(.uppercase).foregroundStyle(Color.white.opacity(0.65)).padding(.top, 8)
                    if let panel {
                        Group {
                            if panel == 0 { LyricsPane(lyrics: lyrics, accent: accent) } else { QueuePane(accent: accent) }
                        }
                        .frame(maxHeight: .infinity)
                        .overlay(alignment: .top) { hairline }
                        .padding(.top, 16)
                    }
                    hairline.padding(.top, 16)
                    PlayerTimeline(accent: accent).padding(.top, 14)
                    HStack(spacing: 6) {
                        ModeButton(kind: .shuffle)
                        Button { player.previous() } label: { Image(systemName: "backward.fill").font(.system(size: 18)).frame(width: 36, height: 40).contentShape(Rectangle()) }
                        Button { player.toggle() } label: {
                            Image(systemName: player.isPlaying ? "pause.fill" : "play.fill").font(.system(size: 18, weight: .bold)).foregroundStyle(Color(white: 0.04))
                                .frame(width: 52, height: 52).background(accent).contentShape(Rectangle())
                        }
                        Button { player.next() } label: { Image(systemName: "forward.fill").font(.system(size: 18)).frame(width: 36, height: 40).contentShape(Rectangle()) }
                        ModeButton(kind: .repeating)
                        Spacer(minLength: 8)
                        panelChip("Lyrics", 0)
                        panelChip("Up next", 1)
                    }
                    .buttonStyle(.plain).padding(.top, 10)
                }
                .frame(width: max(300, min(520, geo.size.width - 56 - side - 32)), height: side)
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
    }

    private var hairline: some View { Rectangle().fill(Color.white.opacity(0.2)).frame(height: 1) }
    private func chip(_ title: String, on: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.system(size: 10, weight: on ? .bold : .medium)).tracking(1.2).textCase(.uppercase)
                .padding(.horizontal, 10).padding(.vertical, 7)
                .foregroundStyle(on ? Color.black : Color.white)
                .background(on ? Color.white : Color.clear)
                .overlay(Rectangle().stroke(Color.white.opacity(0.3)))
                .contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
    /// Shows its panel, or puts it away if it is already open.
    private func panelChip(_ title: String, _ i: Int) -> some View {
        chip(title, on: panel == i) { withAnimation(.easeInOut(duration: 0.25)) { panel = panel == i ? nil : i } }
    }
}

/// Shuffle or repeat: a small square, filled while on.
struct ModeButton: View {
    enum Kind { case shuffle, repeating }
    let kind: Kind
    @EnvironmentObject var player: Player

    var body: some View {
        let on = kind == .shuffle ? player.shuffle : player.repeatMode != .off
        let help = kind == .shuffle ? (on ? "Shuffle is on" : "Shuffle is off")
            : ["Repeat is off", "Repeating the queue", "Repeating this song"][player.repeatMode.rawValue]
        Button {
            if kind == .shuffle { player.toggleShuffle() }
            else { player.repeatMode = RepeatMode(rawValue: (player.repeatMode.rawValue + 1) % 3) ?? .off }
        } label: {
            Image(systemName: kind == .shuffle ? "shuffle" : player.repeatMode == .one ? "repeat.1" : "repeat")
                .font(.system(size: 11, weight: .semibold)).foregroundStyle(on ? Color.black : Color.white)
                .frame(width: 30, height: 28).background(on ? Color.white : Color.clear)
                .overlay(Rectangle().stroke(Color.white.opacity(0.3))).contentShape(Rectangle())
        }
        .buttonStyle(.plain).help(help)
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
            let duet = lyrics.lines.contains(where: \.right)
            ScrollViewReader { proxy in
                ScrollView(showsIndicators: false) {
                    LazyVStack(alignment: .leading, spacing: 18) {
                        Spacer().frame(height: 60)
                        ForEach(Array(lyrics.lines.enumerated()), id: \.offset) { i, l in
                            // a line stays lit while its backing vocals run on into the next one
                            let singing = i == cur || (i < cur && l.until > clock.position)
                            Button { player.seek(to: l.time) } label: {
                                LyricRow(line: l, next: i + 1 < lyrics.lines.count ? lyrics.lines[i + 1].time : player.duration,
                                         state: singing ? 0 : (i < cur ? 1 : 2), distance: abs(i - cur),
                                         playing: player.isPlaying, position: { player.livePosition })
                                    .padding(l.right ? .leading : .trailing, duet ? 48 : 0)
                                    .contentShape(Rectangle())
                            }.buttonStyle(.plain).id(i)
                        }
                        credit.padding(.top, 14)
                        Spacer().frame(height: 200)
                    }
                }
                .onChange(of: cur) { c in if c >= 0 { withAnimation(.spring(response: 0.8, dampingFraction: 0.9)) { proxy.scrollTo(c, anchor: .init(x: 0.5, y: 0.35)) } } }
            }
        } else if let p = lyrics.plain, !p.isEmpty {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 24) {
                    Text(p).font(.system(size: 16)).lineSpacing(6)
                    credit
                }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 20)
            }
        } else {
            Text(lyrics.loading ? "Looking for lyrics…" : "No lyrics found").eyebrow().frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var credit: some View { Text(lyrics.credit).font(.system(size: 11)).foregroundStyle(Theme.dim).lineSpacing(3) }
}

struct LyricRow: View {
    let line: LyricLine
    let next: Double
    let state: Int         // 0 current, 1 past, 2 upcoming
    let distance: Int
    let playing: Bool
    let position: () -> Double

    private var rest: Bool { line.text.isEmpty }
    private var text: String { rest ? (line.end == nil ? "♪" : "● ● ●") : line.text }
    private var words: Text { Text(text).font(.system(size: rest && line.end != nil ? 16 : 26, weight: .bold)) }
    /// Without word timing a long pause after a short line shouldn't slow its fill.
    private var sung: Double {
        if let end = line.end { return max(0.2, end - line.time) }
        return max(0.2, min(next - line.time, 1.5 + Double(text.count) * 0.11))
    }
    private var side: Alignment { line.right ? .trailing : .leading }

    var body: some View {
        Group {
            if state == 0 {
                TimelineView(.animation(paused: !playing)) { _ in lit(position()) }
            } else {
                VStack(alignment: side.horizontal, spacing: 6) {
                    words.foregroundStyle(Color.white.opacity(0.32))
                    if !line.backing.isEmpty { plainBacking.foregroundStyle(Color.white.opacity(0.22)) }
                }
            }
        }
        .multilineTextAlignment(line.right ? .trailing : .leading)
        .frame(maxWidth: .infinity, alignment: side)
        .scaleEffect(state == 0 ? 1.0 : 0.94, anchor: line.right ? .trailing : .leading)
        .opacity(state == 0 ? 1 : max(0.35, 1 - Double(distance) * 0.18))
        .animation(.spring(response: 0.5, dampingFraction: 0.85), value: state)
    }

    private var plainBacking: Text {
        Text(line.backing.map { $0.text + ($0.space ? " " : "") }.joined()).font(.system(size: 17, weight: .bold))
    }

    /// The line while it is being sung.
    @ViewBuilder private func lit(_ now: Double) -> some View {
        VStack(alignment: side.horizontal, spacing: 6) {
            if #available(macOS 15, *), !line.words.isEmpty {
                timed(line.words, size: 26).textRenderer(WordSweep(words: line.words, now: now))
            } else {
                filled(min(1, max(0, (now - line.time) / sung)))
            }
            if !line.backing.isEmpty {
                if #available(macOS 15, *) {
                    timed(line.backing, size: 17).textRenderer(WordSweep(words: line.backing, now: now))
                } else {
                    plainBacking.foregroundStyle(Color.white.opacity(0.7))
                }
            }
        }
    }

    /// The words as one piece of text that wraps normally, each part tagged with its number.
    @available(macOS 15, *)
    private func timed(_ words: [LyricWord], size: CGFloat) -> Text {
        words.enumerated().reduce(Text("")) { all, w in
            all + Text(w.element.text).customAttribute(WordNumber(n: w.offset)) + Text(w.element.space ? " " : "")
        }
        .font(.system(size: size, weight: .bold)).foregroundColor(.white)
    }

    @ViewBuilder private func filled(_ fraction: Double) -> some View {
        if #available(macOS 15, *) {
            words.foregroundStyle(.white).textRenderer(LyricSweep(fraction: fraction))
        } else {
            words.foregroundStyle(Color.white.opacity(0.32)).overlay(alignment: .leading) {
                words.foregroundStyle(.white).mask(alignment: .leading) { GeometryReader { g in Rectangle().frame(width: g.size.width * fraction) } }
            }
        }
    }
}

@available(macOS 15, *)
private struct WordNumber: TextAttribute { let n: Int }

/// Lights each word as it is sung, and lifts it a little as it goes.
@available(macOS 15, *)
private struct WordSweep: TextRenderer {
    let words: [LyricWord]
    let now: Double

    var displayPadding: EdgeInsets { EdgeInsets(top: 4, leading: 0, bottom: 0, trailing: 0) }

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        var widths: [Int: CGFloat] = [:], done: [Int: CGFloat] = [:]
        for row in layout {
            for run in row { if let n = run[WordNumber.self]?.n { widths[n, default: 0] += run.typographicBounds.width } }
        }
        for row in layout {
            for run in row {
                guard let n = run[WordNumber.self]?.n, n < words.count else { continue }
                let w = words[n], box = run.typographicBounds.rect
                let progress = min(1, max(0, (now - w.time) / max(0.08, w.end - w.time)))
                let soft: CGFloat = 12
                let reach = (widths[n]! + soft) * progress - soft / 2 - done[n, default: 0]
                done[n, default: 0] += box.width
                let rise = min(1, max(0, (now - w.time) / max(0.35, w.end - w.time)))
                var run_ = context
                run_.translateBy(x: 0, y: -2 * rise * (2 - rise))
                if progress >= 1 { run_.draw(run); continue }
                var dim = run_
                dim.opacity = 0.32
                dim.draw(run)
                guard reach > -soft / 2 else { continue }
                var bright = run_
                let edge = box.minX + reach
                bright.clipToLayer { mask in
                    mask.fill(Path(box.insetBy(dx: -soft, dy: -6)),
                              with: .linearGradient(Gradient(colors: [.white, .clear]),
                                                    startPoint: CGPoint(x: edge - soft / 2, y: 0), endPoint: CGPoint(x: edge + soft / 2, y: 0)))
                }
                bright.draw(run)
            }
        }
    }
}

/// Lights the text in reading order, one wrapped row after another, with a soft leading edge.
@available(macOS 15, *)
private struct LyricSweep: TextRenderer {
    let fraction: Double

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        let soft: CGFloat = 28
        let total = layout.reduce(0) { $0 + $1.typographicBounds.width }
        var reach = (total + soft) * fraction - soft / 2     // how far the edge has travelled
        for row in layout {
            let box = row.typographicBounds.rect
            var dim = context
            dim.opacity = 0.32
            dim.draw(row)
            if reach > -soft / 2 {
                var lit = context
                let edge = box.minX + reach
                lit.clipToLayer { mask in
                    mask.fill(Path(box.insetBy(dx: -soft, dy: -6)),
                              with: .linearGradient(Gradient(colors: [.white, .clear]),
                                                    startPoint: CGPoint(x: edge - soft / 2, y: 0), endPoint: CGPoint(x: edge + soft / 2, y: 0)))
                }
                lit.draw(row)
            }
            reach -= box.width
        }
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
