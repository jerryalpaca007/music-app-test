import SwiftUI
import CoreImage

struct AlbumsView: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var player: Player
    @EnvironmentObject var art: Artwork
    @State private var selected: Album?
    @State private var hover: String?
    @State private var vinylOut = false
    @State private var heroIn = false

    var body: some View {
        GeometryReader { geo in
            let crateWidth = min(700, max(400, geo.size.width * 0.5))
            ZStack(alignment: .topLeading) {
                glow
                HStack(spacing: 0) {
                    crate(width: crateWidth)
                        .frame(width: crateWidth, height: geo.size.height)
                    pane(width: geo.size.width - crateWidth, height: geo.size.height)
                        .frame(width: geo.size.width - crateWidth, height: geo.size.height)
                }
                if let h = hover, let a = library.albums.first(where: { $0.id == h }) {
                    nameTag(a, width: max(200, geo.size.width - crateWidth - 90))
                        .frame(width: geo.size.width, height: geo.size.height, alignment: .bottomTrailing)
                        .allowsHitTesting(false)
                }
            }
        }
        .clipped()
        .onAppear {
            if let n = ProcessInfo.processInfo.environment["SHELF_SELECT"], let i = Int(n), library.albums.indices.contains(i) { pick(library.albums[i]) }
            // The test driver can't move a real pointer, so it asks for a hover this way.
            if let n = ProcessInfo.processInfo.environment["SHELF_HOVER"], let i = Int(n), library.albums.indices.contains(i) { hover = library.albums[i].id }
        }
    }

    /// A wooden record crate seen from above, with a name divider in front of each artist who has several records.
    func crate(width: CGFloat) -> some View {
        let albums = library.albums
        var count: [String: Int] = [:]
        for a in albums { count[a.artist, default: 0] += 1 }
        var tabs: [String: Int] = [:]           // album id -> which of the three tab positions
        var placed = 0
        for (i, a) in albums.enumerated() where count[a.artist, default: 0] > 1 && (i == 0 || albums[i - 1].artist != a.artist) {
            tabs[a.id] = placed % 3; placed += 1
        }
        let record = width - 40 - 36 - 56       // page margin, wood, and room around the sleeves
        return VStack(spacing: 12) {
            Text("Albums").eyebrow()
            ZStack(alignment: .bottom) {
                RoundedRectangle(cornerRadius: 12).fill(Wood.fill)
                RoundedRectangle(cornerRadius: 5).fill(Color(white: 0.025))
                    .padding(.horizontal, 16).padding(.top, 16).padding(.bottom, 30)
                BarScroll(inset: 6) {
                    LazyVStack(spacing: -7) {   // each sleeve rests on the one behind it
                        ForEach(Array(albums.enumerated()), id: \.element.id) { i, a in
                            VStack(spacing: -4) {
                                if let slot = tabs[a.id] {
                                    Divider3D(name: a.artist)
                                        .frame(width: record, alignment: [Alignment.leading, .center, .trailing][slot])
                                        .padding(.top, 14)
                                        .zIndex(1)
                                }
                                Button { pick(a) } label: { ShelfItem(album: a, width: record, hovered: hover == a.id, dimmed: selected?.id == a.id) }
                                    .buttonStyle(.plain)
                                    .onHover { hover = $0 ? a.id : (hover == a.id ? nil : hover) }
                            }
                            .zIndex(Double(i))
                        }
                    }
                    .padding(.top, 18).padding(.bottom, 30)
                    .frame(maxWidth: .infinity)
                }
                .padding(.horizontal, 18).padding(.top, 16).padding(.bottom, 30)
                // the front lip of the crate
                VStack(spacing: 0) {
                    Rectangle().fill(Color.white.opacity(0.14)).frame(height: 1)
                    Spacer(minLength: 0)
                    Rectangle().fill(Color.black.opacity(0.35)).frame(height: 1).padding(.horizontal, 10)
                    Spacer(minLength: 0)
                }
                .frame(height: 30).allowsHitTesting(false)
            }
            .shadow(color: .black.opacity(0.6), radius: 24, y: 14)
        }
        .padding(.leading, 24).padding(.trailing, 16).padding(.top, 24).padding(.bottom, 20)
    }

    /// The square: empty until a record is pulled, then its cover, with the tracklist underneath.
    func pane(width: CGFloat, height: CGFloat) -> some View {
        let slide: CGFloat = 0.4                       // how far the record comes out of its sleeve
        let side = max(200, min(420, height * 0.52, (width - 72) / (1 + slide)))
        let column = side * (1 + slide)
        let shown = selected ?? library.albums.first { $0.id == hover }
        return BarScroll {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text(selected == nil ? "Turntable" : "Selected").eyebrow()
                    Spacer()
                    if selected != nil {
                        Button { withAnimation(.easeInOut(duration: 0.3)) { selected = nil; vinylOut = false } } label: {
                            Text("✕ Put it back").eyebrow().foregroundStyle(.white).contentShape(Rectangle())
                        }.buttonStyle(.plain).keyboardShortcut(.cancelAction)
                    }
                }
                .frame(height: 18).padding(.bottom, 14)

                ZStack(alignment: .topLeading) {
                    if let a = selected {
                        VinylDisc(album: a, size: side - 20)
                            .offset(x: 10 + (vinylOut ? side * slide : 0), y: 10)
                            .id(a.id)
                    }
                    ZStack {
                        Rectangle().fill(Color.white.opacity(0.025))
                        if let a = shown {
                            Cover(id: a.id, path: a.tracks.first?.path)
                                .opacity(selected == nil ? 0.55 : 1)
                                .scaleEffect(selected != nil && !heroIn ? 1.12 : 1)
                        }
                    }
                    .frame(width: side, height: side).clipped()
                    .overlay(Rectangle().stroke(Color.white.opacity(selected == nil ? 0.22 : 0.1)).allowsHitTesting(false))
                    .shadow(color: .black.opacity(selected == nil ? 0 : 0.6), radius: 26, y: 18)
                }
                .frame(width: column, height: side, alignment: .topLeading)

                if let a = selected {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(a.title).font(.system(size: 28, weight: .heavy)).textCase(.uppercase).lineLimit(2).minimumScaleFactor(0.6)
                        HStack(spacing: 8) {
                            Text(a.artist).lineLimit(1); Text("·")
                            Text(a.year).foregroundStyle(AccentStore.color(id: a.id, image: art.image(for: a)))
                            Text("·"); Text("\(a.tracks.count) track\(a.tracks.count == 1 ? "" : "s")"); Text("·"); Text(a.totalLabel)
                        }.eyebrow()
                    }
                    .padding(.top, 24).padding(.bottom, 26)

                    HStack { Text("Tracklist"); Spacer(); Text("\(a.tracks.count)") }.eyebrow().padding(.bottom, 12)
                    Rectangle().fill(Color.white.opacity(0.2)).frame(height: 1)
                    ForEach(Array(a.tracks.enumerated()), id: \.element.id) { i, t in
                        Button { player.play(a.tracks, at: i) } label: { TrackRow(index: i + 1, track: t, playing: player.current?.id == t.id) }
                            .buttonStyle(.plain)
                    }
                } else {
                    Text("Pull a record from the crate").eyebrow().padding(.top, 18)
                }
            }
            .frame(width: column, alignment: .leading)
            .padding(.top, 24).padding(.bottom, 100)
            .frame(maxWidth: .infinity)
        }
        .id(selected?.id ?? "")                        // a new record starts at the top
    }

    func nameTag(_ a: Album, width: CGFloat) -> some View {
        VStack(alignment: .trailing, spacing: 8) {
            Text(a.title).font(.system(size: 24, weight: .heavy)).textCase(.uppercase).lineLimit(3).minimumScaleFactor(0.7)
            Text(a.artist).eyebrow().lineLimit(2)
        }
        .multilineTextAlignment(.trailing)
        .frame(maxWidth: width, alignment: .trailing)
        .padding(14)
        .background(Color.black.opacity(0.85))         // it can sit over the tracklist
        .padding(.trailing, 20).padding(.bottom, 12)
    }

    var glow: some View {
        let c: Color = selected.map { AccentStore.color(id: $0.id, image: art.image(for: $0)) } ?? .white
        return RadialGradient(colors: [c.opacity(selected == nil ? 0.06 : 0.26), .clear], center: UnitPoint(x: 0.75, y: 0.35), startRadius: 0, endRadius: 560)
            .allowsHitTesting(false).animation(.easeInOut(duration: 0.8), value: selected?.id)
    }

    func pick(_ a: Album) {
        vinylOut = false; heroIn = false
        selected = a
        DispatchQueue.main.async {
            withAnimation(.spring(response: 0.55, dampingFraction: 0.75)) { heroIn = true }
            withAnimation(.spring(response: 0.9, dampingFraction: 0.8).delay(0.35)) { vinylOut = true }
        }
    }
}

enum Wood {
    static let fill = LinearGradient(colors: [Color(red: 0.34, green: 0.21, blue: 0.13), Color(red: 0.22, green: 0.13, blue: 0.08), Color(red: 0.29, green: 0.17, blue: 0.1)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing)
}

/// The little name plate on a walnut stub that splits one artist's records from the next.
struct Divider3D: View {
    let name: String
    var body: some View {
        VStack(spacing: 0) {
            Text(name)
                .font(.system(size: 12, weight: .heavy)).fontWidth(.condensed).textCase(.uppercase).lineLimit(1)
                .foregroundStyle(Color.black.opacity(0.85))
                .padding(.horizontal, 12).frame(minWidth: 90, maxWidth: 190).fixedSize(horizontal: true, vertical: false)
                .frame(height: 24)
                .background(LinearGradient(colors: [Color(white: 0.93), Color(white: 0.72)], startPoint: .top, endPoint: .bottom))
                .clipShape(RoundedRectangle(cornerRadius: 2))
            Rectangle().fill(Wood.fill).frame(width: 64, height: 10)
        }
        .shadow(color: .black.opacity(0.6), radius: 3, y: 2)
        .padding(.horizontal, 18)
    }
}

struct TrackRow: View {
    let index: Int
    let track: Track
    let playing: Bool
    @State private var over = false
    @Environment(\.accent) private var accent
    var body: some View {
        HStack(spacing: 14) {
            Group {
                if playing { Image(systemName: "waveform").foregroundStyle(accent) } else { Text(String(format: "%02d", index)).foregroundStyle(Color.white.opacity(0.4)) }
            }.font(.system(size: 10, design: .monospaced)).frame(width: 24, alignment: .leading)
            Text(track.title).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
            Text(track.timeString).font(.system(size: 11, design: .monospaced)).foregroundStyle(Color.white.opacity(0.45))
        }
        .font(.system(size: 12)).textCase(.uppercase).tracking(1)
        .foregroundStyle(playing || over ? Color.white : Color.white.opacity(0.66))
        .frame(height: 46).padding(.horizontal, 4)
        .background(playing ? Color.white.opacity(0.05) : Color.clear)
        .overlay(alignment: .bottom) { Rectangle().fill(Color.white.opacity(0.1)).frame(height: 1) }
        .contentShape(Rectangle()).onHover { over = $0 }
    }
}

enum Shelf {
    static let artWidth: CGFloat = 640              // the leaning art is rendered at this width and resized
    // The cover leans back 72° under its title bar (90° would be flat), seen from three cover-widths away.
    private static let theta = 72.0 * Double.pi / 180
    private static let distance = 3.0
    static let farScale = CGFloat(distance / (distance + sin(theta)))
    static func artHeight(_ width: CGFloat) -> CGFloat { (width * CGFloat(cos(theta)) * farScale).rounded() }
}

/// One record in the crate: the leaning cover with the pale edge of its sleeve.
struct ShelfItem: View {
    let album: Album
    let width: CGFloat
    let hovered: Bool
    let dimmed: Bool
    var body: some View {
        VStack(spacing: 0) {
            Rectangle().fill(Color(red: 0.86, green: 0.83, blue: 0.77)).frame(width: width, height: 2)
            TiltedCover(id: album.id, path: album.tracks.first?.path, width: width)
        }
        .shadow(color: .black.opacity(0.7), radius: 4, y: -3)
        .brightness(hovered ? 0.12 : 0)
        .opacity(dimmed ? 0.35 : 1)
        .offset(y: hovered ? -10 : 0)                   // pulled up out of the crate
        .animation(.easeOut(duration: 0.18), value: hovered)
        .contentShape(Rectangle())
        .accessibilityLabel("\(album.title) by \(album.artist)")
    }
}

struct VinylDisc: View {
    let album: Album
    let size: CGFloat
    @State private var angle = 0.0
    @AppStorage("animateArt") private var animate = true
    var body: some View {
        ZStack {
            Circle().fill(AngularGradient(colors: [Color(white: 0.06), Color(white: 0.2), Color(white: 0.06), Color(white: 0.06), Color(white: 0.2), Color(white: 0.06)], center: .center))
            Canvas { ctx, s in
                var r = s.width * 0.2
                while r < s.width / 2 - 2 {
                    ctx.stroke(Path(ellipseIn: CGRect(x: s.width / 2 - r, y: s.height / 2 - r, width: r * 2, height: r * 2)), with: .color(.white.opacity(0.04)), lineWidth: 1)
                    r += 3
                }
            }
            Cover(id: album.id, path: album.tracks.first?.path).frame(width: size * 0.36, height: size * 0.36).clipShape(Circle())
            Circle().fill(Color(white: 0.04)).frame(width: size * 0.035, height: size * 0.035)
        }
        .frame(width: size, height: size)
        .shadow(color: .black.opacity(0.6), radius: 24, y: 16)
        .rotationEffect(.degrees(angle))
        .onAppear { if animate { withAnimation(.linear(duration: 6).repeatForever(autoreverses: false)) { angle = 360 } } }
        .allowsHitTesting(false)
    }
}

/// The leaning cover, rendered once with a true perspective transform and cached.
struct TiltedCover: View {
    let id: String
    let path: String?
    let width: CGFloat
    @EnvironmentObject var art: Artwork
    var body: some View {
        let _ = art.tick
        Group {
            if let img = TiltArt.image(id: id, source: art.image(id: id, path: path)) {
                Image(nsImage: img).resizable()
            } else {
                Trapezoid(farScale: Shelf.farScale).fill(LinearGradient(colors: placeholderColors(id), startPoint: .top, endPoint: .bottom))
            }
        }
        .frame(width: width, height: Shelf.artHeight(width))
    }
}

struct Trapezoid: Shape {
    let farScale: CGFloat
    func path(in r: CGRect) -> Path {
        let inset = r.width * (1 - farScale) / 2
        return Path { p in
            p.move(to: CGPoint(x: r.minX, y: r.minY)); p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
            p.addLine(to: CGPoint(x: r.maxX - inset, y: r.maxY)); p.addLine(to: CGPoint(x: r.minX + inset, y: r.maxY))
            p.closeSubpath()
        }
    }
}

@MainActor
enum TiltArt {
    private static let cache = NSCache<NSString, NSImage>()
    private static let context = CIContext()

    static func image(id: String, source: NSImage?) -> NSImage? {
        if let hit = cache.object(forKey: id as NSString) { return hit }
        guard let cg = source?.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let w = Int(Shelf.artWidth) * 2, h = Int(Shelf.artHeight(Shelf.artWidth)) * 2
        // Shrink most of the way with good filtering first, so the steep lean doesn't shimmer.
        let tall = h * 3
        guard let flat = CGContext(data: nil, width: w, height: tall, bitsPerComponent: 8, bytesPerRow: 0,
                                   space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        flat.interpolationQuality = .high
        flat.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: tall))
        let shade = [CGColor(gray: 0, alpha: 0.55), CGColor(gray: 0, alpha: 0)] as CFArray
        if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceGray(), colors: shade, locations: [0, 1]) {
            flat.drawLinearGradient(g, start: .zero, end: CGPoint(x: 0, y: tall), options: [])
        }
        guard let squashed = flat.makeImage() else { return nil }
        let inset = CGFloat(w) * (1 - Shelf.farScale) / 2
        let leaned = CIImage(cgImage: squashed).applyingFilter("CIPerspectiveTransform", parameters: [
            "inputTopLeft": CIVector(x: 0, y: CGFloat(h)), "inputTopRight": CIVector(x: CGFloat(w), y: CGFloat(h)),
            "inputBottomRight": CIVector(x: CGFloat(w) - inset, y: 0), "inputBottomLeft": CIVector(x: inset, y: 0)])
        guard let out = context.createCGImage(leaned, from: CGRect(x: 0, y: 0, width: w, height: h)) else { return nil }
        let img = NSImage(cgImage: out, size: NSSize(width: Shelf.artWidth, height: Shelf.artHeight(Shelf.artWidth)))
        cache.setObject(img, forKey: id as NSString)
        return img
    }
}
