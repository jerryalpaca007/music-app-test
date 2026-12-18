import SwiftUI

struct AlbumsView: View {
    var start: Jump? = nil
    @EnvironmentObject var library: Library
    @EnvironmentObject var player: Player
    @EnvironmentObject var art: Artwork
    @State private var selected: Album?
    @State private var expanded: Album?      // the pulled record opened out over the page
    @State private var pointer = CrateHover()     // held but not watched here: hovering mustn't redraw the page
    @State private var vinylOut = false
    @State private var heroIn = false
    @State private var page = AlbumsView.lastPage    // which box is on show
    @State private var forward = true                // which way the last box change went
    @Environment(\.isEnabled) private var enabled
    private static var lastPage = 0
    static let perBox = 20

    private var boxes: Int { max(1, (library.albums.count + Self.perBox - 1) / Self.perBox) }
    /// Gets the covers of this box and the ones either side ready, so turning to them draws at once.
    private func warm(_ p: Int) {
        let all = library.albums
        let from = max(0, (p - 1) * Self.perBox), to = min(all.count, (p + 2) * Self.perBox)
        guard from < to else { return }
        for a in all[from..<to] { _ = art.leaned(id: a.id, path: a.tracks.first?.path) }
    }

    private func turn(to p: Int) {
        let p = min(boxes - 1, max(0, p))
        guard p != page else { return }
        forward = p > page
        pointer.id = nil
        Self.lastPage = p
        withAnimation(.easeInOut(duration: 0.3)) { page = p }
    }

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
                CrateNameTag(pointer: pointer, albums: library.albums, width: max(200, geo.size.width - crateWidth - 90))
                    .frame(width: geo.size.width, height: geo.size.height, alignment: .bottomTrailing)
                    .allowsHitTesting(false)
                if let a = expanded {
                    AlbumPage(album: a, back: "Crate") { withAnimation(.easeInOut(duration: 0.3)) { expanded = nil } }
                        .transition(.opacity)
                }
            }
        }
        .clipped()
        // the test driver's "bench hover" sweeps the pointer's record with this
        .onReceive(NotificationCenter.default.publisher(for: .init("benchHover"))) { n in
            let i = page * Self.perBox + ((n.object as? Int) ?? 0) % Self.perBox
            if library.albums.indices.contains(i) { pointer.id = library.albums[i].id }
        }
        .onAppear {
            if case .album(let id) = start, let i = library.albums.firstIndex(where: { $0.id == id }) { page = i / Self.perBox; pick(library.albums[i]) }
            if let n = ProcessInfo.processInfo.environment["SHELF_SELECT"], let i = Int(n), library.albums.indices.contains(i) { page = i / Self.perBox; pick(library.albums[i]) }
            // The test driver can't move a real pointer, so it asks for a hover this way.
            if let n = ProcessInfo.processInfo.environment["SHELF_HOVER"], let i = Int(n), library.albums.indices.contains(i) { page = i / Self.perBox; pointer.id = library.albums[i].id }
            page = min(page, boxes - 1)
        }
    }

    /// One box of twenty records at a time. Swipe, use the arrows, or pick a square to change box.
    func crate(width: CGFloat) -> some View {
        let albums = library.albums
        let p = min(page, boxes - 1)
        let here = Array(albums.dropFirst(p * Self.perBox).prefix(Self.perBox))
        let style = CrateStyle.of(p)
        let first = here.first?.artist ?? "", last = here.last?.artist ?? ""
        let span = (first == last ? first : "\(first) – \(last)").uppercased()
        return VStack(spacing: 10) {
            HStack(spacing: 10) {
                arrow("chevron.left", on: p > 0) { turn(to: p - 1) }.keyboardShortcut(.leftArrow, modifiers: [])
                VStack(spacing: 3) {
                    Text("Albums · Box \(p + 1) of \(boxes)").eyebrow()
                    Text(style.name).font(.system(size: 9, design: .monospaced)).foregroundStyle(Theme.dim).textCase(.uppercase)
                }.frame(maxWidth: .infinity)
                arrow("chevron.right", on: p < boxes - 1) { turn(to: p + 1) }.keyboardShortcut(.rightArrow, modifiers: [])
            }
            ZStack {
                if !here.isEmpty {
                    CrateContents(albums: here, style: style, label: span, box: "BOX \(p + 1) · \(here.count) RECORDS",
                                  dimmed: selected?.id, pointer: pointer, pick: pick)
                        .id(p)
                        .transition(.asymmetric(insertion: .move(edge: forward ? .trailing : .leading).combined(with: .opacity),
                                                removal: .move(edge: forward ? .leading : .trailing).combined(with: .opacity)))
                }
            }
            // the shadow is cast by a still shape behind, not worked out afresh from the sliding box
            .background(CrateOutline().fill(Color.black).shadow(color: .black.opacity(0.7), radius: 22, y: 16))
            .background(TrackpadSwipe(active: enabled && expanded == nil, flick: { turn(to: page + $0) }))
            .onAppear { warm(p) }
            .onChange(of: p) { _, p in warm(p) }
            if boxes > 1 {
                HStack(spacing: 4) {
                    ForEach(0..<boxes, id: \.self) { i in
                        Button { turn(to: i) } label: {
                            Rectangle().fill(CrateStyle.of(i).color).frame(maxWidth: 18, minHeight: 10, maxHeight: 10)
                                .overlay(Rectangle().stroke(Color.white.opacity(i == p ? 1 : 0.15), lineWidth: i == p ? 2 : 1))
                                .padding(.vertical, 4).contentShape(Rectangle())
                        }.buttonStyle(.plain).help("Box \(i + 1)")
                    }
                }
            }
        }
        .padding(.leading, 24).padding(.trailing, 16).padding(.top, 20).padding(.bottom, 10)
    }

    private func arrow(_ icon: String, on: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 12, weight: .bold)).frame(width: 34, height: 30)
                .overlay(Rectangle().stroke(Color.white.opacity(0.3))).contentShape(Rectangle())
        }.buttonStyle(.plain).opacity(on ? 1 : 0.3).disabled(!on || expanded != nil)
    }

    /// The square: empty until a record is pulled, then its cover, with the tracklist underneath.
    func pane(width: CGFloat, height: CGFloat) -> some View {
        let slide: CGFloat = 0.4                       // how far the record comes out of its sleeve
        let side = max(200, min(420, height * 0.52, (width - 72) / (1 + slide)))
        let column = side * (1 + slide)
        return BarScroll {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text(selected == nil ? "Turntable" : "Selected").eyebrow()
                    Spacer()
                    if let a = selected {
                        Button { open(a) } label: { Text("⤢ Expand").eyebrow().foregroundStyle(.white).contentShape(Rectangle()) }
                            .buttonStyle(.plain).padding(.trailing, 14)
                        Button { withAnimation(.easeInOut(duration: 0.3)) { selected = nil; vinylOut = false } } label: {
                            Text("✕ Put it back").eyebrow().foregroundStyle(.white).contentShape(Rectangle())
                        }.buttonStyle(.plain).keyboardShortcut(.cancelAction).disabled(expanded != nil)     // esc closes the open album first
                    }
                }
                .frame(height: 18).padding(.bottom, 14)

                ZStack(alignment: .topLeading) {
                    if let a = selected {
                        VinylDisc(album: a, size: side - 20)
                            .offset(x: 10 + (vinylOut ? side * slide : 0), y: 10)
                            .id(a.id)
                    }
                    CrateSquare(selected: selected, albums: library.albums, heroIn: heroIn, pointer: pointer)
                    .frame(width: side, height: side).clipped()
                    .overlay(Rectangle().stroke(Color.white.opacity(selected == nil ? 0.22 : 0.1)).allowsHitTesting(false))
                    .shadow(color: .black.opacity(selected == nil ? 0 : 0.6), radius: 26, y: 18)
                    .contentShape(Rectangle())
                    .onTapGesture { if let a = selected { open(a) } }
                    .help(selected == nil ? "" : "Open this album")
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

    var glow: some View {
        let c: Color = selected.map { AccentStore.color(id: $0.id, image: art.image(for: $0)) } ?? .white
        return RadialGradient(colors: [c.opacity(selected == nil ? 0.06 : 0.26), .clear], center: UnitPoint(x: 0.75, y: 0.35), startRadius: 0, endRadius: 560)
            .allowsHitTesting(false).animation(.easeInOut(duration: 0.8), value: selected?.id)
    }

    func open(_ a: Album) { withAnimation(.easeInOut(duration: 0.3)) { expanded = a } }

    func pick(_ a: Album) {
        vinylOut = false; heroIn = false
        selected = a
        DispatchQueue.main.async {
            withAnimation(.spring(response: 0.55, dampingFraction: 0.75)) { heroIn = true }
            withAnimation(.spring(response: 0.9, dampingFraction: 0.8).delay(0.35)) { vinylOut = true }
        }
    }
}

/// Which record the pointer is over. Only the views that show it watch this.
@MainActor
final class CrateHover: ObservableObject {
    @Published var id: String?
}

/// A box with its records standing in it, the front one lowest. Every record keeps its place; the one
/// under the pointer is drawn up out of the box, behind those in front of it, as in a real crate.
struct CrateContents: View {
    let albums: [Album]
    let style: CrateStyle
    let label: String
    let box: String
    let dimmed: String?
    @ObservedObject var pointer: CrateHover
    let pick: (Album) -> Void

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width - 2 * (CrateBox.rim + CrateBox.wall) - 16
            let art = Shelf.artHeight(width)
            let top = CrateBox.rim + CrateBox.back - 12
            // the last of twenty shows about half of itself above the front
            let pitch = max(12, (geo.size.height - CrateBox.front - art * 0.5 - top) / CGFloat(AlbumsView.perBox - 1))
            var count: [String: Int] = [:]
            for a in albums { count[a.artist, default: 0] += 1 }
            var tabs: [String: Int] = [:]           // album id -> which of the three tab positions
            var placed = 0
            for (i, a) in albums.enumerated() where count[a.artist, default: 0] > 1 && (i == 0 || albums[i - 1].artist != a.artist) {
                tabs[a.id] = placed % 3; placed += 1
            }
            return ZStack(alignment: .top) {
                CrateBox(style: style)
                ForEach(Array(albums.enumerated()), id: \.element.id) { i, a in
                    let over = pointer.id == a.id
                    // the ones at the back rise less, so their tags stay clear of the heading
                    let lift = min(64, max(20, art - pitch - 12), top + CGFloat(i) * pitch - 14)
                    ShelfItem(album: a, width: width, hovered: over, dimmed: dimmed == a.id,
                              tab: tabs[a.id].map { (a.artist, $0) })
                    .offset(y: top + CGFloat(i) * pitch - (over ? lift - ShelfItem.lift : 0))
                    .animation(Shelf.pop, value: over)
                    .allowsHitTesting(false)
                }
                // shade where the records go down into the box
                LinearGradient(colors: [.clear, .black.opacity(0.7)], startPoint: .top, endPoint: .bottom)
                    .frame(height: 34).padding(.horizontal, CrateBox.rim + CrateBox.wall)
                    .offset(y: geo.size.height - CrateBox.front - 34).allowsHitTesting(false)
                CrateBox.Front(style: style, label: label, box: box)
                    .offset(y: geo.size.height - CrateBox.front).allowsHitTesting(false)
                // Only the strip that shows takes the pointer, and it stays put while a record rises,
                // so running down the box flips through them one by one.
                ForEach(Array(albums.enumerated()), id: \.element.id) { i, a in
                    let tall = i == albums.count - 1 ? max(pitch, min(art, geo.size.height - CrateBox.front - top - CGFloat(i) * pitch)) : pitch
                    Button { pick(a) } label: { Color.clear.contentShape(Rectangle()) }
                        .buttonStyle(.plain)
                        .frame(width: width, height: tall)
                        .onHover { inside in pointer.id = inside ? a.id : (pointer.id == a.id ? nil : pointer.id) }
                        .accessibilityLabel("\(a.title) by \(a.artist)")
                        .offset(y: top + CGFloat(i) * pitch)
                }
                // a tag belongs to the record it is on, though it stands over the one behind
                ForEach(Array(albums.enumerated()), id: \.element.id) { i, a in
                    if let slot = tabs[a.id] {
                        Button { pick(a) } label: { Color.clear.contentShape(Rectangle()) }
                            .buttonStyle(.plain)
                            .frame(width: width * 0.3, height: ShelfItem.tabHeight)
                            .onHover { inside in pointer.id = inside ? a.id : (pointer.id == a.id ? nil : pointer.id) }
                            .frame(width: width - 24, alignment: ShelfItem.tabSpot(slot))
                            .offset(y: top + CGFloat(i) * pitch - ShelfItem.tabHeight)
                            .accessibilityHidden(true)
                    }
                }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
        }
    }
}

/// The square above the tracklist: the pulled record's cover, or a preview of the hovered one.
struct CrateSquare: View {
    let selected: Album?
    let albums: [Album]
    let heroIn: Bool
    @ObservedObject var pointer: CrateHover
    var body: some View {
        ZStack {
            Rectangle().fill(Color.white.opacity(0.025))
            if let a = selected ?? albums.first(where: { $0.id == pointer.id }) {
                // the preview uses the small picture, so sweeping across the crate decodes nothing
                Cover(id: a.id, path: a.tracks.first?.path, large: selected != nil)
                    .overlay { if selected != nil, let t = a.tracks.first { MotionCover(track: t) } }
                    .opacity(selected == nil ? 0.55 : 1)
                    .scaleEffect(selected != nil && !heroIn ? 1.12 : 1)
            }
        }
    }
}

/// The hovered record's title and artist, in the bottom corner.
struct CrateNameTag: View {
    @ObservedObject var pointer: CrateHover
    let albums: [Album]
    let width: CGFloat
    var body: some View {
        if let a = albums.first(where: { $0.id == pointer.id }) {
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
        .contextMenu { TrackMenu(track: track) }
    }
}

enum Shelf {
    static let overlap: CGFloat = 46                // how far each record sits under the next
    static let pop = Animation.spring(response: 0.3, dampingFraction: 0.72)
    static let part: CGFloat = 40                   // how far the records in front tip out of the way
    static let artWidth: CGFloat = 640              // the leaning art is rendered at this width and resized
    // The cover leans back 72° under its title bar (90° would be flat), seen from three cover-widths away.
    static let theta = 72.0 * Double.pi / 180
    static let distance = 3.0
    static let farScale = CGFloat(distance / (distance + sin(theta)))
    static func artHeight(_ width: CGFloat) -> CGFloat { (width * CGFloat(cos(theta)) * farScale).rounded() }
}

/// One record in the crate: the leaning cover with the pale edge of its sleeve.
struct ShelfItem: View {
    static let lift: CGFloat = 14
    let album: Album
    let width: CGFloat
    let hovered: Bool
    let dimmed: Bool
    var tab: (name: String, slot: Int)? = nil       // the divider tag stuck to its top edge

    static let tabHeight: CGFloat = 15
    static func tabSpot(_ slot: Int) -> Alignment { [Alignment.leading, .center, .trailing][slot] }

    var body: some View {
        VStack(spacing: 0) {
            Rectangle().fill(Color(red: 0.86, green: 0.83, blue: 0.77)).frame(width: width, height: 2)
            TiltedCover(id: album.id, path: album.tracks.first?.path, width: width)
        }
        .background(alignment: .top) {
            LinearGradient(colors: [.clear, .black.opacity(0.6)], startPoint: .top, endPoint: .bottom).frame(height: 8).offset(y: -8)
        }
        .brightness(dimmed ? -0.45 : hovered ? 0.14 : 0.07)   // darkened, not see-through: sleeves overlap
        .background {   // falls on the record behind; only the raised one pays for a blur
            if hovered {
                Trapezoid(farScale: Shelf.farScale).fill(Color.black.opacity(0.85)).blur(radius: 9).offset(y: -9)
                    .transition(.opacity)
            }
        }
        .overlay(alignment: .top) {
            if let tab {
                Text(tab.name).font(.system(size: 9, weight: .heavy)).textCase(.uppercase).lineLimit(1)
                    .foregroundStyle(Color.black.opacity(0.88))
                    .padding(.horizontal, 8).frame(width: width * 0.3, height: Self.tabHeight)
                    .background(Color(red: 0.86, green: 0.83, blue: 0.77))     // the same card as the sleeve's edge
                    .frame(width: width - 24, alignment: Self.tabSpot(tab.slot))
                    .offset(y: -Self.tabHeight)
            }
        }
        .scaleEffect(hovered ? 1.05 : 1)                // nearer the eye
        .offset(y: hovered ? -Self.lift : 0)            // pulled up out of the crate
        .animation(Shelf.pop, value: hovered)
    }
}

/// Grooves, a label made from the cover, and the spindle hole.
struct VinylFace: View {
    let id: String
    let path: String?
    let size: CGFloat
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
            Cover(id: id, path: path).frame(width: size * 0.36, height: size * 0.36).clipShape(Circle())
            Circle().fill(Color(white: 0.04)).frame(width: size * 0.035, height: size * 0.035)
        }
        .frame(width: size, height: size)
    }
}

struct VinylDisc: View {
    let album: Album
    let size: CGFloat
    @State private var angle = 0.0
    @AppStorage("animateArt") private var animate = true
    var body: some View {
        VinylFace(id: album.id, path: album.tracks.first?.path, size: size)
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
            if let img = art.leaned(id: id, path: path) {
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
