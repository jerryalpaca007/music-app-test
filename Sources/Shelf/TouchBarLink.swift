import AppKit
import SwiftUI

/// Tells the MTMR Touch Bar app what is playing, so it can draw Shelf's own bar, and takes its taps back.
/// Both directions are distributed notifications on this Mac; nothing is written to disk.
@MainActor
final class TouchBarLink: NSObject {
    static let shared = TouchBarLink()
    private static let stateName = Notification.Name("local.shelf.touchbar.state")
    private static let commandName = Notification.Name("local.shelf.touchbar.command")

    private weak var player: Player?
    private weak var art: Artwork?
    private var timer: Timer?
    private var picture: (album: String, data: Data)?
    private let lyrics = Lyrics()
    private var lyricsUntil = Date.distantPast      // the bar keeps asking while its lyrics view is open

    func start(player: Player, art: Artwork) {
        guard !Snapshot.testing, timer == nil else { return }       // hidden test runs stay off the bar
        self.player = player
        self.art = art
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(heard(_:)), name: Self.commandName,
                                                            object: nil, suspensionBehavior: .deliverImmediately)
        let timer = Timer(timeInterval: 0.5, repeats: true) { _ in Task { @MainActor in TouchBarLink.shared.report() } }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    @objc private func heard(_ note: Notification) {
        guard let player, let words = (note.object as? String)?.split(separator: " "), let command = words.first else { return }
        switch command {
        case "lyrics": lyricsUntil = Date().addingTimeInterval(6)
        case "toggle": player.toggle()
        case "next": player.next()
        case "previous": player.previous()
        case "shuffle": player.toggleShuffle()
        case "repeat": player.repeatMode = RepeatMode(rawValue: (player.repeatMode.rawValue + 1) % 3) ?? .off
        case "seek": if words.count > 1, let seconds = Double(words[1]) { player.seek(to: seconds) }
        default: break
        }
        report()
    }

    /// The cover, small; remade only when the album changes.
    private func cover(_ track: Track) -> Data? {
        if let picture, picture.album == track.albumID { return picture.data }
        guard let image = art?.image(for: track),
              let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 60, pixelsHigh: 60, bitsPerSample: 8, samplesPerPixel: 4,
                                            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
        else { return nil }     // not loaded yet: it is sent on a later turn
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        image.draw(in: NSRect(x: 0, y: 0, width: 60, height: 60))
        NSGraphicsContext.restoreGraphicsState()
        guard let data = bitmap.representation(using: .png, properties: [:]) else { return nil }
        picture = (track.albumID, data)
        return data
    }

    private static func plain(_ word: LyricWord) -> [Any] { [word.text, word.time, word.end, word.space] }

    private func report() {
        guard let player else { return }
        var info: [String: Any] = [:]
        if let track = player.current, let art {
            info = [
                "title": track.title, "artist": track.artist, "playing": player.isPlaying,
                "position": player.livePosition, "duration": player.duration,
                "shuffle": player.shuffle, "repeat": player.repeatMode.rawValue,
            ]
            if let colour = NSColor(playingAccent(track, art)).usingColorSpace(.sRGB) {
                info["accent"] = [Double(colour.redComponent), Double(colour.greenComponent), Double(colour.blueComponent)]
            }
            if let data = cover(track) { info["art"] = data }
            if Date() < lyricsUntil {
                lyrics.load(for: track)     // does nothing if this song's are already loaded
                if !lyrics.lines.isEmpty {
                    // The bar only reads the lines again when this changes.
                    info["lyricsID"] = "\(track.path)|\(lyrics.lines.count)|\(lyrics.credit)"
                    info["lyricLines"] = lyrics.lines.map { line -> [String: Any] in
                        ["t": line.time, "e": line.end ?? -1, "x": line.text, "r": line.right,
                         "w": line.words.map(Self.plain), "b": line.backing.map(Self.plain)]
                    }
                }
                info["lyricsState"] = !lyrics.lines.isEmpty ? "timed" : lyrics.loading ? "loading" : lyrics.unavailable ? "none" : "plain"
            }
        }
        DistributedNotificationCenter.default().postNotificationName(Self.stateName, object: nil, userInfo: info, deliverImmediately: true)
    }
}
