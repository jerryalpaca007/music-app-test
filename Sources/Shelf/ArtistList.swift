import SwiftUI

enum ArtistSort: String, CaseIterable {
    case name = "Name", songs = "Songs", albums = "Albums", length = "Length"
}

/// The artists as a table, for finding one without spinning the wheel.
struct ArtistList: View {
    let artists: [Artist]
    var open: (String) -> Void
    @EnvironmentObject var player: Player
    @EnvironmentObject var online: OnlineArt
    @Environment(\.accent) private var accent
    @AppStorage("artistSort") private var sort: ArtistSort = .name
    @AppStorage("artistSortReversed") private var reversed = false

    private struct Row: Identifiable {
        let artist: Artist
        let songs: Int
        let length: Double
        let genre: String
        var id: String { artist.id }
    }

    /// Names run A to Z and the counts run largest first; reversing flips whichever it is.
    private var rows: [Row] {
        let all = artists.map { a -> Row in
            let t = a.tracks
            var n: [String: Int] = [:]
            for x in t where !x.genre.isEmpty { n[x.genre, default: 0] += 1 }
            return Row(artist: a, songs: t.count, length: t.reduce(0) { $0 + $1.duration }, genre: n.max { $0.value < $1.value }?.key ?? "")
        }
        func byName(_ a: Row, _ b: Row) -> Bool { a.artist.name.localizedCaseInsensitiveCompare(b.artist.name) == .orderedAscending }
        func most(_ x: Double, _ y: Double, _ a: Row, _ b: Row) -> Bool { x == y ? byName(a, b) : x > y }
        let sorted = all.sorted { a, b in
            switch sort {
            case .name: return byName(a, b)
            case .songs: return most(Double(a.songs), Double(b.songs), a, b)
            case .albums: return most(Double(a.artist.albums.count), Double(b.artist.albums.count), a, b)
            case .length: return most(a.length, b.length, a, b)
            }
        }
        return reversed ? sorted.reversed() : sorted
    }

    var body: some View {
        let _ = online.tick
        VStack(alignment: .leading, spacing: 0) {
            Text("Artists").eyebrow().padding(.top, 26)
            HStack(spacing: 6) {
                Text("Sort").eyebrow().padding(.trailing, 4)
                ForEach(ArtistSort.allCases, id: \.self) { s in
                    chip(s.rawValue + (sort == s ? (arrowUp(s) ? " ↑" : " ↓") : ""), on: sort == s) {
                        if sort == s { reversed.toggle() } else { sort = s; reversed = false }
                    }
                }
                Spacer()
                Text("\(artists.count) artists").eyebrow()
            }.padding(.top, 22).padding(.bottom, 14)
            HStack(spacing: 16) {
                Text("Artist").frame(maxWidth: .infinity, alignment: .leading)
                Text("Genre").frame(width: 160, alignment: .leading)
                Text("Albums").frame(width: 70, alignment: .trailing)
                Text("Songs").frame(width: 70, alignment: .trailing)
                Text("Length").frame(width: 90, alignment: .trailing)
            }.eyebrow().padding(.trailing, 16).padding(.bottom, 10)
            Rectangle().fill(Color.white.opacity(0.2)).frame(height: 1)
            BarScroll(inset: 16) {
                LazyVStack(spacing: 0) {
                    ForEach(rows) { r in line(r) }
                }
            }
            .id("\(sort.rawValue)|\(reversed)")       // start at the top after re-sorting
        }
        .padding(.horizontal, 28)
    }

    /// The start of the biography without the name: "Ariana Grande-Butera is an American singer…"
    /// becomes "American singer…". One sentence; the row cuts it off if it is still too long.
    static func short(_ bio: String) -> String {
        var t = bio.replacingOccurrences(of: "\n", with: " ")
        if let r = t.range(of: #"\b(is|are|was|were) (an?|the) "#, options: .regularExpression),
           t.distance(from: t.startIndex, to: r.lowerBound) < 160 {
            t = String(t[r.upperBound...])
        }
        // a full stop ends the sentence only before a capital, and not after an initial or "St."
        if let end = t.range(of: #"(?<!\b[A-Z])(?<!\b(St|Mr|Dr|Jr))\.(?= [A-Z]|$)"#, options: .regularExpression) {
            t = String(t[..<end.lowerBound])
        }
        return t.prefix(1).uppercased() + t.dropFirst()
    }

    /// Which way the arrow on the chosen column points: up for smallest (or A) first.
    private func arrowUp(_ s: ArtistSort) -> Bool { (s == .name) != reversed }

    private func line(_ r: Row) -> some View {
        let here = player.current?.albumArtist == r.artist.name
        let minutes = Int(r.length / 60)          // as the artist's own page counts them
        return Button { open(r.id) } label: {
            HStack(spacing: 16) {
                HStack(spacing: 16) {
                    Group {
                        if let img = online.image(for: r.artist.name) {
                            Color.clear.overlay { Image(nsImage: img).resizable().scaledToFill() }.clipped()
                        } else {
                            Cover(id: r.artist.albums[0].id, path: r.artist.albums[0].tracks.first?.path)
                        }
                    }
                    .frame(width: 112, height: 112).overlay(Rectangle().stroke(Color.white.opacity(0.14)))
                    VStack(alignment: .leading, spacing: 6) {
                        Text(r.artist.name).font(.system(size: 16, weight: .semibold, design: .monospaced)).textCase(.uppercase).lineLimit(1).foregroundStyle(here ? accent : .white)
                        if let about = online.bio(for: r.artist.name) {
                            Text(Self.short(about)).font(.system(size: 12)).lineLimit(1).foregroundStyle(Color.white.opacity(0.55))
                        }
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
                Text(r.genre).textCase(.uppercase).lineLimit(1).frame(width: 160, alignment: .leading).foregroundStyle(Color.white.opacity(0.45))
                Text("\(r.artist.albums.count)").frame(width: 70, alignment: .trailing)
                Text("\(r.songs)").frame(width: 70, alignment: .trailing)
                Text("\(minutes) min").frame(width: 90, alignment: .trailing)
            }
            .font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.dim)
            .frame(height: 134)
            .overlay(alignment: .bottom) { Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1) }
            .contentShape(Rectangle())
        }.buttonStyle(.plain)
    }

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
