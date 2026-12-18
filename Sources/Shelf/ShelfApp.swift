import SwiftUI
import AppKit

struct ShelfApp: App {
    @StateObject private var library = Library()
    @StateObject private var player = Player()
    @StateObject private var artwork = Artwork.shared
    @StateObject private var online = OnlineArt.shared

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(library).environmentObject(player)
                .environmentObject(artwork).environmentObject(online).environmentObject(player.clock)
                .frame(minWidth: 1120, minHeight: 720)
                .onAppear {
                    StatusMenu.shared.install(player: player) { [library, player, artwork, online] in
                        AnyView(MiniPlayerView().environmentObject(library).environmentObject(player)
                            .environmentObject(artwork).environmentObject(online).environmentObject(player.clock))
                    }
                    TouchBarLink.shared.start(player: player, art: artwork)
                    player.restore(from: library.tracks)
                    Snapshot.runIfRequested(library: library, player: player)
                }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1280, height: 800)
    }
}

enum Section: String, CaseIterable, Identifiable {
    case search = "Search", albums = "Albums", artists = "Artists", genres = "Genres", tracks = "Tracks", playlists = "Playlists", settings = "Settings"
    static let pages: [Section] = [.search, .albums, .artists, .genres, .tracks, .playlists]
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .search: return "magnifyingglass"
        case .albums: return "opticaldisc"
        case .artists: return "music.mic"
        case .genres: return "slider.vertical.3"
        case .tracks: return "waveform"
        case .playlists: return "music.note.list"
        case .settings: return "gearshape"
        }
    }
}

struct RootView: View {
    @EnvironmentObject var player: Player
    @EnvironmentObject var art: Artwork
    @State private var section: Section = Section(rawValue: ProcessInfo.processInfo.environment["SHELF_SECTION"] ?? "") ?? .albums
    @State private var showPlayer = false
    @State private var query = ""           // what is typed on the search page
    @State private var target: Jump?        // what the search asked the page to show
    @State private var visit = 0            // goes up so that the page starts afresh on that

    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            HStack(spacing: 0) {
                Sidebar(section: Binding(get: { section }, set: { target = nil; section = $0 })).zIndex(2)
                VStack(spacing: 0) {
                    GeometryReader { g in
                        Group {
                            switch section {
                            case .search: SearchView(query: $query, open: go)
                            case .albums: AlbumsView(start: target)
                            case .artists: ArtistsView(start: target)
                            case .genres: GenresView(start: target)
                            case .tracks: TracksView()
                            case .playlists: PlaylistsView()
                            case .settings: SettingsView()
                            }
                        }
                        .frame(width: g.size.width, height: g.size.height, alignment: .topLeading)
                        .clipped()
                        .contentShape(Rectangle())
                        .id(visit)
                    }
                    PlayerBar(open: { withAnimation(.easeInOut(duration: 0.35)) { showPlayer = true } }).zIndex(2)
                }
            }
            .opacity(showPlayer ? 0 : 1)
            .disabled(showPlayer)
            .allowsHitTesting(!showPlayer)
            if showPlayer {
                NowPlayingView(close: { withAnimation(.easeInOut(duration: 0.35)) { showPlayer = false } })
                .transition(.opacity)
                .zIndex(10)
            }
        }
        .preferredColorScheme(.dark)
        .environment(\.accent, playingAccent(player.current, art))
        .tint(playingAccent(player.current, art))
        .animation(.easeInOut(duration: 0.6), value: player.current?.albumID)
        .onChange(of: art.tick) { _ in }        // artwork arriving late recolours the accent
        .ignoresSafeArea()
        .onReceive(NotificationCenter.default.publisher(for: .openNowPlaying)) { _ in showPlayer = true }
        .background {
            Button("Find") { showPlayer = false; section = .search; visit += 1 }.keyboardShortcut("f").opacity(0).accessibilityHidden(true)
        }
    }

    private func go(_ jump: Jump) {
        switch jump { case .album: section = .albums; case .artist: section = .artists; case .genre: section = .genres }
        target = jump; visit += 1
    }
}
extension Notification.Name { static let openNowPlaying = Notification.Name("openNowPlaying") }

struct Sidebar: View {
    @Binding var section: Section
    @Environment(\.accent) private var accent
    @EnvironmentObject var library: Library
    @EnvironmentObject var art: Artwork

    var body: some View {
        VStack(spacing: 0) {
            Spacer().frame(height: 44)
            ForEach(Section.pages) { s in
                Button { section = s } label: {
                    VStack(spacing: 7) {
                        Image(systemName: s.icon).font(.system(size: 20, weight: section == s ? .bold : .regular))
                        Text(s.rawValue).font(.system(size: 9, weight: section == s ? .bold : .medium)).tracking(1.5).textCase(.uppercase)
                    }
                    .frame(width: 84).padding(.vertical, 16)
                    .foregroundStyle(section == s ? Color.white : Color.white.opacity(0.55))
                    .background(section == s ? Color.white.opacity(0.04) : Color.clear)
                    .overlay(alignment: .leading) { if section == s { Rectangle().fill(accent).frame(width: 2) } }
                    .contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
            Spacer()
            if library.scanning {
                Text("\(library.scanDone)/\(library.scanTotal)").font(.system(size: 9, design: .monospaced)).foregroundStyle(Theme.dim).padding(.bottom, 6)
            }
            if let made = art.progress {
                VStack(spacing: 3) { Text("Saving art"); Text(made) }
                    .font(.system(size: 9, design: .monospaced)).foregroundStyle(Theme.dim).padding(.bottom, 6)
            }
            Button { section = .settings } label: {
                Image(systemName: section == .settings ? "gearshape.fill" : "gearshape").font(.system(size: 18))
                    .foregroundStyle(section == .settings ? Color.white : Theme.dim)
                    .frame(width: 84, height: 52)
                    .overlay(alignment: .leading) { if section == .settings { Rectangle().fill(accent).frame(width: 2) } }
                    .contentShape(Rectangle())
            }.buttonStyle(.plain).padding(.bottom, 10).help("Settings")
        }
        .frame(width: 84)
        .background(Color(red: 0.05, green: 0.05, blue: 0.05))
        .overlay(alignment: .trailing) { Rectangle().fill(Theme.hair).frame(width: 1) }
        .contentShape(Rectangle())
    }
}

struct PlayerBar: View {
    @EnvironmentObject var player: Player
    @Environment(\.accent) private var accent
    var open: () -> Void
    var body: some View {
        HStack(spacing: 20) {
            Button(action: open) {
                HStack(spacing: 14) {
                    Group {
                        if let t = player.current { Cover(id: t.albumID, path: t.path) } else { Color.white.opacity(0.08) }
                    }.frame(width: 46, height: 46).clipped()
                    VStack(alignment: .leading, spacing: 3) {
                        Text(player.current?.title ?? "Nothing playing").font(.system(size: 13, weight: .bold)).lineLimit(1)
                        Text(player.current.map { $0.artist + " · " + $0.album } ?? "Pick an album").font(.system(size: 11)).foregroundStyle(Theme.dim).lineLimit(1)
                    }.frame(width: 200, alignment: .leading)
                }
                .contentShape(Rectangle())
            }.buttonStyle(.plain)
            PlayingActions(accent: accent)
            VStack(spacing: 4) {
                HStack(spacing: 14) {
                    ModeButton(kind: .shuffle)
                    Button { player.previous() } label: { Image(systemName: "backward.fill").frame(width: 34, height: 34).contentShape(Rectangle()) }
                    Button { player.toggle() } label: {
                        Image(systemName: player.isPlaying ? "pause.fill" : "play.fill").font(.system(size: 14)).foregroundStyle(.black)
                            .frame(width: 34, height: 34).background(Circle().fill(.white))
                    }
                    Button { player.next() } label: { Image(systemName: "forward.fill").frame(width: 34, height: 34).contentShape(Rectangle()) }
                    ModeButton(kind: .repeating)
                }.buttonStyle(.plain).font(.system(size: 16))
                BarTimeline()
            }.frame(maxWidth: .infinity)
            VStack(alignment: .trailing, spacing: 3) {
                Text(player.current?.formatLabel ?? "FLAC").font(.system(size: 10, weight: .medium)).tracking(1.4).textCase(.uppercase)
                    .padding(.horizontal, 8).padding(.vertical, 4).overlay(Rectangle().stroke(Color.white.opacity(0.3)))
                if player.current != nil { Text(player.outputLabel).font(.system(size: 9)).foregroundStyle(Theme.dim) }
            }.frame(width: 110, alignment: .trailing)
            HStack(spacing: 8) {
                Image(systemName: "speaker.wave.2").font(.system(size: 12)).foregroundStyle(Theme.dim)
                Slider(value: Binding(get: { Double(player.volume) }, set: { player.volume = Float($0) }), in: 0...1).frame(width: 84).controlSize(.mini)
            }
        }
        .padding(.horizontal, 28).frame(height: 72)
        .background(Theme.bar)
        .overlay(alignment: .top) { Rectangle().fill(Theme.hair).frame(height: 1) }
    }
}

struct BarTimeline: View {
    @EnvironmentObject var player: Player
    @EnvironmentObject var clock: PlaybackClock
    var body: some View {
        HStack(spacing: 10) {
            Text(Track.fmt(clock.position)).frame(width: 36, alignment: .trailing)
            Scrubber(value: player.progress) { player.seek(to: $0 * player.duration) }
            Text(Track.fmt(player.duration)).frame(width: 36, alignment: .leading)
        }.font(.system(size: 10, design: .monospaced)).foregroundStyle(Theme.dim).frame(maxWidth: 520)
    }
}
