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
            if let i = n.object as? Int, library.albums.indices.contains(i) { pointer.id = library.albums[i].id }
        }
        .onAppear {
            if case .album(let id) = start, let a = library.albums.first(where: { $0.id == id }) { pick(a) }
            if let n = ProcessInfo.processInfo.environment["SHELF_SELECT"], let i = Int(n), library.albums.indices.contains(i) { pick(library.albums[i]) }
            // The test driver can't move a real pointer, so it asks for a hover this way.
            if let n = ProcessInfo.processInfo.environment["SHELF_HOVER"], let i = Int(n), library.albums.indices.contains(i) { pointer.id = library.albums[i].id }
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
        let inside = CrateBox.rim + CrateBox.wall
        let record = width - 40 - 2 * inside - 52   // page margin, wood, and room around the sleeves
        return VStack(spacing: 12) {
            Text("Albums").eyebrow()
            ZStack(alignment: .bottom) {
                CrateBox()
                    .background(Rectangle().fill(Color.black).shadow(color: .black.opacity(0.75), radius: 26, y: 18))
                ScrollViewReader { proxy in
                BarScroll(inset: 6) {
                    CrateList(albums: albums, tabs: tabs, width: record, dimmed: selected?.id, pointer: pointer, pick: pick)
                    .padding(.top, 36).padding(.bottom, 30)     // room for the first one to come up
                    .frame(maxWidth: .infinity)
                }
                .onAppear {   // show the record the search picked
                    if case .album(let id) = start { DispatchQueue.main.async { proxy.scrollTo(id, anchor: .center) } }
                }
                }
                .padding(.horizontal, inside).padding(.top, CrateBox.rim).padding(.bottom, CrateBox.front - 8)
                // The walls shade whatever stands inside them. It covers the whole opening, flush with the
                // rim, so records come out of the shadow exactly where they leave the wood.
                ZStack {
                    VStack { LinearGradient(colors: [.black.opacity(0.92), .black.opacity(0.45), .clear], startPoint: .top, endPoint: .bottom).frame(height: 46); Spacer() }
                    HStack {
                        LinearGradient(colors: [.black.opacity(0.5), .clear], startPoint: .leading, endPoint: .trailing).frame(width: 30)
                        Spacer()
                        LinearGradient(colors: [.clear, .black.opacity(0.5)], startPoint: .leading, endPoint: .trailing).frame(width: 30)
                    }
                }
                .padding(.horizontal, CrateBox.rim).padding(.top, CrateBox.rim).padding(.bottom, CrateBox.front)
                .allowsHitTesting(false)
                CrateBox.Front()
                    .background(alignment: .top) {    // its shadow on the records behind
                        LinearGradient(colors: [.clear, .black.opacity(0.75)], startPoint: .top, endPoint: .bottom).frame(height: 26).offset(y: -26).padding(.horizontal, inside)
                    }
                    .allowsHitTesting(false)
            }
        }
        .padding(.leading, 24).padding(.trailing, 16).padding(.top, 24).padding(.bottom, 20)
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

/// The records, front of the crate last. The one under the pointer is looked at the way it is in a real
/// crate: it rises a little and everything in front of it tips forward, so nothing passes through anything.
struct CrateList: View {
    let albums: [Album]
    let tabs: [String: Int]
    let width: CGFloat
    let dimmed: String?
    @ObservedObject var pointer: CrateHover
    let pick: (Album) -> Void
    var body: some View {
        let looking = albums.firstIndex { $0.id == pointer.id } ?? albums.count
        return LazyVStack(spacing: -Shelf.overlap) {       // each sleeve rests on the one behind it
            ForEach(Array(albums.enumerated()), id: \.element.id) { i, a in
                let over = pointer.id == a.id
                // a record with nothing lying on its lower half can be clicked anywhere
                let uncovered = i + 1 == albums.count || tabs[albums[i + 1].id] != nil
                CrateRow(album: a, width: width, slot: tabs[a.id], uncovered: uncovered, over: over, parted: i > looking, dimmed: dimmed == a.id,
                         hover: { inside in pointer.id = inside ? a.id : (pointer.id == a.id ? nil : pointer.id) },
                         pick: { pick(a) })
                    .equatable()                    // only the two rows the pointer moved between redraw
                    .id(a.id)
            }
        }
    }
}

/// One record and, in front of an artist's first one, their name tag.
struct CrateRow: View, Equatable {
    let album: Album
    let width: CGFloat
    let slot: Int?                      // which of the three tag positions, if it has a tag
    let uncovered: Bool
    let over: Bool
    let parted: Bool                    // in front of the record being looked at
    let dimmed: Bool
    let hover: (Bool) -> Void
    let pick: () -> Void
    nonisolated static func == (a: CrateRow, b: CrateRow) -> Bool {
        a.album == b.album && a.width == b.width && a.slot == b.slot && a.uncovered == b.uncovered && a.over == b.over && a.parted == b.parted && a.dimmed == b.dimmed
    }
    var body: some View {
        VStack(spacing: -4) {
            if let slot {
                Divider3D(name: album.artist)
                    .frame(width: width, alignment: [Alignment.leading, .center, .trailing][slot])
                    .modifier(Lean(width: width))
                    .frame(height: Lean.height(Divider3D.height, width: width), alignment: .top)
                    .offset(y: over ? -ShelfItem.lift : parted ? Shelf.part : 0)     // the tag moves with its record
                    .animation(Shelf.pop, value: over)
                    .animation(Shelf.pop, value: parted)
                    .allowsHitTesting(false)
                    .padding(.top, 14)
                    .zIndex(1)
            }
            // Only the strip that shows takes the pointer, and it stays put while the sleeves move,
            // so running down the crate flips through them one by one.
            ShelfItem(album: album, width: width, hovered: over, dimmed: dimmed)
                .offset(y: parted ? Shelf.part : 0)
                .animation(Shelf.pop, value: parted)
                .allowsHitTesting(false)
                .overlay(alignment: .top) {
                    Button(action: pick) { Color.clear.contentShape(Rectangle()) }
                        .buttonStyle(.plain)
                        .frame(height: Shelf.artHeight(width) + 2 - (uncovered ? 0 : Shelf.overlap))
                        .onHover(perform: hover)
                        .accessibilityLabel("\(album.title) by \(album.artist)")
                }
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

enum Wood {
    static let fill = LinearGradient(colors: [Color(red: 0.34, green: 0.21, blue: 0.13), Color(red: 0.22, green: 0.13, blue: 0.08), Color(red: 0.29, green: 0.17, blue: 0.1)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing)
}

/// Lays something flat back at the same angle as the records, seen from the same distance.
struct Lean: GeometryEffect {
    let width: CGFloat          // of a record: it sets the middle and how far away the eye is

    func effectValue(size: CGSize) -> ProjectionTransform {
        let far = width * Shelf.distance, s = CGFloat(sin(Shelf.theta)) / far
        var m = ProjectionTransform()
        m.m21 = width / 2 * s; m.m22 = CGFloat(cos(Shelf.theta)); m.m23 = s
        return m
    }
    /// How tall something `flat` points high looks once laid back.
    static func height(_ flat: CGFloat, width: CGFloat) -> CGFloat {
        flat * CGFloat(cos(Shelf.theta)) / (1 + flat * CGFloat(sin(Shelf.theta)) / (width * Shelf.distance))
    }
}

/// The name plate on a walnut stub that splits one artist's records from the next.
/// Drawn standing up, with tall lettering, so it reads once it has been laid back.
struct Divider3D: View {
    static let plate: CGFloat = 60, stub: CGFloat = 26
    static let height = plate + stub
    let name: String
    var body: some View {
        VStack(spacing: 0) {
            Text(name)
                .font(.system(size: 21, weight: .heavy)).fontWidth(.condensed).textCase(.uppercase).lineLimit(1)
                .foregroundStyle(Color.black.opacity(0.85))
                .scaleEffect(x: 1, y: 2.1)
                .padding(.horizontal, 16).frame(minWidth: 110, maxWidth: 300).fixedSize(horizontal: true, vertical: false)
                .frame(height: Self.plate)
                .background(LinearGradient(colors: [Color(white: 0.93), Color(white: 0.72)], startPoint: .top, endPoint: .bottom))
                .clipShape(RoundedRectangle(cornerRadius: 3))
            Rectangle().fill(Wood.fill).frame(width: 90, height: Self.stub)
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
    var body: some View {
        VStack(spacing: 0) {
            Rectangle().fill(Color(red: 0.86, green: 0.83, blue: 0.77)).frame(width: width, height: 2)
            TiltedCover(id: album.id, path: album.tracks.first?.path, width: width)
        }
        .background(alignment: .top) {
            LinearGradient(colors: [.clear, .black.opacity(0.6)], startPoint: .top, endPoint: .bottom).frame(height: 8).offset(y: -8)
        }
        .brightness(dimmed ? -0.45 : hovered ? 0.1 : 0)   // darkened, not see-through: sleeves overlap
        .background {   // falls on the record behind; only the raised one pays for a blur
            if hovered {
                Trapezoid(farScale: Shelf.farScale).fill(Color.black.opacity(0.85)).blur(radius: 9).offset(y: -9)
                    .transition(.opacity)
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
