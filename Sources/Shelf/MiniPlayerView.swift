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

/// Menu-bar "Now Playing": the controls on their own card, then the cover with the record slid out to its right.
struct MiniPlayerView: View {
    @EnvironmentObject var player: Player
    @EnvironmentObject var clock: PlaybackClock     // redraws the progress line
    @EnvironmentObject var art: Artwork
    @EnvironmentObject var online: OnlineArt
    @ObservedObject private var favorites = Favorites.shared
    @AppStorage("animateArt") private var animate = true
    @State private var out = Snapshot.testing       // the record has slid out of the cover
    @State private var unmuted: Float = 0.8

    static let side: CGFloat = 240      // the cover, and the height of the control card
    static let wide: CGFloat = 336      // the cover plus the part of the record that shows
    static let disc: CGFloat = 216
    static let controls: CGFloat = 220  // width of the control card
    static let gap: CGFloat = 8
    static let total = controls + gap + wide
    static let margin: CGFloat = 20

    var body: some View {
        let t = player.current
        HStack(spacing: Self.gap) {                 // nothing behind these: the panel is clear
            framed(panel(t).frame(width: Self.controls, height: Self.side))
            ZStack(alignment: .leading) {
                if let t {
                    MiniDisc(track: t, spinning: player.isPlaying && animate)
                        .offset(x: out ? Self.wide - Self.disc : (Self.side - Self.disc) / 2)
                }
                framed(cover(t).frame(width: Self.side, height: Self.side))
            }
            .frame(width: Self.wide, alignment: .leading)
        }
        .frame(width: Self.total, height: Self.side)
        .padding(Self.margin)                        // room for the shadows
        .onAppear { withAnimation(.spring(response: 0.7, dampingFraction: 0.75).delay(0.15)) { out = true } }
        .contextMenu {
            Button("Open Shelf") { openShelf() }
            Divider()
            Button("Quit Shelf") { NSApp.terminate(nil) }
        }
        .preferredColorScheme(.dark)
    }

    private func framed(_ content: some View) -> some View {
        content.clipped()
            .overlay(Rectangle().stroke(Color.white.opacity(0.18)).allowsHitTesting(false))
            .shadow(color: .black.opacity(0.55), radius: 12, y: 6)
    }

    /// Nothing but the artwork. Clicking it brings up the main window.
    private func cover(_ t: Track?) -> some View {
        Button(action: openShelf) {
            Group {
                if let t { Cover(id: t.albumID, path: t.path, large: true).overlay { MotionCover(track: t) } }
                else { Theme.bar.overlay(Image(systemName: "music.note").font(.system(size: 30)).foregroundStyle(Theme.dim)) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).help("Open Shelf")
    }

    private func panel(_ t: Track?) -> some View {
        let accent = playingAccent(t, art)
        let liked = t.map { favorites.paths.contains($0.path) } ?? false
        return VStack(spacing: 0) {
            HStack(spacing: 8) {
                title(t)
                Spacer(minLength: 0)
                Button { if let t { favorites.toggle(t) } } label: { Image(systemName: liked ? "heart.fill" : "heart") }
                    .buttonStyle(TouchChip(width: 28, accent: accent, on: liked)).help(liked ? "Remove from Liked" : "Add to Liked")
            }
            Spacer(minLength: 0)
            HStack(spacing: 6) {
                Text(Track.fmt(clock.position)).frame(width: 32, alignment: .leading)
                Scrubber(value: player.progress, height: 4, tint: accent) { player.seek(to: $0 * player.duration) }
                Text(Track.fmt(player.duration)).frame(width: 32, alignment: .trailing)
            }
            .font(.system(size: 10, design: .monospaced)).foregroundStyle(Theme.dim)
            .padding(.bottom, 10)
            HStack(spacing: 3) {        // the Touch Bar's buttons, narrowed to fit the card
                Button { player.toggleShuffle() } label: { Image(systemName: "shuffle") }
                    .buttonStyle(TouchChip(width: 32, accent: accent, on: player.shuffle, quiet: true))
                    .help(player.shuffle ? "Shuffle is on" : "Shuffle is off")
                Button { player.previous() } label: { Image(systemName: "backward.fill") }.buttonStyle(TouchChip(width: 36, accent: accent))
                Button { player.toggle() } label: { Image(systemName: player.isPlaying ? "pause.fill" : "play.fill") }
                    .buttonStyle(TouchChip(width: 52, accent: accent, filled: true))
                Button { player.next() } label: { Image(systemName: "forward.fill") }.buttonStyle(TouchChip(width: 36, accent: accent))
                Button { player.repeatMode = RepeatMode(rawValue: (player.repeatMode.rawValue + 1) % 3) ?? .off } label: {
                    Image(systemName: player.repeatMode == .one ? "repeat.1" : "repeat")
                }
                .buttonStyle(TouchChip(width: 32, accent: accent, on: player.repeatMode != .off, quiet: true))
                .help(["Repeat is off", "Repeating the queue", "Repeating this song"][player.repeatMode.rawValue])
            }
            Spacer(minLength: 0)
            hairline.padding(.horizontal, -10)
            HStack(spacing: 8) {
                Button {
                    if player.volume > 0 { unmuted = player.volume; player.volume = 0 } else { player.volume = unmuted }
                } label: { Image(systemName: player.volume == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill") }
                .buttonStyle(TouchChip(width: 28, accent: accent)).help(player.volume == 0 ? "Unmute" : "Mute")
                Scrubber(value: Double(player.volume), height: 4, tint: .white, live: true) { player.volume = Float($0) }
                if let t {
                    ShareLink(item: t.url) { Image(systemName: "square.and.arrow.up") }
                        .buttonStyle(TouchChip(width: 28, accent: accent)).help("Share this song's file")
                }
                Button(action: openShelf) { Image(systemName: "macwindow") }.buttonStyle(TouchChip(width: 28, accent: accent)).help("Open Shelf")
            }
            .padding(.top, 8)
        }
        .padding(10)
        .foregroundStyle(.white)
        .background(Theme.bg.opacity(0.96))
    }

    private var hairline: some View { Rectangle().fill(Color.white.opacity(0.14)).frame(height: 1) }

    /// Artist photo, song and artist; clicking them brings up the main window.
    private func title(_ t: Track?) -> some View {
        Button(action: openShelf) {
            HStack(spacing: 8) {
                Group {
                    if let t, let photo = online.image(for: t.albumArtist) { Color.clear.overlay { Image(nsImage: photo).resizable().scaledToFill() } }
                    else if let t { Cover(id: t.albumID, path: t.path) }
                    else { Color.white.opacity(0.08).overlay(Image(systemName: "music.note")) }
                }
                .frame(width: 30, height: 30).clipped()
                VStack(alignment: .leading, spacing: 2) {
                    Text(t?.title ?? "Nothing playing").font(.system(size: 12, weight: .heavy)).textCase(.uppercase).lineLimit(1).minimumScaleFactor(0.85)
                    Text(t?.artist ?? "Open Shelf").font(.system(size: 9, design: .monospaced)).textCase(.uppercase).foregroundStyle(Theme.dim).lineLimit(1)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func openShelf() {
        StatusMenu.shared.close()
        NSApp.activate(ignoringOtherApps: true)
        NSApp.windows.first { $0.canBecomeMain }?.makeKeyAndOrderFront(nil)
    }
}

/// A button as Shelf draws it on the Touch Bar: a square hairline box, outlined in the album's
/// colour while on, and filled with it for play.
private struct TouchChip: ButtonStyle {
    let width: CGFloat
    let accent: Color
    var on = false
    var filled = false
    var quiet = false       // shuffle and repeat are dimmed while off

    func makeBody(configuration: Configuration) -> some View {
        let down = configuration.isPressed
        configuration.label
            .font(.system(size: 12, weight: .bold))
            .foregroundStyle(filled ? Color(white: 0.04) : on ? accent : Color.white.opacity(quiet ? 0.55 : 1))
            .frame(width: width, height: 28)
            .background(filled ? accent.opacity(down ? 0.7 : 1) : Color.white.opacity(down ? 0.18 : 0.04))
            .overlay(Rectangle().stroke(filled ? Color.clear : on ? accent : Color.white.opacity(0.16)))
            .contentShape(Rectangle())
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
