import SwiftUI
import AppKit

/// Songs marked with the heart. Kept beside the library index.
@MainActor
final class Favorites: ObservableObject {
    static let shared = Favorites()
    @Published private(set) var paths: Set<String>
    private var file: URL { Library.supportDir.appendingPathComponent("favorites.json") }
    init() {
        let f = Library.supportDir.appendingPathComponent("favorites.json")
        paths = (try? Data(contentsOf: f)).flatMap { try? JSONDecoder().decode(Set<String>.self, from: $0) } ?? []
    }
    func toggle(_ t: Track) {
        if paths.remove(t.path) == nil { paths.insert(t.path) }
        if !Snapshot.testing { try? JSONEncoder().encode(paths).write(to: file, options: .atomic) }
    }
}

/// Menu-bar "Now Playing" card: the cover between two bars, the record slides out beside it, with the song on top and the controls below.
struct MiniPlayerView: View {
    @EnvironmentObject var player: Player
    @EnvironmentObject var clock: PlaybackClock     // redraws the progress line
    @EnvironmentObject var art: Artwork
    @EnvironmentObject var online: OnlineArt
    @ObservedObject private var favorites = Favorites.shared
    @AppStorage("animateArt") private var animate = true
    @State private var out = Snapshot.testing       // the record has slid out of the cover

    var body: some View {
        let t = player.current
        ZStack(alignment: .leading) {                // nothing behind these: the panel is clear
            if let t {
                MiniDisc(track: t, spinning: player.isPlaying && animate)
                    .offset(x: out ? Self.wide - Self.disc : (320 - Self.disc) / 2)
            }
            card(t)
                .frame(width: 320, height: 320)
                .clipped()
                .overlay(Rectangle().stroke(Color.white.opacity(0.18)).allowsHitTesting(false))
                .shadow(color: .black.opacity(0.55), radius: 12, y: 6)
        }
        .frame(width: Self.wide, height: 320, alignment: .leading)
        .padding(Self.margin)                        // room for the shadows
        .onAppear { withAnimation(.spring(response: 0.7, dampingFraction: 0.75).delay(0.15)) { out = true } }
        .contextMenu {
            Button("Open Shelf") { openShelf() }
            Button(player.shuffle ? "Turn shuffle off" : "Turn shuffle on") { player.shuffle.toggle() }
            Divider()
            Button("Quit Shelf") { NSApp.terminate(nil) }
        }
        .preferredColorScheme(.dark)
    }

    static let wide: CGFloat = 448      // the card plus the part of the record that shows
    static let margin: CGFloat = 20
    static let disc: CGFloat = 288

    /// The cover between two solid bars, like the window's own player bar.
    private func card(_ t: Track?) -> some View {
        let accent = playingAccent(t, art)
        return ZStack {
            if let t { Cover(id: t.albumID, path: t.path, large: true).overlay { MotionCover(track: t) } }
            else { Theme.bar }
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    title(t)
                    Spacer(minLength: 0)
                    if let t {
                        ShareLink(item: t.url) { square("square.and.arrow.up") }.buttonStyle(.plain).help("Share this song's file")
                        Button { favorites.toggle(t) } label: { square(favorites.paths.contains(t.path) ? "heart.fill" : "heart", on: favorites.paths.contains(t.path)) }
                            .buttonStyle(.plain).help(favorites.paths.contains(t.path) ? "Remove from Liked" : "Add to Liked")
                    }
                }
                .padding(10)
                .background(Theme.bg.opacity(0.88))
                .overlay(alignment: .bottom) { hairline }
                Spacer()
                VStack(spacing: 8) {
                    HStack(spacing: 10) {
                        Text(Track.fmt(clock.position)).frame(width: 36, alignment: .leading)
                        Scrubber(value: player.duration > 0 ? min(1, clock.position / player.duration) : 0, height: 4, tint: accent) { player.seek(to: $0 * player.duration) }
                        Text(Track.fmt(player.duration)).frame(width: 36, alignment: .trailing)
                    }
                    .font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.dim)
                    HStack(spacing: 28) {
                        control("backward.fill") { player.previous() }
                        Button { player.toggle() } label: {
                            Image(systemName: player.isPlaying ? "pause.fill" : "play.fill").font(.system(size: 16)).foregroundStyle(.black)
                                .frame(width: 42, height: 42).background(Circle().fill(.white)).contentShape(Circle())
                        }.buttonStyle(.plain)
                        control("forward.fill") { player.next() }
                    }
                }
                .padding(.horizontal, 14).padding(.vertical, 10)
                .background(Theme.bg.opacity(0.88))
                .overlay(alignment: .top) { hairline }
            }
            .foregroundStyle(.white)
        }
    }

    private var hairline: some View { Rectangle().fill(Color.white.opacity(0.14)).frame(height: 1) }

    /// Artist photo, song and artist; clicking them brings up the main window.
    private func title(_ t: Track?) -> some View {
        Button(action: openShelf) {
            HStack(spacing: 10) {
                Group {
                    if let t, let photo = online.image(for: t.albumArtist) { Color.clear.overlay { Image(nsImage: photo).resizable().scaledToFill() } }
                    else if let t { Cover(id: t.albumID, path: t.path) }
                    else { Color.white.opacity(0.08).overlay(Image(systemName: "music.note")) }
                }
                .frame(width: 36, height: 36).clipped()
                VStack(alignment: .leading, spacing: 3) {
                    Text(t?.title ?? "Nothing playing").font(.system(size: 13, weight: .heavy)).textCase(.uppercase).lineLimit(1).minimumScaleFactor(0.85)
                    Text(t?.artist ?? "Open Shelf").font(.system(size: 10, design: .monospaced)).textCase(.uppercase).foregroundStyle(Theme.dim).lineLimit(1)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func square(_ icon: String, on: Bool = false) -> some View {
        Image(systemName: icon).font(.system(size: 13, weight: .medium)).foregroundStyle(on ? Color.black : Color.white)
            .frame(width: 32, height: 32).background(on ? Color.white : Color.clear)
            .overlay(Rectangle().stroke(Color.white.opacity(0.3))).contentShape(Rectangle())
    }
    private func control(_ icon: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: icon).font(.system(size: 18)).frame(width: 36, height: 34).contentShape(Rectangle()) }
            .buttonStyle(.plain)
    }
    private func openShelf() {
        StatusMenu.shared.close()
        NSApp.activate(ignoringOtherApps: true)
        NSApp.windows.first { $0.canBecomeMain }?.makeKeyAndOrderFront(nil)
    }
}

/// The record behind the cover. It turns once every six seconds, and keeps its place when stopped.
private struct MiniDisc: View {
    let track: Track
    let spinning: Bool
    @State private var turned = 0.0     // degrees covered before the current spin
    @State private var since: Date?

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: since == nil)) { time in
            VinylFace(id: track.albumID, path: track.path, size: MiniPlayerView.disc)
                .rotationEffect(.degrees(turned + (since.map { time.date.timeIntervalSince($0) * 60 } ?? 0)))
        }
        .background(Circle().fill(Color(white: 0.05)).padding(1).shadow(color: .black.opacity(0.6), radius: 12, y: 6))
        .allowsHitTesting(false)
        .onAppear { spin(spinning) }
        .onChange(of: spinning) { spin($0) }
    }

    private func spin(_ on: Bool) {
        if let since { turned = (turned + Date().timeIntervalSince(since) * 60).truncatingRemainder(dividingBy: 360) }
        since = on ? Date() : nil
    }
}
