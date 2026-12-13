import SwiftUI
import AppKit

/// A place the search can send you.
enum Jump: Equatable {
    case album(String), artist(String), genre(String)
}

/// The search page: everything in the library. Reached from the sidebar or with Command-F.
struct SearchView: View {
    @Binding var query: String          // kept by the window, so it is still here on coming back
    var open: (Jump) -> Void
    @EnvironmentObject var library: Library
    @EnvironmentObject var player: Player
    @EnvironmentObject var online: OnlineArt
    @Environment(\.accent) private var accent
    @State private var filter = Filter.all
    @State private var results: [Hit] = []
    @State private var chosen = 0
    @FocusState private var typing: Bool

    enum Filter: String, CaseIterable { case all = "All", artists = "Artists", albums = "Albums", songs = "Songs", genres = "Genres" }

    struct Hit: Identifiable {
        enum Kind { case artist(Artist), album(Album), track(Track, [Track]), genre(Genre) }
        let id: String
        let kind: Kind
        var group: Filter {
            switch kind { case .artist: return .artists; case .album: return .albums; case .track: return .songs; case .genre: return .genres }
        }
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            RadialGradient(colors: [accent.opacity(0.14), .clear], center: UnitPoint(x: 0.15, y: 0), startRadius: 0, endRadius: 560).allowsHitTesting(false)
            VStack(alignment: .leading, spacing: 0) {
                Text("Search").eyebrow().padding(.top, 26)
                field.padding(.top, 18)
                HStack(spacing: 6) {
                    ForEach(Filter.allCases, id: \.self) { f in chip(f) }
                }.padding(.vertical, 14)
                page
            }
            .padding(.horizontal, 28)
        }
        .onAppear { results = find(query, only: filter); DispatchQueue.main.async { typing = true } }
        .onChange(of: query) { results = find(query, only: filter); chosen = 0 }
        .onChange(of: filter) { results = find(query, only: filter); chosen = 0 }
    }

    private var field: some View {
        VStack(spacing: 10) {
            HStack(spacing: 16) {
                Image(systemName: "magnifyingglass").font(.system(size: 30, weight: .bold)).foregroundStyle(accent)
                TextField("", text: $query, prompt: Text("SEARCH YOUR LIBRARY").foregroundColor(.white.opacity(0.22)))
                    .textFieldStyle(.plain).font(.system(size: 40, weight: .heavy)).tracking(-0.5).focused($typing)
                    .onSubmit { if results.indices.contains(chosen) { use(results[chosen]) }; typing = true }
                    .onKeyPress(.downArrow) { step(1); return .handled }
                    .onKeyPress(.upArrow) { step(-1); return .handled }
                    .onKeyPress(.escape) { query = ""; return .handled }
                if !query.isEmpty {
                    Button { query = ""; typing = true } label: {
                        Image(systemName: "xmark").font(.system(size: 14)).frame(width: 38, height: 38)
                            .overlay(Circle().stroke(Color.white.opacity(0.3))).contentShape(Circle())
                    }.buttonStyle(.plain).help("Clear")
                }
            }
            .frame(height: 52)
            Rectangle().fill(typing ? accent : Color.white.opacity(0.2)).frame(height: 2)
        }
    }

    private func chip(_ f: Filter) -> some View {
        let on = filter == f
        return Button { filter = f; typing = true } label: {
            Text(f.rawValue).font(.system(size: 10, weight: on ? .bold : .medium)).tracking(1.2).textCase(.uppercase)
                .padding(.horizontal, 10).padding(.vertical, 7)
                .foregroundStyle(on ? Color.black : Color.white)
                .background(on ? Color.white : Color.clear)
                .overlay(Rectangle().stroke(Color.white.opacity(0.3)))
                .contentShape(Rectangle())
        }.buttonStyle(.plain)
    }

    private var page: some View {
        ScrollViewReader { proxy in
            BarScroll(inset: 6) {
                LazyVStack(alignment: .leading, spacing: 30) {
                    if query.trimmingCharacters(in: .whitespaces).isEmpty {
                        // nothing typed yet: the genres to wander into
                        section("Browse genres") { genreGrid(library.genres.map { Hit(id: "g" + $0.id, kind: .genre($0)) }) }
                    } else if results.isEmpty {
                        Text("Nothing found").eyebrow().frame(maxWidth: .infinity).padding(.top, 60)
                    } else {
                        let artists = results.filter { $0.group == .artists }, albums = results.filter { $0.group == .albums }
                        let songs = results.filter { $0.group == .songs }, genres = results.filter { $0.group == .genres }
                        if !artists.isEmpty { section("Artists") { artistGrid(artists) } }
                        if !albums.isEmpty { section("Albums") { albumGrid(albums) } }
                        if !songs.isEmpty { section("Songs") { songList(songs) } }
                        if !genres.isEmpty { section("Genres") { genreGrid(genres) } }
                    }
                }
                .padding(.top, 6).padding(.bottom, 30).padding(.trailing, 14)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .onChange(of: chosen) { if results.indices.contains(chosen) { proxy.scrollTo(results[chosen].id) } }
        }
    }

    private func section<C: View>(_ name: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(name).eyebrow()
            content()
        }
    }

    /// The one the Return key would open.
    private func marked(_ hit: Hit) -> Bool { !query.isEmpty && results.indices.contains(chosen) && results[chosen].id == hit.id }

    private func artistGrid(_ hits: [Hit]) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 130, maximum: 170), spacing: 18, alignment: .top)], alignment: .leading, spacing: 20) {
            ForEach(hits) { hit in
                Button { use(hit) } label: {
                    VStack(spacing: 8) {
                        picture(hit).frame(width: 104, height: 104).clipShape(Circle())
                            .overlay(Circle().stroke(marked(hit) ? accent : Color.white.opacity(0.14), lineWidth: marked(hit) ? 3 : 1))
                        Text(title(hit)).font(.system(size: 12, weight: .heavy)).textCase(.uppercase).lineLimit(1)
                        Text(detail(hit)).font(.system(size: 10)).foregroundStyle(Theme.dim).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity).contentShape(Rectangle())
                }.buttonStyle(.plain).id(hit.id)
            }
        }
    }

    private func albumGrid(_ hits: [Hit]) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150, maximum: 210), spacing: 18, alignment: .top)], alignment: .leading, spacing: 20) {
            ForEach(hits) { hit in
                Button { use(hit) } label: {
                    VStack(alignment: .leading, spacing: 7) {
                        Color.clear.aspectRatio(1, contentMode: .fit).overlay { picture(hit) }.clipped()
                            .overlay(Rectangle().stroke(marked(hit) ? accent : Color.white.opacity(0.14), lineWidth: marked(hit) ? 3 : 1))
                        Text(title(hit)).font(.system(size: 12, weight: .heavy)).textCase(.uppercase).lineLimit(1)
                        Text(detail(hit)).font(.system(size: 10)).textCase(.uppercase).foregroundStyle(Theme.dim).lineLimit(1)
                    }
                    .contentShape(Rectangle())
                }.buttonStyle(.plain).id(hit.id)
            }
        }
    }

    private func songList(_ hits: [Hit]) -> some View {
        LazyVStack(spacing: 0) {
            ForEach(Array(hits.enumerated()), id: \.element.id) { i, hit in
                if case .track(let t, _) = hit.kind {
                    Button { use(hit) } label: { TrackListRow(n: i + 1, track: t, playing: player.current?.id == t.id, accent: accent) }
                        .buttonStyle(.plain)
                        .background(marked(hit) ? Color.white.opacity(0.07) : Color.clear)
                        .id(hit.id)
                }
            }
        }
    }

    private func genreGrid(_ hits: [Hit]) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 170, maximum: 260), spacing: 14)], alignment: .leading, spacing: 14) {
            ForEach(hits) { hit in
                if case .genre(let g) = hit.kind {
                    Button { use(hit) } label: {
                        ZStack(alignment: .bottomLeading) {
                            GenreArt(name: g.name)
                            LinearGradient(colors: [.clear, .black.opacity(0.65)], startPoint: .center, endPoint: .bottom)
                            Image(systemName: genreIcon(g.name)).font(.system(size: 34)).opacity(0.9)
                                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing).padding(14)
                            Text(g.name).font(.system(size: 15, weight: .heavy)).textCase(.uppercase).lineLimit(1).minimumScaleFactor(0.6).padding(12)
                        }
                        .frame(height: 104).clipped()
                        .overlay(Rectangle().stroke(marked(hit) ? accent : Color.white.opacity(0.18), lineWidth: marked(hit) ? 3 : 1))
                        .contentShape(Rectangle())
                    }.buttonStyle(.plain).id(hit.id)
                }
            }
        }
    }

    @ViewBuilder private func picture(_ hit: Hit) -> some View {
        switch hit.kind {
        case .album(let a): Cover(id: a.id, path: a.tracks.first?.path)
        case .artist(let a):
            if let img = online.image(for: a.name) { Color.clear.overlay { Image(nsImage: img).resizable().scaledToFill() } }
            else { Cover(id: a.albums[0].id, path: a.albums[0].tracks.first?.path) }
        case .track(let t, _): Cover(id: t.albumID, path: t.path)
        case .genre(let g): GenreArt(name: g.name)
        }
    }

    private func title(_ hit: Hit) -> String {
        switch hit.kind { case .artist(let a): return a.name; case .album(let a): return a.title; case .track(let t, _): return t.title; case .genre(let g): return g.name }
    }
    private func detail(_ hit: Hit) -> String {
        func count(_ n: Int, _ word: String) -> String { "\(n) \(word)\(n == 1 ? "" : "s")" }
        switch hit.kind {
        case .artist(let a): return count(a.albums.count, "album") + " · " + count(a.tracks.count, "song")
        case .album(let a): return a.artist + (a.year.isEmpty ? "" : " · " + a.year)
        case .track(let t, _): return t.artist + " · " + t.album
        case .genre(let g): return count(g.tracks.count, "song")
        }
    }

    private func step(_ d: Int) {
        guard !results.isEmpty else { return }
        chosen = min(results.count - 1, max(0, chosen + d))
    }

    /// A song plays; anything else opens its page.
    private func use(_ hit: Hit) {
        switch hit.kind {
        case .artist(let a): open(.artist(a.id))
        case .album(let a): open(.album(a.id))
        case .genre(let g): open(.genre(g.id))
        case .track(let t, let all): player.play(all, at: all.firstIndex(of: t) ?? 0)
        }
    }

    /// Every typed word has to appear; names that begin with what was typed come first.
    private func find(_ text: String, only: Filter) -> [Hit] {
        let words = plain(text).split(separator: " ").map(String.init)
        guard !words.isEmpty else { return [] }
        let start = words.joined(separator: " ")
        func best<T>(_ items: [T], _ limit: Int, name: (T) -> String, also: (T) -> String) -> [T] {
            var first: [T] = [], inName: [T] = [], rest: [T] = []
            for item in items {
                let n = plain(name(item)), everything = n + " " + plain(also(item))
                guard words.allSatisfy(everything.contains) else { continue }
                if n.hasPrefix(start) { first.append(item) }
                else if words.allSatisfy(n.contains) { inName.append(item) }
                else { rest.append(item) }
            }
            return Array((first + inName + rest).prefix(limit))
        }
        // a few of each when showing everything, all of one kind when it is picked
        func room(_ kind: Filter, _ few: Int) -> Int { only == .all ? few : (only == kind ? 300 : 0) }
        let artists = best(library.artists, room(.artists, 6), name: { $0.name }, also: { _ in "" })
        let albums = best(library.albums, room(.albums, 8), name: { $0.title }, also: { $0.artist })
        let songs = best(library.tracks, room(.songs, 30), name: { $0.title }, also: { $0.artist + " " + $0.album })
        let genres = best(library.genres, room(.genres, 4), name: { $0.name }, also: { _ in "" })
        return artists.map { Hit(id: "a" + $0.id, kind: .artist($0)) }
            + albums.map { Hit(id: "l" + $0.id, kind: .album($0)) }
            + songs.map { Hit(id: "t" + $0.id, kind: .track($0, songs)) }
            + genres.map { Hit(id: "g" + $0.id, kind: .genre($0)) }
    }
    private func plain(_ s: String) -> String { s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) }
}
