import AppKit
import AVFoundation

if CommandLine.arguments.contains("--selftest") {
    Task { @MainActor in
        let lib = Library()
        while lib.scanning || lib.tracks.isEmpty { try? await Task.sleep(nanoseconds: 200_000_000) }
        print("tracks", lib.tracks.count, "albums", lib.albums.count, "artists", lib.artists.count, "genres", lib.genres.count)
        let rates = Dictionary(grouping: lib.tracks, by: { "\($0.bitDepth)/\($0.sampleRate)" }).mapValues { $0.count }
        print("formats", rates)
        let p = Player()
        let a = lib.albums.first { $0.tracks.count > 2 } ?? lib.albums[0]
        print("album", a.artist, "-", a.title, a.tracks.count)
        p.play(a.tracks, at: 0)
        try? await Task.sleep(nanoseconds: 2_000_000_000)
        print("playing", p.isPlaying, p.current?.title ?? "-", "pos", p.position, "deviceRate", p.deviceRate, p.errorText ?? "")
        p.seek(to: 30); try? await Task.sleep(nanoseconds: 1_500_000_000)
        print("after seek pos", p.position)
        _ = Artwork.shared.image(for: a)
        try? await Task.sleep(nanoseconds: 1_500_000_000)
        print("cover", Artwork.shared.image(for: a)?.size ?? .zero)
        p.stopAll(); exit(0)
    }
    RunLoop.main.run()
} else {
    // Don't restore windows from the last run: after an update the saved entry no longer matches
    // and macOS then opens no window at all.
    UserDefaults.standard.register(defaults: ["ApplePersistenceIgnoreState": true])
    NSApplication.shared.setActivationPolicy(.regular)
    ShelfApp.main()
}
