import SwiftUI
import AppKit

enum SortMode: String, CaseIterable { case standard = "Default", artist = "Artist", title = "Title", album = "Album", time = "Time" }

struct TracksView: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var player: Player
    @EnvironmentObject var art: Artwork
    @State private var sort: SortMode = .standard
    @State private var picked: String?      // artist chosen on the record
    @State private var list: [Track] = []
    @State private var likedOnly = false
    @ObservedObject private var favorites = Favorites.shared

    func refresh() {
        var base = picked.map { name in library.tracks.filter { $0.albumArtist == name } } ?? library.tracks
        if likedOnly { base = base.filter { favorites.paths.contains($0.path) } }
        switch sort {
        case .standard: list = base.sorted { ($0.albumArtist.lowercased(), $0.album.lowercased(), $0.discNo, $0.trackNo) < ($1.albumArtist.lowercased(), $1.album.lowercased(), $1.discNo, $1.trackNo) }
        case .artist: list = base.sorted { ($0.artist.lowercased(), $0.title.lowercased()) < ($1.artist.lowercased(), $1.title.lowercased()) }
        case .title: list = base.sorted { $0.title.lowercased() < $1.title.lowercased() }
        case .album: list = base.sorted { ($0.album.lowercased(), $0.discNo, $0.trackNo) < ($1.album.lowercased(), $1.discNo, $1.trackNo) }
        case .time: list = base.sorted { $0.duration < $1.duration }
        }
    }
    func group(_ t: Track) -> String? {
        switch sort { case .artist: return t.artist; case .album: return t.album; default: return nil }
    }

    var body: some View {
        let shown = (picked == nil ? player.current : nil) ?? list.first
        let accent: Color = shown.map { AccentStore.color(id: $0.albumID, image: art.image(for: $0)) } ?? Theme.idle
        GeometryReader { geo in
            let vs = max(320, min(580, geo.size.height - 120, geo.size.width * 0.48))
            let left = vs + 56
            ZStack(alignment: .topLeading) {
                RadialGradient(colors: [accent.opacity(0.18), .clear], center: UnitPoint(x: 0.2, y: 0.55), startRadius: 0, endRadius: 520).allowsHitTesting(false)
                Text("Tracks").eyebrow().padding(.leading, 28).padding(.top, 26)

                RecordPanel(names: library.artists.map(\.name), size: vs, picked: picked, accent: accent) { name in
                    picked = (name == picked) ? nil : name
                }
                .offset(x: 28, y: 52)

                // right side
                VStack(alignment: .leading, spacing: 0) {
                    Text(picked ?? shown?.artist ?? "—").font(.system(size: 64, weight: .medium)).tracking(-2).textCase(.uppercase).lineLimit(2).minimumScaleFactor(0.4)
                        .frame(height: 156, alignment: .topLeading)
                    Text(shown?.genre ?? "").font(.system(size: 10, design: .monospaced)).foregroundStyle(Theme.dim).textCase(.uppercase).frame(height: 18)
                    HStack(spacing: 12) {
                        Text(picked == nil && !likedOnly ? "All tracks · \(list.count) songs" : "\(list.count) song\(list.count == 1 ? "" : "s")").font(.system(size: 13)).textCase(.uppercase).foregroundStyle(accent)
                        if picked != nil {
                            chip("✕ All artists", on: false) { picked = nil }
                        }
                        Spacer()
                        chip("♥ Liked", on: likedOnly) { likedOnly.toggle() }
                        if !list.isEmpty { chip("▶ Play", on: false) { player.play(list, at: 0) } }
                    }.padding(.top, 8)
                    HStack(spacing: 6) {
                        Text("Sort").eyebrow().padding(.trailing, 4)
                        ForEach(SortMode.allCases, id: \.self) { m in chip(m.rawValue, on: sort == m) { sort = m } }
                    }.padding(.vertical, 10)
                    BarScroll(inset: 16) {
                        LazyVStack(spacing: 0) {
                            ForEach(Array(list.enumerated()), id: \.element.id) { i, t in
                                if let g = group(t), i == 0 || group(list[i - 1]) != g {
                                    Text(g).font(.system(size: 11, design: .monospaced)).textCase(.uppercase).foregroundStyle(accent)
                                        .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 22).padding(.bottom, 8)
                                        .overlay(alignment: .bottom) { Rectangle().fill(Color.white.opacity(0.2)).frame(height: 1) }
                                }
                                Button { player.play(list, at: i) } label: { TrackListRow(n: i + 1, track: t, playing: player.current?.id == t.id, accent: accent) }
                                    .buttonStyle(.plain)
                            }
                        }
                    }
                    .id("\(sort.rawValue)|\(picked ?? "")|\(likedOnly)")     // start at the top after re-sorting
                }
                .frame(width: max(320, geo.size.width - left - 36), height: geo.size.height - 40, alignment: .topLeading)
                .offset(x: left, y: 30)
            }
        }
        .clipped()
        .onAppear { refresh() }
        .onChange(of: sort) { _ in refresh() }
        .onChange(of: picked) { _ in refresh() }
        .onChange(of: likedOnly) { _ in refresh() }
        .onChange(of: favorites.paths) { _ in refresh() }
        .onChange(of: library.tracks.count) { _ in refresh() }
    }

    func chip(_ title: String, on: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.system(size: 10, weight: on ? .bold : .medium)).tracking(1.2).textCase(.uppercase)
                .padding(.horizontal, 10).padding(.vertical, 7)
                .foregroundStyle(on ? Color.black : Color.white)
                .background(on ? Color.white : Color.clear)
                .overlay(Rectangle().stroke(Color.white.opacity(0.3)))
                .contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}

struct TrackListRow: View {
    let n: Int
    let track: Track
    let playing: Bool
    let accent: Color
    var playlist: String? = nil         // set when the row is inside a playlist
    @State private var over = false
    var body: some View {
        HStack(spacing: 16) {
            Text(String(format: "%02d", n)).font(.system(size: 10, design: .monospaced)).foregroundStyle(Color.white.opacity(0.45)).frame(width: 30, alignment: .leading)
            Cover(id: track.albumID, path: track.path).frame(width: 44, height: 44)
            VStack(alignment: .leading, spacing: 4) {
                Text(track.title).font(.system(size: 12, design: .monospaced)).textCase(.uppercase).lineLimit(1).foregroundStyle(playing ? accent : .white)
                Text(track.artist + " · " + track.album).font(.system(size: 10, design: .monospaced)).textCase(.uppercase).foregroundStyle(Color.white.opacity(0.45)).lineLimit(1)
            }
            Spacer()
            RowActions(track: track, accent: accent, over: over)
            Text(track.timeString).font(.system(size: 12, design: .monospaced)).foregroundStyle(Theme.dim)
        }
        .frame(height: 64).background(over ? Color.white.opacity(0.05) : Color.clear)
        .overlay(alignment: .bottom) { Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1) }
        .contentShape(Rectangle()).onHover { over = $0 }
        .contextMenu { TrackMenu(track: track, playlist: playlist) }
    }
}

// MARK: - the record

/// Where every character of every name sits on the inward spiral.
struct SpiralLayout {
    struct Glyph { let char: String; let point: CGPoint; let angle: Double; let name: Int }
    var glyphs: [Glyph] = []
    var fontSize: CGFloat = 14
    var pitch: CGFloat = 26      // distance between turns
    var stamp = 0                // changes when the letters do

    /// Picks the largest type at which every name appears at least once; short lists repeat to fill the record.
    init(names: [String], size: CGFloat) {
        guard !names.isEmpty else { return }
        var hasher = Hasher(); hasher.combine(names); hasher.combine(size); stamp = hasher.finalize()
        let s = size / 600
        var font: CGFloat = 14.5
        while true {
            let (g, placedAll) = SpiralLayout.place(names, size: size, font: font * s)
            if placedAll || font <= 8 { glyphs = g; fontSize = font * s; pitch = font * s * 1.75; return }
            font -= 0.5
        }
    }

    private static func place(_ names: [String], size: CGFloat, font: CGFloat) -> ([Glyph], Bool) {
        let s = size / 600
        var chars: [(String, Int)] = []
        for (i, n) in names.enumerated() {
            chars += n.uppercased().map { (String($0), i) }
            chars += " · ".map { (String($0), -1) }
        }
        let gap = Double(font) * 1.75, adv = Double(font) * 0.66
        let k = gap / (2 * .pi)
        let centre = Double(size) / 2
        var theta = -Double.pi / 2, r = Double(284 * s), i = 0
        var out: [Glyph] = []
        while r > Double(66 * s) {
            let (ch, name) = chars[i % chars.count]; i += 1
            if ch != " " {
                out.append(Glyph(char: ch, point: CGPoint(x: centre + r * cos(theta), y: centre + r * sin(theta)), angle: theta + .pi / 2, name: name))
            }
            let d = adv / r
            theta += d; r -= k * d
        }
        return (out, i >= chars.count)
    }

    /// Index of the name under a point, if any.
    func name(at p: CGPoint) -> Int? {
        var best: (CGFloat, Int)?
        for g in glyphs {
            let d = hypot(g.point.x - p.x, g.point.y - p.y)
            if d < (best?.0 ?? pitch * 0.6) { best = (d, g.name) }
        }
        guard let b = best, b.1 >= 0 else { return nil }
        return b.1
    }
}

/// The record with its caption. What the pointer is on is kept here, so that hovering
/// doesn't redraw the rest of the page.
struct RecordPanel: View {
    let names: [String]
    let size: CGFloat
    let picked: String?
    let accent: Color
    let onPick: (String?) -> Void
    @State private var hovered: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SpinningVinyl(names: names, size: size, picked: picked, hovered: $hovered, accent: accent, onPick: onPick)
            VStack(alignment: .leading, spacing: 2) {
                Text(hovered ?? picked ?? "Click an artist on the record").font(.system(size: 14, weight: .semibold)).lineLimit(1)
                Text(hovered != nil ? "Click to show their tracks" : (picked != nil ? "Click the centre to show everyone" : "\(names.count) artists"))
                    .font(.system(size: 10, design: .monospaced)).foregroundStyle(Theme.dim).lineLimit(1)
            }
        }
        .frame(width: size, alignment: .leading)
        .onAppear {   // the test driver can't move a real pointer, so it asks for a hover this way
            if let n = ProcessInfo.processInfo.environment["SHELF_HOVER"], let i = Int(n), names.indices.contains(i) { hovered = names[i] }
        }
    }
}

/// Turns slowly and holds still while the pointer is over it, so names can be aimed at.
struct SpinningVinyl: View {
    let names: [String]
    let size: CGFloat
    let picked: String?
    @Binding var hovered: String?
    let accent: Color
    let onPick: (String?) -> Void
    @AppStorage("animateArt") private var animate = true
    @Environment(\.isEnabled) private var enabled      // false while the full-screen player covers the page
    @State private var angle = 0.0
    @State private var over = false
    @State private var layout = SpiralLayout(names: [], size: 1)
    @State private var frame = CGRect.zero      // where the record sits in the window
    private let timer = Timer.publish(every: 1.0 / 30, on: .main, in: .common).autoconnect()

    private func name(at p: CGPoint) -> String? {
        layout.name(at: p).flatMap { names.indices.contains($0) ? names[$0] : nil }
    }
    private func rebuild() { layout = SpiralLayout(names: names, size: size) }

    /// Turns the click that pressed the button back into a point on the unrotated record.
    private func clicked() {
        guard let e = NSApp.currentEvent, let content = e.window?.contentView, frame.width > 0 else { return }
        let scale = frame.width / size
        let dx = (e.locationInWindow.x - frame.midX) / scale
        let dy = (content.bounds.height - e.locationInWindow.y - frame.midY) / scale
        let a = -angle * .pi / 180
        let p = CGPoint(x: size / 2 + dx * cos(a) - dy * sin(a), y: size / 2 + dx * sin(a) + dy * cos(a))
        if hypot(dx, dy) < size * 0.09 { onPick(nil) }
        else if let n = name(at: p) { onPick(n) }
    }

    var body: some View {
        Button(action: clicked) {
                    ZStack {
                        Circle().fill(AngularGradient(colors: [Color(white: 0.05), Color(white: 0.11), Color(white: 0.05), Color(white: 0.05), Color(white: 0.11), Color(white: 0.05)], center: .center))
                        // the lettering is drawn once; only the lit names are painted again
                        SpiralLetters(layout: layout, names: true).equatable().opacity(picked == nil ? 1 : 0.45)
                        SpiralLetters(layout: layout, names: false).equatable()
                        SpiralHighlight(layout: layout, names: names, picked: picked, hovered: hovered, accent: accent)
                        Circle().fill(Theme.bg).frame(width: size * 0.117, height: size * 0.117)
                            .overlay(Circle().stroke(picked == nil ? Color(white: 0.23) : accent, lineWidth: size * 0.012))
                    }
                    .frame(width: size, height: size)
                    .overlay(Circle().stroke(Color.white.opacity(0.12), lineWidth: 1))
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onContinuousHover(coordinateSpace: .local) { phase in
            switch phase {
            case .active(let p): over = true; let n = name(at: p); if n != hovered { hovered = n }
            case .ended: over = false; hovered = nil
            }
        }
        .rotationEffect(.degrees(angle))
        .background(GeometryReader { g in
            Color.clear.onAppear { frame = g.frame(in: .global) }.onChange(of: g.frame(in: .global)) { frame = $0 }
        })
        // the shadow belongs to a still circle, so it isn't worked out again as the record turns
        .background(Circle().fill(Color(white: 0.05)).padding(1).shadow(color: .black.opacity(0.7), radius: 30, y: 20))
        .onReceive(timer) { _ in if animate && enabled && !over && !Snapshot.testing { angle = (angle + 0.1).truncatingRemainder(dividingBy: 360) } }
        .onAppear { if Snapshot.testing { angle = 90 }; rebuild() }
        .onChange(of: size) { _ in rebuild() }
        .onChange(of: names.count) { _ in rebuild() }
    }
}

/// Draws some of the spiral's letters, laying out each different character only once.
private func letters(_ ctx: GraphicsContext, _ glyphs: [SpiralLayout.Glyph], size: CGFloat, colour: Color) {
    var made: [String: GraphicsContext.ResolvedText] = [:]
    for g in glyphs {
        let text = made[g.char] ?? ctx.resolve(Text(g.char).font(.system(size: size, weight: .heavy, design: .monospaced)).foregroundColor(colour))
        made[g.char] = text
        var c = ctx
        c.translateBy(x: g.point.x, y: g.point.y)
        c.rotate(by: .radians(g.angle))
        c.draw(text, at: .zero)
    }
}

/// Either all the names or all the dots between them.
struct SpiralLetters: View, Equatable {
    let layout: SpiralLayout
    let names: Bool
    nonisolated static func == (a: SpiralLetters, b: SpiralLetters) -> Bool {
        a.names == b.names && a.layout.stamp == b.layout.stamp
    }
    var body: some View {
        Canvas { ctx, _ in
            letters(ctx, layout.glyphs.filter { ($0.name >= 0) == names }, size: layout.fontSize, colour: Color(white: names ? 0.96 : 0.45))
        }
        .drawingGroup()
    }
}

/// The picked name and the one under the pointer, in the accent colour over the plain lettering.
struct SpiralHighlight: View {
    let layout: SpiralLayout
    let names: [String]
    let picked: String?
    let hovered: String?
    let accent: Color
    var body: some View {
        Canvas { ctx, _ in
            let lit = layout.glyphs.filter { g in
                guard g.name >= 0, names.indices.contains(g.name) else { return false }
                return names[g.name] == hovered || names[g.name] == picked
            }
            // a dark edge first, so no white shows round the coloured letters
            let edge = Color(white: 0.06)
            for (dx, dy) in [(-0.6, 0.0), (0.6, 0.0), (0.0, -0.6), (0.0, 0.6)] {
                var c = ctx
                c.translateBy(x: dx, y: dy)
                letters(c, lit, size: layout.fontSize, colour: edge)
            }
            letters(ctx, lit, size: layout.fontSize, colour: accent)
        }
        .allowsHitTesting(false)
    }
}
