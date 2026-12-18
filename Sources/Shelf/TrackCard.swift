import SwiftUI
import AppKit

/// The popup behind a song row's three dots: the cover with its record slid out, what the file says
/// about the song, and the things to do with it.
struct TrackCard: View {
    let track: Track
    @EnvironmentObject var player: Player
    @ObservedObject private var favorites = Favorites.shared
    @AppStorage("animateArt") private var animate = true
    @State private var out = false

    private static let side = MiniPlayerView.disc       // the record is as tall as its sleeve
    private static let slide: CGFloat = 96

    var body: some View {
        let liked = favorites.paths.contains(track.path)
        let playing = player.current?.id == track.id && player.isPlaying
        let width = Self.side + Self.slide
        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .leading) {
                MiniDisc(track: track, spinning: playing && animate).offset(x: out ? Self.slide : 0)
                Cover(id: track.albumID, path: track.path, large: true)
                    .frame(width: Self.side, height: Self.side)
                    .overlay(Rectangle().stroke(Color.white.opacity(0.18)))
                    .shadow(color: .black.opacity(0.6), radius: 10, x: 4)
            }
            .frame(width: width, height: Self.side, alignment: .leading)

            Text(track.title).font(.system(size: 18, weight: .heavy)).textCase(.uppercase).lineLimit(2).padding(.top, 16)
            Text(track.artist).font(.system(size: 12, design: .monospaced)).textCase(.uppercase).foregroundStyle(Theme.dim).lineLimit(1).padding(.top, 4)

            VStack(spacing: 0) {
                line("Album", track.album)
                if track.albumArtist != track.artist { line("Album artist", track.albumArtist) }
                line("Genre", track.genre)
                line("Year", track.year)
                line("Track", track.trackNo > 0 ? "\(track.trackNo)" + (track.discNo > 1 ? " · disc \(track.discNo)" : "") : "")
                line("Length", track.timeString)
                line("Quality", track.formatLabel)
                line("File size", size)
            }.padding(.top, 14)

            HStack(spacing: 6) {
                button(playing ? "pause.fill" : "play.fill", filled: true, help: playing ? "Pause" : "Play") {
                    if player.current?.id == track.id { player.toggle() } else { player.play([track], at: 0) }
                }
                button(liked ? "heart.fill" : "heart", filled: false, help: liked ? "Remove from Liked songs" : "Add to Liked songs") { favorites.toggle(track) }
                button("folder", filled: false, help: "Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([track.url]) }
                Menu { PlaylistChoices(tracks: [track]) } label: {
                    Text("+ Add to playlist").font(.system(size: 10, weight: .bold)).tracking(1.2).textCase(.uppercase)
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden)
                .frame(maxWidth: .infinity, minHeight: 32, maxHeight: 32)
                .overlay(Rectangle().stroke(Color.white.opacity(0.3)))
            }.padding(.top, 16)
        }
        .frame(width: width)
        .padding(18)
        .foregroundStyle(.white)
        .background(Theme.bg)
        .preferredColorScheme(.dark)
        .onAppear { withAnimation(.spring(response: 0.7, dampingFraction: 0.75).delay(0.1)) { out = true } }
    }

    private var size: String {
        let bytes = (try? FileManager.default.attributesOfItem(atPath: track.path)[.size] as? NSNumber)?.int64Value
        return bytes.map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) } ?? ""
    }

    @ViewBuilder private func line(_ title: String, _ value: String) -> some View {
        if !value.isEmpty {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(title).foregroundStyle(Theme.dim)
                Spacer()
                Text(value).multilineTextAlignment(.trailing).lineLimit(2)
            }
            .font(.system(size: 10, design: .monospaced)).textCase(.uppercase)
            .padding(.vertical, 7)
            .overlay(alignment: .bottom) { Rectangle().fill(Color.white.opacity(0.1)).frame(height: 1) }
        }
    }

    private func button(_ icon: String, filled: Bool, help: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 12, weight: .bold)).foregroundStyle(filled ? Color.black : Color.white)
                .frame(width: 36, height: 32).background(filled ? Color.white : Color.clear)
                .overlay(Rectangle().stroke(Color.white.opacity(0.3))).contentShape(Rectangle())
        }.buttonStyle(.plain).help(help)
    }
}

/// The three dots that open it.
struct TrackCardButton: View {
    let track: Track
    var lit = true
    @EnvironmentObject var player: Player
    @EnvironmentObject var art: Artwork
    @State private var showing = false
    var body: some View {
        Image(systemName: "ellipsis").font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.white.opacity(0.7))
            .frame(width: 30, height: 30).contentShape(Rectangle())
            .opacity(lit || showing ? 1 : 0.4)
            .onTapGesture { showing = true }
            .help("Song info")
            .popover(isPresented: $showing, arrowEdge: .leading) {
                TrackCard(track: track).environmentObject(player).environmentObject(art)
            }
    }
}

/// Heart and add-to-playlist for the song that is playing, as square buttons beside its name.
struct PlayingActions: View {
    @EnvironmentObject var player: Player
    @ObservedObject private var favorites = Favorites.shared
    let accent: Color
    var body: some View {
        if let t = player.current {
            let liked = favorites.paths.contains(t.path)
            HStack(spacing: 6) {
                Button { favorites.toggle(t) } label: {
                    Image(systemName: liked ? "heart.fill" : "heart").font(.system(size: 12, weight: .bold))
                        .foregroundStyle(liked ? accent : Color.white).modifier(Boxed())
                }
                .buttonStyle(.plain).help(liked ? "Remove from Liked songs" : "Add to Liked songs")
                Menu { PlaylistChoices(tracks: [t]) } label: {
                    Image(systemName: "plus").font(.system(size: 12, weight: .bold)).foregroundStyle(Color.white).modifier(Boxed())
                }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().help("Add to playlist")
            }
        }
    }
    private struct Boxed: ViewModifier {
        func body(content: Content) -> some View {
            content.frame(width: 30, height: 28).overlay(Rectangle().stroke(Color.white.opacity(0.3))).contentShape(Rectangle())
        }
    }
}
