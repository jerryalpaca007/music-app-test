import Foundation

struct Track: Identifiable, Codable, Hashable {
    var id: String { path }
    let path: String
    var title: String
    var artist: String
    var albumArtist: String
    var album: String
    var genre: String
    var year: String
    var trackNo: Int
    var discNo: Int
    var duration: Double
    var sampleRate: Double
    var bitDepth: Int

    var url: URL { URL(fileURLWithPath: path) }
    var albumID: String { albumArtist + "\u{1F}" + album }
    var formatLabel: String {
        let khz = sampleRate / 1000
        let k = khz.truncatingRemainder(dividingBy: 1) == 0 ? String(Int(khz)) : String(format: "%.1f", khz)
        return "FLAC \(bitDepth)/\(k)"
    }
    var timeString: String { Track.fmt(duration) }
    static func fmt(_ s: Double) -> String {
        guard s.isFinite, s >= 0 else { return "0:00" }
        let t = Int(s.rounded()); return "\(t / 60):" + String(format: "%02d", t % 60)
    }
}

struct Album: Identifiable, Hashable {
    let id: String
    let title: String
    let artist: String
    let year: String
    let genre: String
    let tracks: [Track]
    var duration: Double { tracks.reduce(0) { $0 + $1.duration } }
    var totalLabel: String { "\(Int((duration / 60).rounded())) min" }
}

struct Artist: Identifiable, Hashable {
    let id: String
    let name: String
    let albums: [Album]
    var tracks: [Track] { albums.flatMap { $0.tracks } }
}

struct Genre: Identifiable, Hashable {
    let id: String
    let name: String
    let tracks: [Track]
    var artists: [String] { Array(Set(tracks.map { $0.albumArtist })).sorted() }
}
