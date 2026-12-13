import SwiftUI
import AppKit

struct SettingsView: View {
    @Environment(\.accent) private var accent
    @EnvironmentObject var library: Library
    @EnvironmentObject var player: Player
    @EnvironmentObject var online: OnlineArt
    @AppStorage("onlineLookups") private var lookups = true
    @AppStorage("animateArt") private var animate = true
    @AppStorage("motionArt") private var motion = true
    @AppStorage(LyricsSource.key) private var lyricsSource = LyricsSource.auto.rawValue
    @State private var cacheSize = "…"
    @State private var artSize = ""
    @EnvironmentObject var art: Artwork
    @State private var device = ""
    @State private var rates: [Double] = []
    @State private var rate = 0.0

    var body: some View {
        BarScroll {
            VStack(alignment: .leading, spacing: 22) {
                Text("Settings").font(.system(size: 44, weight: .heavy)).textCase(.uppercase)

                card("Library") {
                    row("Music folder", library.folder.map { ($0 as NSString).abbreviatingWithTildeInPath } ?? "No folder chosen") {
                        action("Choose…") { library.chooseFolder() }
                        action("Rescan") { if let f = library.folder { library.scan(f) } }
                        action("Show in Finder") { if let f = library.folder { NSWorkspace.shared.open(URL(fileURLWithPath: f)) } }
                    }
                    line
                    HStack(spacing: 44) {
                        stat(library.tracks.count, "Tracks"); stat(library.albums.count, "Albums")
                        stat(library.artists.count, "Artists"); stat(library.genres.count, "Genres")
                        Spacer()
                        if library.scanning { Text("Scanning \(library.scanDone) of \(library.scanTotal)").eyebrow() }
                    }
                    Text(formats).font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.dim)
                }

                card("Playback") {
                    toggle("Bit-perfect output", "Switches your output device to each file's own sample rate. Other apps' audio follows while music plays.", $player.bitPerfect)
                    line
                    toggle("Shuffle", "Mix the queue when you start playing something.", $player.shuffle)
                    line
                    row("Volume", "\(Int((player.volume * 100).rounded()))%") {
                        Slider(value: Binding(get: { Double(player.volume) }, set: { player.volume = Float($0) }), in: 0...1).frame(width: 220)
                    }
                    line
                    row("Output device", device) {
                        VStack(alignment: .trailing, spacing: 3) {
                            Text(rate > 0 ? "Running at \(khz(rate))" : "").font(.system(size: 12, design: .monospaced))
                            Text(rates.isEmpty ? "" : "Supports " + rates.map(khz).joined(separator: ", ")).font(.system(size: 10, design: .monospaced)).foregroundStyle(Theme.dim)
                        }
                    }
                }

                card("Appearance") {
                    toggle("Animate records", "Turn off to save battery and processor time.", $animate)
                    line
                    toggle("Animated album covers", "Looping video covers from Apple Music, where an album has one. They are saved after the first time.", $motion)
                }

                card("Online") {
                    toggle("Artist photos, bios and lyrics", "Sends artist, album and track names, and recording codes, to Apple, TheAudioDB, Deezer, Wikipedia, lrc.red, LRCLIB, MusicBrainz and Spotify. Nothing else leaves your Mac.", $lookups)
                    line
                    lyricSources
                    line
                    row("Downloaded photos, lyrics and videos", cacheSize) { action("Clear") { clearCache() } }
                }

                card("About") {
                    row("Saved cover art", artSize + " · rebuild after changing the pictures inside your files") {
                        action(art.progress ?? "Rebuild") { art.rebuild(library.albums) }
                    }
                    line
                    row("Shelf " + (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""), "Cover cache and library index are kept in Application Support.") {
                        action("Show files") { NSWorkspace.shared.open(Library.supportDir) }
                    }
                }
            }
            .frame(maxWidth: 760, alignment: .leading)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 40).padding(.vertical, 34)
        }
        .onAppear { refresh() }
        .onChange(of: player.bitPerfect) { _ in refresh() }
        .onChange(of: player.current?.id) { _ in refresh() }
        .onChange(of: art.progress) { _ in artSize = size(of: Artwork.folders) }
    }

    private var formats: String {
        Dictionary(grouping: library.tracks, by: \.formatLabel).map { ($0.key, $0.value.count) }
            .sorted { $0.1 > $1.1 }.map { "\($0.0)  ×\($0.1)" }.joined(separator: "     ")
    }
    private func khz(_ r: Double) -> String {
        (r.truncatingRemainder(dividingBy: 1000) == 0 ? String(format: "%.0f", r / 1000) : String(format: "%.1f", r / 1000)) + " kHz"
    }
    private func refresh() {
        device = player.outputDeviceName; rates = player.supportedRates; rate = player.currentDeviceRate()
        measureCache()
        artSize = size(of: Artwork.folders)
    }
    private var cacheFolders: [URL] { ["artists", "photos", "lyrics", "motion"].map { Library.supportDir.appendingPathComponent($0) } }
    private func measureCache() { cacheSize = size(of: cacheFolders) }
    private func size(of folders: [URL]) -> String {
        var total = 0
        for d in folders {
            for f in (try? FileManager.default.contentsOfDirectory(at: d, includingPropertiesForKeys: [.fileSizeKey])) ?? [] {
                total += (try? f.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            }
        }
        return ByteCountFormatter.string(fromByteCount: Int64(total), countStyle: .file)
    }
    private func clearCache() {
        online.clear()
        try? FileManager.default.removeItem(at: cacheFolders[3])
        MotionArt.shared.reset()
        for f in (try? FileManager.default.contentsOfDirectory(at: cacheFolders[2], includingPropertiesForKeys: nil)) ?? [] { try? FileManager.default.removeItem(at: f) }
        measureCache()
    }

    private var lyricSources: some View {
        let chosen = LyricsSource(rawValue: lyricsSource) ?? .auto
        return VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Lyrics source").font(.system(size: 13, weight: .semibold))
                Text(chosen.detail).font(.system(size: 11)).foregroundStyle(Theme.dim)
            }
            HStack(spacing: 8) {
                ForEach(LyricsSource.allCases, id: \.self) { s in
                    Button { lyricsSource = s.rawValue } label: {
                        Text(s.label).font(.system(size: 10, weight: s == chosen ? .bold : .medium)).tracking(1.4).textCase(.uppercase)
                            .padding(.horizontal, 12).padding(.vertical, 8)
                            .foregroundStyle(s == chosen ? Color.black : Color.white)
                            .background(s == chosen ? Color.white : Color.clear)
                            .overlay(Rectangle().stroke(Color.white.opacity(0.35))).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
            }
        }
    }

    private var line: some View { Rectangle().fill(Color.white.opacity(0.1)).frame(height: 1) }

    private func card<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).eyebrow()
            VStack(alignment: .leading, spacing: 14, content: content)
                .padding(20).frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.white.opacity(0.04))
                .overlay(Rectangle().stroke(Color.white.opacity(0.12)).allowsHitTesting(false))
        }
    }
    private func row<C: View>(_ title: String, _ detail: String, @ViewBuilder _ trailing: () -> C) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: 13, weight: .semibold))
                Text(detail).font(.system(size: 11)).foregroundStyle(Theme.dim).lineLimit(2)
            }
            Spacer(minLength: 16)
            trailing()
        }
    }
    private func toggle(_ title: String, _ detail: String, _ value: Binding<Bool>) -> some View {
        Button { value.wrappedValue.toggle() } label: {
            row(title, detail) {
                Capsule().fill(value.wrappedValue ? accent : Color.white.opacity(0.18)).frame(width: 42, height: 24)
                    .overlay(alignment: value.wrappedValue ? .trailing : .leading) { Circle().fill(.white).padding(3) }
            }.contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
    private func action(_ title: String, _ f: @escaping () -> Void) -> some View {
        Button(action: f) {
            Text(title).font(.system(size: 10, weight: .medium)).tracking(1.4).textCase(.uppercase)
                .padding(.horizontal, 12).padding(.vertical, 8).overlay(Rectangle().stroke(Color.white.opacity(0.35))).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
    private func stat(_ n: Int, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(n)").font(.system(size: 26, weight: .heavy))
            Text(label).eyebrow()
        }
    }
}
