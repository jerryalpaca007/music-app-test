import SwiftUI
import AppKit

struct Playlist: Identifiable, Codable, Hashable {
    var id: String
    var name: String
    var paths: [String]          // songs, by file, in play order
    var made: Date
}

/// The user's playlists. Kept beside the library index; songs are remembered by file, so a
/// rescan or a change of tags doesn't lose them, and a file that has gone is simply skipped.
@MainActor
final class Playlists: ObservableObject {
    static let shared = Playlists()
    static let likedID = "liked"     // the heart list: kept by Favorites, shown among the playlists
    @Published private(set) var all: [Playlist]
    private var file: URL { Library.supportDir.appendingPathComponent("playlists.json") }

    init() {
        let f = Library.supportDir.appendingPathComponent("playlists.json")
        let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
        all = (try? Data(contentsOf: f)).flatMap { try? dec.decode([Playlist].self, from: $0) } ?? []
    }

    private func save() {
        guard !Snapshot.testing else { return }
        let enc = JSONEncoder(); enc.dateEncodingStrategy = .iso8601
        try? enc.encode(all).write(to: file, options: .atomic)
    }
    private func change(_ id: String, _ edit: (inout Playlist) -> Void) {
        guard let i = all.firstIndex(where: { $0.id == id }) else { return }
        edit(&all[i]); save()
    }

    @discardableResult
    func create(_ name: String? = nil, with tracks: [Track] = []) -> Playlist {
        let taken = Set(all.map(\.name))
        var n = all.count + 1
        while taken.contains("Playlist \(n)") { n += 1 }
        let p = Playlist(id: UUID().uuidString, name: name ?? "Playlist \(n)", paths: Playlists.unique(tracks.map(\.path)), made: Date())
        all.append(p); save()
        return p
    }
    func rename(_ id: String, to name: String) {
        let t = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        change(id) { $0.name = t }
    }
    func delete(_ id: String) { all.removeAll { $0.id == id }; save() }

    /// Songs already in the playlist are left where they are.
    func add(_ tracks: [Track], to id: String) {
        change(id) { p in
            let have = Set(p.paths)
            p.paths += Playlists.unique(tracks.map(\.path)).filter { !have.contains($0) }
        }
    }
    func remove(_ path: String, from id: String) { change(id) { $0.paths.removeAll { $0 == path } } }
    func move(_ path: String, in id: String, by step: Int) {
        change(id) { p in
            guard let i = p.paths.firstIndex(of: path), p.paths.indices.contains(i + step) else { return }
            p.paths.swapAt(i, i + step)
        }
    }
    func contains(_ path: String, in id: String) -> Bool { all.first { $0.id == id }?.paths.contains(path) ?? false }

    private static func unique(_ paths: [String]) -> [String] { var seen = Set<String>(); return paths.filter { seen.insert($0).inserted } }
}

/// The choices themselves: Liked songs, a new playlist, then each playlist.
struct PlaylistChoices: View {
    let tracks: [Track]
    @ObservedObject private var store = Playlists.shared
    @ObservedObject private var favorites = Favorites.shared
    var body: some View {
        Button("Liked songs") { tracks.filter { !favorites.paths.contains($0.path) }.forEach(favorites.toggle) }
        Button("New playlist") { store.create(with: tracks) }
        if !store.all.isEmpty {
            Divider()
            ForEach(store.all) { p in Button(p.name) { store.add(tracks, to: p.id) } }
        }
    }
}

/// "Add to playlist" as a submenu, for a right-click menu or a More menu.
struct AddToPlaylistMenu: View {
    let tracks: [Track]
    var title = "Add to playlist"
    var body: some View { Menu(title) { PlaylistChoices(tracks: tracks) } }
}

/// What a right-click on a song offers. Inside a playlist it can also take the song out or move it.
struct TrackMenu: View {
    let track: Track
    var playlist: String?
    @ObservedObject private var store = Playlists.shared
    @ObservedObject private var favorites = Favorites.shared
    var body: some View {
        Button(favorites.paths.contains(track.path) ? "Remove from Liked songs" : "Add to Liked songs") { favorites.toggle(track) }
        AddToPlaylistMenu(tracks: [track])
        if let playlist, playlist != Playlists.likedID {
            Divider()
            Button("Move up") { store.move(track.path, in: playlist, by: -1) }
            Button("Move down") { store.move(track.path, in: playlist, by: 1) }
            Button("Remove from this playlist") { store.remove(track.path, from: playlist) }
        }
    }
}

/// The heart and the plus at the end of a song row. Both are dim until the pointer is on the row; the heart stays lit once liked.
struct RowActions: View {
    let track: Track
    let accent: Color
    let over: Bool
    @ObservedObject private var favorites = Favorites.shared
    var body: some View {
        let liked = favorites.paths.contains(track.path)
        HStack(spacing: 2) {
            Image(systemName: liked ? "heart.fill" : "heart").font(.system(size: 12))
                .foregroundStyle(liked ? accent : Color.white.opacity(0.7))
                .frame(width: 30, height: 30).contentShape(Rectangle())
                .opacity(liked || over ? 1 : 0.4)
                .onTapGesture { favorites.toggle(track) }
                .help(liked ? "Remove from Liked songs" : "Add to Liked songs")
            Menu { PlaylistChoices(tracks: [track]) } label: {
                Image(systemName: "plus").font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.white.opacity(0.7))
                    .frame(width: 30, height: 30).contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            .opacity(over ? 1 : 0.4).help("Add to playlist")
            TrackCardButton(track: track, lit: over)
        }
    }
}

/// Up to four different covers from the songs, in a square; one cover fills it.
struct PlaylistCover: View {
    let tracks: [Track]
    var body: some View {
        var seen = Set<String>()
        let firsts = Array(tracks.filter { seen.insert($0.albumID).inserted }.prefix(4))
        GeometryReader { g in
            let w = g.size.width, h = (w - 1) / 2
            Group {
                if firsts.count >= 4 {
                    VStack(spacing: 1) {
                        ForEach(0..<2, id: \.self) { r in
                            HStack(spacing: 1) { ForEach(0..<2, id: \.self) { c in cell(firsts[r * 2 + c], h) } }
                        }
                    }
                } else if let t = firsts.first {
                    cell(t, w)
                } else {
                    ZStack { Color.white.opacity(0.06); Image(systemName: "music.note.list").font(.system(size: 22)).foregroundStyle(Theme.dim) }
                }
            }
            .frame(width: w, height: w)
        }
        .aspectRatio(1, contentMode: .fit)
        .background(Color.black).clipped()
        .overlay(Rectangle().stroke(Color.white.opacity(0.14)))
    }
    private func cell(_ t: Track, _ side: CGFloat) -> some View { Cover(id: t.albumID, path: t.path).frame(width: side, height: side).clipped() }
}

struct PlaylistsView: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var player: Player
    @EnvironmentObject var art: Artwork
    @ObservedObject private var store = Playlists.shared
    @State private var selected: String?
    @State private var renaming = false
    @State private var draft = ""
    @State private var deleting = false
    @FocusState private var typing: Bool

    @ObservedObject private var favorites = Favorites.shared
    private var liked: Playlist {
        let order = library.tracks.filter { favorites.paths.contains($0.path) }
            .sorted { ($0.albumArtist.lowercased(), $0.album.lowercased(), $0.discNo, $0.trackNo) < ($1.albumArtist.lowercased(), $1.album.lowercased(), $1.discNo, $1.trackNo) }
        return Playlist(id: Playlists.likedID, name: "Liked songs", paths: order.map(\.path), made: .distantPast)
    }
    private var everything: [Playlist] { [liked] + store.all }
    private var current: Playlist? { everything.first { $0.id == selected } ?? everything.first }
    private func songs(_ p: Playlist) -> [Track] {
        let by = Dictionary(library.tracks.map { ($0.path, $0) }, uniquingKeysWith: { a, _ in a })
        return p.paths.compactMap { by[$0] }
    }

    var body: some View {
        HStack(spacing: 0) {
            sidebar.frame(width: 300)
            Rectangle().fill(Theme.hair).frame(width: 1)
            if let p = current { detail(p) }
        }
        .confirmationDialog("Delete “\(current?.name ?? "")”?", isPresented: $deleting) {
            Button("Delete playlist", role: .destructive) { if let p = current { store.delete(p.id); selected = nil } }
        } message: { Text("The songs stay in your library.") }
        .onAppear { if let n = ProcessInfo.processInfo.environment["SHELF_PLAYLIST"], let i = Int(n), store.all.indices.contains(i) { selected = store.all[i].id } }
    }

    // MARK: list of playlists
    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Playlists").eyebrow()
                Spacer()
                chip("+ New", on: false) { let p = store.create(); selected = p.id; startRename(p) }
            }.padding(.horizontal, 24).padding(.top, 26).padding(.bottom, 16)
            BarScroll(inset: 0) {
                LazyVStack(spacing: 0) {
                    ForEach(everything) { p in row(p) }
                }
            }
        }
    }

    private func row(_ p: Playlist) -> some View {
        let on = p.id == current?.id
        let s = songs(p)
        return Button { selected = p.id; renaming = false } label: {
            HStack(spacing: 14) {
                cover(p, s).frame(width: 52, height: 52)
                VStack(alignment: .leading, spacing: 4) {
                    Text(p.name).font(.system(size: 12, weight: on ? .bold : .medium, design: .monospaced)).textCase(.uppercase).lineLimit(1)
                    Text("\(s.count) song\(s.count == 1 ? "" : "s")").font(.system(size: 10, design: .monospaced)).foregroundStyle(Theme.dim).textCase(.uppercase)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 24).frame(height: 72)
            .background(on ? Color.white.opacity(0.05) : Color.clear)
            .overlay(alignment: .leading) { if on { Rectangle().fill(playingAccent(player.current, art)).frame(width: 2) } }
            .overlay(alignment: .bottom) { Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("Play") { play(p, shuffled: false) }
            if p.id != Playlists.likedID {
                Button("Rename") { selected = p.id; startRename(p) }
                Divider()
                Button("Delete", role: .destructive) { selected = p.id; deleting = true }
            }
        }
    }

    // MARK: one playlist
    private func detail(_ p: Playlist) -> some View {
        let list = songs(p)
        let lead = list.first { $0.id == player.current?.id } ?? list.first
        let accent: Color = lead.map { AccentStore.color(id: $0.albumID, image: art.image(for: $0)) } ?? Theme.idle
        let minutes = Int((list.reduce(0) { $0 + $1.duration } / 60).rounded())
        return ZStack(alignment: .topLeading) {
            RadialGradient(colors: [accent.opacity(0.2), .clear], center: UnitPoint(x: 0.85, y: 0.1), startRadius: 0, endRadius: 560).allowsHitTesting(false)
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .bottom, spacing: 26) {
                    cover(p, list).frame(width: 150, height: 150).shadow(color: .black.opacity(0.5), radius: 18, y: 10)
                    VStack(alignment: .leading, spacing: 10) {
                        Text(p.id == Playlists.likedID ? "Your hearts" : "Playlist").eyebrow()
                        if renaming && p.id != Playlists.likedID {
                            TextField("Name", text: $draft)
                                .textFieldStyle(.plain).font(.system(size: 40, weight: .heavy)).textCase(.uppercase)
                                .focused($typing).onSubmit { commitRename(p) }.onExitCommand { renaming = false }
                                .padding(.bottom, 2).overlay(alignment: .bottom) { Rectangle().fill(accent).frame(height: 2) }
                        } else {
                            Text(p.name).font(.system(size: 40, weight: .heavy)).textCase(.uppercase).lineLimit(2).minimumScaleFactor(0.4)
                        }
                        Text("\(list.count) song\(list.count == 1 ? "" : "s") · \(minutes) min").font(.system(size: 12, design: .monospaced)).textCase(.uppercase).foregroundStyle(accent)
                    }
                    Spacer(minLength: 0)
                }
                HStack(spacing: 8) {
                    if !list.isEmpty {
                        chip("▶ Play", on: true) { play(p, shuffled: false) }
                        chip("Shuffle", on: false) { play(p, shuffled: true) }
                    }
                    Spacer()
                    if p.id != Playlists.likedID {
                        if renaming { chip("Done", on: true) { commitRename(p) } } else { chip("Rename", on: false) { startRename(p) } }
                        chip("Delete", on: false) { deleting = true }
                    }
                }.padding(.top, 20).padding(.bottom, 14)
                if list.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Nothing in here yet").font(.system(size: 14, weight: .semibold))
                        Text(p.id == Playlists.likedID ? "Tap the heart on any song to keep it here." : "Use the + on a song, or More on an album, to add songs.")
                            .font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.dim)
                    }.padding(.top, 30)
                    Spacer()
                } else {
                    BarScroll(inset: 16) {
                        LazyVStack(spacing: 0) {
                            ForEach(Array(list.enumerated()), id: \.element.id) { i, t in
                                Button { player.play(list, at: i) } label: {
                                    TrackListRow(n: i + 1, track: t, playing: player.current?.id == t.id, accent: accent, playlist: p.id)
                                }.buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 28).padding(.top, 30)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .id(p.id)
    }

    private func cover(_ p: Playlist, _ list: [Track]) -> some View {
        Group {
            if p.id == Playlists.likedID {
                GeometryReader { g in
                    ZStack {
                        LinearGradient(colors: [Color(white: 0.2), Color(white: 0.07)], startPoint: .topLeading, endPoint: .bottomTrailing)
                        Image(systemName: "heart.fill").font(.system(size: g.size.width * 0.4)).foregroundStyle(.white)
                    }
                }.overlay(Rectangle().stroke(Color.white.opacity(0.14)))
            } else { PlaylistCover(tracks: list) }
        }
    }

    private func play(_ p: Playlist, shuffled: Bool) {
        let list = songs(p); guard !list.isEmpty else { return }
        if shuffled { player.play(list.shuffled(), at: 0) } else { player.play(list, at: 0, shuffled: false) }
    }
    private func startRename(_ p: Playlist) { draft = p.name; renaming = true; typing = true }
    private func commitRename(_ p: Playlist) { store.rename(p.id, to: draft); renaming = false }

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
}
