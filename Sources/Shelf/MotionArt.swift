import SwiftUI
import AppKit
import AVFoundation

/// Looping video covers, like the ones in Apple Music.
///
/// A video called animated, motion or cover (.mp4 or .mov) in the album's folder is used first.
/// Otherwise the album's public Apple Music page is checked, and its video is saved in `motion/`
/// so it is only downloaded once. Apple offers no official way to ask for these, so this may stop
/// working if their pages change.
@MainActor
final class MotionArt: ObservableObject {
    static let shared = MotionArt()
    @Published var tick = 0
    private var found: [String: URL] = [:]
    private var missing: Set<String> = []
    private var loading: Set<String> = []

    private nonisolated static var folder: URL {
        let d = Library.supportDir.appendingPathComponent("motion")
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true); return d
    }

    /// Forget what was found, after the saved videos have been deleted.
    func reset() { found = [:]; missing = []; tick += 1 }

    /// The album's video if it is ready; otherwise starts looking for it.
    func video(for t: Track) -> URL? {
        let id = t.albumID
        if let u = found[id] { return u }
        if missing.contains(id) || loading.contains(id) { return nil }
        let local = URL(fileURLWithPath: t.path).deletingLastPathComponent()
        for name in ["animated", "motion", "cover"] {
            for ext in ["mp4", "mov"] {
                let u = local.appendingPathComponent(name + "." + ext)
                if FileManager.default.fileExists(atPath: u.path) { loading.insert(id); finish(id, u); return nil }
            }
        }
        let saved = Self.folder.appendingPathComponent(stableKey(id) + ".mp4")
        if FileManager.default.fileExists(atPath: saved.path) { loading.insert(id); finish(id, saved); return nil }
        let none = Self.folder.appendingPathComponent(stableKey(id) + ".none")
        if FileManager.default.fileExists(atPath: none.path) || !(UserDefaults.standard.object(forKey: "onlineLookups") as? Bool ?? true) { return nil }
        loading.insert(id)
        let artist = t.albumArtist, album = t.album
        Task.detached(priority: .utility) {
            let result = await Self.fetch(artist: artist, album: album, to: saved)
            if result == .none { try? Data().write(to: none) }
            await self.finish(id, result == .saved ? saved : nil)
        }
        return nil
    }

    private func finish(_ id: String, _ url: URL?) {
        DispatchQueue.main.async {       // never publish while a view is still being drawn
            if let url { self.found[id] = url } else { self.missing.insert(id) }
            self.loading.remove(id); self.tick += 1
        }
    }

    // MARK: looking it up

    enum Result { case saved, none, unreachable }

    private nonisolated static let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.httpAdditionalHeaders = ["User-Agent": "Mozilla/5.0 (Macintosh) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15"]
        c.timeoutIntervalForRequest = 20
        return URLSession(configuration: c)
    }()

    private nonisolated static func text(_ url: URL) async -> String? {
        guard let (d, r) = try? await session.data(from: url), (r as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return String(data: d, encoding: .utf8)
    }

    private nonisolated static func fetch(artist: String, album: String, to file: URL) async -> Result {
        var search = URLComponents(string: "https://itunes.apple.com/search")!
        search.queryItems = [.init(name: "term", value: artist + " " + bare(album)), .init(name: "entity", value: "album"), .init(name: "limit", value: "15")]
        guard let url = search.url, let body = await text(url),
              let json = try? JSONSerialization.jsonObject(with: Data(body.utf8)) as? [String: Any],
              let results = json["results"] as? [[String: Any]] else { return .unreachable }
        // the same artist and the same album; the exact edition first, then others of it
        let mine = plain(artist)
        let same = results.filter { r in
            let a = plain(r["artistName"] as? String ?? "")
            return !a.isEmpty && (a.hasPrefix(mine) || mine.hasPrefix(a)) && plain(bare(r["collectionName"] as? String ?? "")) == plain(bare(album))
        }
        let ordered = same.filter { plain($0["collectionName"] as? String ?? "") == plain(album) } + same.filter { plain($0["collectionName"] as? String ?? "") != plain(album) }
        var reached = true
        for hit in ordered.prefix(3) {
            guard let address = hit["collectionViewUrl"] as? String, let page = URL(string: address) else { continue }
            guard let html = await text(page) else { reached = false; continue }
            guard let master = squareVideo(in: html) else { continue }
            guard let video = await download(master) else { return .unreachable }
            do { try video.write(to: file, options: .atomic); return .saved } catch { return .unreachable }
        }
        return reached ? .none : .unreachable
    }

    /// The wide video at the head of an artist's Apple Music page, for those who have one.
    nonisolated static func artistVideo(_ artist: String, to file: URL) async -> Result {
        var search = URLComponents(string: "https://itunes.apple.com/search")!
        search.queryItems = [.init(name: "term", value: artist), .init(name: "entity", value: "musicArtist"), .init(name: "limit", value: "5")]
        guard let url = search.url, let body = await text(url),
              let json = try? JSONSerialization.jsonObject(with: Data(body.utf8)) as? [String: Any],
              let results = json["results"] as? [[String: Any]] else { return .unreachable }
        guard let address = results.first(where: { plain($0["artistName"] as? String ?? "") == plain(artist) })?["artistLinkUrl"] as? String,
              let page = URL(string: address) else { return .none }
        guard let html = await text(page) else { return .unreachable }
        guard let master = squareVideo(in: html, called: "motionArtistWide16x9") ?? squareVideo(in: html, called: "motionArtistFullscreen16x9") else { return .none }
        guard let video = await download(master, upTo: 1300) else { return .unreachable }
        do { try video.write(to: file, options: .atomic); return .saved } catch { return .unreachable }
    }

    private nonisolated static func squareVideo(in html: String, called name: String = "motionDetailSquare") -> URL? {
        guard let start = html.range(of: "\"" + name + "\":"),
              let key = html.range(of: "\"video\":\"", range: start.upperBound..<html.endIndex),
              let end = html.range(of: "\"", range: key.upperBound..<html.endIndex) else { return nil }
        let s = String(html[key.upperBound..<end.lowerBound])
        return s.hasPrefix("https://") && s.hasSuffix(".m3u8") ? URL(string: s) : nil
    }

    /// Picks a medium-sized H.264 version from the playlist. Each version is a single MP4 file.
    private nonisolated static func download(_ master: URL, upTo width: Int = 800) async -> Data? {
        guard let list = await text(master) else { return nil }
        let lines = list.components(separatedBy: .newlines)
        var choices: [(width: Int, rate: Int, url: URL)] = []
        for (i, line) in lines.enumerated() where line.hasPrefix("#EXT-X-STREAM-INF") && line.contains("avc1") && i + 1 < lines.count {
            func number(_ pattern: String) -> Int {
                line.range(of: pattern, options: .regularExpression).map { Int(line[$0].drop { !$0.isNumber }.prefix { $0.isNumber }) ?? 0 } ?? 0
            }
            if let u = URL(string: lines[i + 1], relativeTo: master) { choices.append((number("RESOLUTION=[0-9]+"), number("[:,]BANDWIDTH=[0-9]+"), u.absoluteURL)) }
        }
        let fitting = choices.filter { $0.width <= width }
        guard let pick = (fitting.isEmpty ? choices : fitting).max(by: { ($0.width, $0.rate) < ($1.width, $1.rate) }),
              let media = await text(pick.url),
              let map = media.range(of: "#EXT-X-MAP:URI=\"[^\"]+\"", options: .regularExpression),
              let name = media[map].split(separator: "\"").last,
              let file = URL(string: String(name), relativeTo: pick.url),
              let (data, r) = try? await session.data(from: file.absoluteURL), (r as? HTTPURLResponse)?.statusCode == 200,
              data.count < 60_000_000 else { return nil }
        return data
    }

    /// The title without "(Deluxe)", "[Remastered]", "- Single" and the like.
    private nonisolated static func bare(_ s: String) -> String {
        s.replacingOccurrences(of: "\\s*[\\(\\[][^\\)\\]]*[\\)\\]]|\\s+-\\s+(Single|EP)$", with: "", options: [.regularExpression, .caseInsensitive])
    }
    private nonisolated static func plain(_ s: String) -> String {
        String(s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).replacingOccurrences(of: "&", with: "and").filter { $0.isLetter || $0.isNumber })
    }
}

/// Lays the album's video, if it has one, over the still cover.
struct MotionCover: View {
    let track: Track
    @ObservedObject private var motion = MotionArt.shared
    @AppStorage("motionArt") private var on = true
    @Environment(\.isEnabled) private var enabled      // false while something covers the page
    var body: some View {
        if on, let url = motion.video(for: track) {
            LoopingVideo(url: url, playing: enabled).id(url).allowsHitTesting(false)
        }
    }
}

/// A silent, endlessly repeating video. It stops while its window can't be seen.
struct LoopingVideo: NSViewRepresentable {
    let url: URL
    let playing: Bool

    final class Screen: NSView {
        let player = AVQueuePlayer()
        private var looper: AVPlayerLooper?
        private var watch: NSObjectProtocol?
        var wanted = true { didSet { update() } }

        init(url: URL) {
            super.init(frame: .zero)
            let layer = AVPlayerLayer(player: player)
            layer.videoGravity = .resizeAspectFill
            self.layer = layer
            wantsLayer = true
            player.isMuted = true
            player.preventsDisplaySleepDuringVideoPlayback = false
            player.allowsExternalPlayback = false
            looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: url))
        }
        required init?(coder: NSCoder) { nil }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let w = watch { NotificationCenter.default.removeObserver(w); watch = nil }
            if let window {
                watch = NotificationCenter.default.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: window, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.update() }
                }
            }
            update()
        }
        private func update() {
            let visible = window.map { Snapshot.testing || $0.occlusionState.contains(.visible) } ?? false
            if wanted && visible { player.play() } else { player.pause() }
        }
    }

    func makeNSView(context: Context) -> Screen { Screen(url: url) }
    func updateNSView(_ v: Screen, context: Context) { v.wanted = playing }
    static func dismantleNSView(_ v: Screen, coordinator: ()) { v.player.pause() }
}
