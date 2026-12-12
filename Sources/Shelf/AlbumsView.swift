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
            let open = selected != nil
            // Wide in the middle of the page; a narrow column of its own beside an open album.
            let itemWidth = open ? Shelf.parkedWidth : min(760, max(480, geo.size.width * 0.54))
            ZStack(alignment: .topLeading) {
                glow
                ScrollViewReader { proxy in
                    BarScroll {
                        LazyVStack(spacing: 0) {
                            ForEach(library.albums) { a in
                                Button { pick(a) } label: { ShelfItem(album: a, width: itemWidth, hovered: hover == a.id, dimmed: selected?.id == a.id) }
                                    .buttonStyle(.plain)
                                    .onHover { hover = $0 ? a.id : (hover == a.id ? nil : hover) }
                                    .zIndex(hover == a.id ? 5 : 0)
                                    .id(a.id)
                            }
                        }
                        .padding(.top, open ? 14 : 66).padding(.bottom, open ? 40 : 200)
                        .frame(maxWidth: .infinity)
                    }
                    .frame(width: open ? Shelf.columnWidth : geo.size.width, height: geo.size.height)
                    .onChange(of: selected?.id) { id in
                        guard let id else { return }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { withAnimation { proxy.scrollTo(id, anchor: .center) } }
                    }
                }

                if selected == nil {
                    Text("Albums").eyebrow().frame(maxWidth: .infinity).padding(.top, 26).padding(.bottom, 26)
                        .background(LinearGradient(stops: [.init(color: Theme.bg, location: 0), .init(color: Theme.bg, location: 0.65), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom))
                        .padding(.trailing, 18)
                        .allowsHitTesting(false)
                } else if let a = selected {
                    detail(a, geo: geo)
                }
                if let h = hover, let a = library.albums.first(where: { $0.id == h }) {
                    // Sits in the margin beside the covers, so it never needs to cover them.
                    nameTag(a, width: max(200, (geo.size.width - itemWidth) / 2 - 44))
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

    func nameTag(_ a: Album, width: CGFloat) -> some View {
        VStack(alignment: .trailing, spacing: 8) {
            Text(a.title).font(.system(size: 24, weight: .heavy)).textCase(.uppercase).lineLimit(3).minimumScaleFactor(0.7)
            Text(a.artist).eyebrow().lineLimit(2)
        }
        .multilineTextAlignment(.trailing)
        .frame(maxWidth: width, alignment: .trailing)
        .shadow(color: .black, radius: 8)
        .padding(.trailing, 28).padding(.bottom, 22)
    }

    var glow: some View {
        let c: Color = selected.map { AccentStore.color(id: $0.id, image: art.image(for: $0)) } ?? .white
        return RadialGradient(colors: [c.opacity(selected == nil ? 0.07 : 0.28), .clear], center: UnitPoint(x: 0.38, y: 0.45), startRadius: 0, endRadius: 600)
            .allowsHitTesting(false).animation(.easeInOut(duration: 0.8), value: selected?.id)
    }

    func pick(_ a: Album) {
        vinylOut = false; heroIn = false
        withAnimation(.spring(response: 0.7, dampingFraction: 0.85)) { selected = a }
        DispatchQueue.main.async {
            withAnimation(.spring(response: 0.7, dampingFraction: 0.72)) { heroIn = true }
            withAnimation(.spring(response: 0.9, dampingFraction: 0.8).delay(0.45)) { vinylOut = true }
        }
    }

    @ViewBuilder func detail(_ a: Album, geo: GeometryProxy) -> some View {
        let heroX = Shelf.columnWidth + 44
        let slide: CGFloat = 0.4                       // how far the record comes out of its sleeve
        let room = geo.size.width - heroX - 30 - 280 - 20   // 280 is the narrowest usable tracklist
        let side = max(200, min(480, geo.size.height - 250, room / (1 + slide)))
        let listX = heroX + side * (1 + slide) + 30
        ZStack(alignment: .topLeading) {
            VinylDisc(album: a, size: side - 20)
                .offset(x: heroX + 10 + (vinylOut ? side * slide : 0), y: 90)
            Cover(id: a.id, path: a.tracks.first?.path)
                .frame(width: side, height: side).clipped()
                .shadow(color: .black.opacity(0.6), radius: 30, y: 24)
                .scaleEffect(heroIn ? 1 : 0.84, anchor: .bottom)
                .rotationEffect(.degrees(heroIn ? 0 : -5), anchor: .bottomLeading)
                .opacity(heroIn ? 1 : 0.15)
                .offset(x: heroX - (heroIn ? 0 : 60), y: 80 + (heroIn ? 0 : 40))
            VStack(alignment: .leading, spacing: 10) {
                Text(a.title).font(.system(size: 32, weight: .heavy)).textCase(.uppercase).lineLimit(2).minimumScaleFactor(0.6)
                HStack(spacing: 8) {
                    Text(a.artist); Text("·")
                    Text(a.year).foregroundStyle(AccentStore.color(id: a.id, image: art.image(for: a)))
                    Text("·"); Text("\(a.tracks.count) track\(a.tracks.count == 1 ? "" : "s")"); Text("·"); Text(a.totalLabel)
                }.eyebrow()
            }
            .frame(width: side * (1 + slide), alignment: .leading)
            .offset(x: heroX, y: 80 + side + 24)

            // tracklist
            VStack(alignment: .leading, spacing: 0) {
                HStack { Text("Tracklist"); Spacer(); Text("\(a.tracks.count)") }.eyebrow().padding(.bottom, 12)
                Rectangle().fill(Color.white.opacity(0.2)).frame(height: 1)
                BarScroll(inset: 16) {
                    VStack(spacing: 0) {
                        ForEach(Array(a.tracks.enumerated()), id: \.element.id) { i, t in
                            Button { player.play(a.tracks, at: i) } label: { TrackRow(index: i + 1, track: t, playing: player.current?.id == t.id) }
                                .buttonStyle(.plain)
                        }
                    }
                }
            }
            .frame(width: max(240, geo.size.width - listX - 20), height: max(120, geo.size.height - 60), alignment: .top)
            .offset(x: listX, y: 40)

            Button { withAnimation(.spring(response: 0.7, dampingFraction: 0.85)) { selected = nil; vinylOut = false } } label: {
                Text("← All albums").eyebrow().foregroundStyle(.white).padding(.vertical, 8).contentShape(Rectangle())
            }.buttonStyle(.plain).offset(x: heroX, y: 34)
        }
        .transition(.opacity)
    }
}

struct TrackRow: View {
    let index: Int
    let track: Track
    let playing: Bool
    @State private var over = false
    var body: some View {
        HStack(spacing: 14) {
            Group {
                if playing { Image(systemName: "waveform").foregroundStyle(Theme.accent) } else { Text(String(format: "%02d", index)).foregroundStyle(Color.white.opacity(0.4)) }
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
    static let parkedWidth: CGFloat = 196           // items beside an open album
    static let columnWidth: CGFloat = 232           // that column, including room for its scroll bar
    static let artWidth: CGFloat = 640              // the leaning art is rendered at this width and resized
    // The cover leans back 84° under its title bar, seen from three cover-widths away.
    private static let theta = 84.0 * Double.pi / 180
    private static let distance = 3.0
    static let farScale = CGFloat(distance / (distance + sin(theta)))
    static func artHeight(_ width: CGFloat) -> CGFloat { (width * CGFloat(cos(theta)) * farScale).rounded() }
}

/// One album in the tilted stack: just the leaning cover. Its name shows in the corner on hover.
struct ShelfItem: View {
    let album: Album
    let width: CGFloat
    let hovered: Bool
    let dimmed: Bool
    var body: some View {
        TiltedCover(id: album.id, path: album.tracks.first?.path, width: width)
            .scaleEffect(hovered ? (width < 300 ? 1.08 : 1.06) : 1)
            .brightness(hovered ? 0.08 : 0)
            .opacity(dimmed ? 0.3 : 1)
            .animation(.easeOut(duration: 0.18), value: hovered)
            .padding(.vertical, 3)               // no dead gap between neighbours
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
