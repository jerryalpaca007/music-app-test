import SwiftUI
import AppKit

/// Menu-bar "Now Playing" card: text and controls left, spinning record with tonearm right.
struct MiniPlayerView: View {
    @EnvironmentObject var player: Player
    @EnvironmentObject var clock: PlaybackClock     // redraws the progress line
    @EnvironmentObject var art: Artwork
    @State private var spin = 0.0

    var body: some View {
        let t = player.current
        ZStack {
            LinearGradient(colors: [Color(white: 0.11), Color(white: 0.05)], startPoint: .topLeading, endPoint: .bottomTrailing)
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Now Playing").font(.system(size: 10, weight: .semibold)).tracking(2).textCase(.uppercase).foregroundStyle(playingAccent(t, art))
                    Text(t?.artist ?? "Nothing playing").font(.system(size: 13)).foregroundStyle(Theme.dim).lineLimit(1).padding(.top, 14)
                    Text(t?.title ?? "—").font(.system(size: 22, weight: .heavy)).lineLimit(2).minimumScaleFactor(0.7).padding(.top, 2)
                    Spacer(minLength: 8)
                    HStack(spacing: 22) {
                        Button { player.previous() } label: { Image(systemName: "backward.fill") }
                        Button { player.toggle() } label: { Image(systemName: player.isPlaying ? "pause.fill" : "play.fill").font(.system(size: 20)) }
                        Button { player.next() } label: { Image(systemName: "forward.fill") }
                        Spacer()
                        Menu {
                            Button("Open Shelf") { NSApp.activate(ignoringOtherApps: true); NSApp.windows.first { $0.canBecomeMain }?.makeKeyAndOrderFront(nil) }
                            Button("Shuffle") { player.shuffle.toggle() }
                            Divider()
                            Button("Quit") { NSApp.terminate(nil) }
                        } label: { Image(systemName: "ellipsis") }.menuStyle(.borderlessButton).fixedSize()
                    }.buttonStyle(.plain).font(.system(size: 15)).padding(.bottom, 4)
                    Scrubber(value: player.duration > 0 ? min(1, clock.position / player.duration) : 0, height: 2, tint: playingAccent(t, art)) { player.seek(to: $0 * player.duration) }
                }
                .padding(20).frame(width: 220)
                ZStack {
                    Circle().fill(AngularGradient(colors: [Color(white: 0.05), Color(white: 0.2), Color(white: 0.05), Color(white: 0.05), Color(white: 0.2), Color(white: 0.05)], center: .center))
                    Canvas { ctx, s in
                        var r = s.width * 0.22
                        while r < s.width / 2 - 1 {
                            ctx.stroke(Path(ellipseIn: CGRect(x: s.width / 2 - r, y: s.height / 2 - r, width: r * 2, height: r * 2)), with: .color(.white.opacity(0.05)), lineWidth: 0.7)
                            r += 3
                        }
                    }
                    Group {
                        if let t { Cover(id: t.albumID, path: t.path) } else { Color.gray.opacity(0.3) }
                    }.frame(width: 58, height: 58).clipShape(Circle())
                    Circle().fill(Color.black).frame(width: 6, height: 6)
                }
                .frame(width: 150, height: 150).rotationEffect(.degrees(spin))
                .overlay(alignment: .topTrailing) { Tonearm(playing: player.isPlaying).offset(x: 18, y: -18) }
                .padding(.trailing, 16)
            }
        }
        .frame(width: 400, height: 200)
        .onAppear { if UserDefaults.standard.object(forKey: "animateArt") as? Bool ?? true { withAnimation(.linear(duration: 5).repeatForever(autoreverses: false)) { spin = 360 } } }
        .preferredColorScheme(.dark)
    }
}

struct Tonearm: View {
    let playing: Bool
    var body: some View {
        Canvas { ctx, s in
            var p = Path(); p.move(to: CGPoint(x: s.width - 14, y: 14)); p.addLine(to: CGPoint(x: s.width * 0.55, y: s.height * 0.62)); p.addLine(to: CGPoint(x: s.width * 0.48, y: s.height * 0.7))
            ctx.stroke(p, with: .color(Color(white: 0.8)), style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
            ctx.fill(Path(ellipseIn: CGRect(x: s.width - 24, y: 4, width: 20, height: 20)), with: .color(Color(white: 0.3)))
        }
        .frame(width: 90, height: 100).rotationEffect(.degrees(playing ? 0 : -22), anchor: .topTrailing).animation(.easeInOut(duration: 0.6), value: playing)
    }
}
