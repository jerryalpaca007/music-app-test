import Foundation
import AVFoundation
import CoreAudio
import MediaPlayer
import AppKit

/// The song position changes five times a second. It lives apart from Player so only time displays redraw.
@MainActor
final class PlaybackClock: ObservableObject {
    @Published var position: Double = 0
}

enum RepeatMode: Int { case off, all, one }

@MainActor
final class Player: ObservableObject {
    let clock = PlaybackClock()
    @Published var current: Track?
    @Published var queue: [Track] = [] { didSet { saveQueue() } }
    @Published var index = 0
    @Published var isPlaying = false
    var position: Double { get { clock.position } set { clock.position = newValue } }
    @Published var deviceRate: Double = 0
    @Published var volume: Float = 0.8 { didSet { engine.mainMixerNode.outputVolume = volume; save(volume, "volume") } }
    @Published var bitPerfect = true { didSet { save(bitPerfect, "bitPerfect"); bitPerfectChanged() } }
    @Published var shuffle = false { didSet { save(shuffle, "shuffle") } }
    @Published var repeatMode = RepeatMode.off { didSet { save(repeatMode.rawValue, "repeat"); reschedule() } }
    @Published var errorText: String?

    private let engine = AVAudioEngine()
    private let node = AVAudioPlayerNode()
    private var file: AVAudioFile?
    private var pending: (index: Int, track: Track, file: AVAudioFile)?
    private var gen = 0
    private var startOffset: Double = 0
    private var baseSample: Double = 0
    private var timer: Timer?
    private var originalRate: Double?
    private var waiting = false         // the last run's song is shown, but its file isn't opened until it's wanted
    private var saved = Date.distantPast

    init() {
        let d = UserDefaults.standard
        if Snapshot.testing { volume = 0; bitPerfect = false }   // test runs stay silent and leave the device alone
        else {
            if let v = d.object(forKey: "volume") as? Float { volume = v }
            if let b = d.object(forKey: "bitPerfect") as? Bool { bitPerfect = b }
            shuffle = d.bool(forKey: "shuffle")
            repeatMode = RepeatMode(rawValue: d.integer(forKey: "repeat")) ?? .off
        }
        engine.attach(node)
        engine.mainMixerNode.outputVolume = volume
        NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.configChanged() }
        }
        setupRemote()
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.remember() }
        }
    }

    // MARK: picking up where it was left
    private static var queueFile: URL { Library.supportDir.appendingPathComponent("queue.json") }
    private func saveQueue() {
        guard !Snapshot.testing, !queue.isEmpty else { return }
        try? JSONEncoder().encode(queue.map(\.path)).write(to: Self.queueFile, options: .atomic)
    }
    /// Which song, and how far into it.
    private func remember() {
        guard let t = current else { return }
        saved = Date()
        save(t.path, "resumeTrack"); save(position, "resumePosition")
    }
    /// Brings back last time's song and queue, paused. Files that have gone are left out.
    func restore(from tracks: [Track]) {
        let d = UserDefaults.standard
        guard current == nil, !Snapshot.testing || ProcessInfo.processInfo.environment["SHELF_RESUME"] != nil,
              let path = d.string(forKey: "resumeTrack") else { return }
        let by = Dictionary(tracks.map { ($0.path, $0) }, uniquingKeysWith: { a, _ in a })
        guard let t = by[path] else { return }
        let listed = (try? Data(contentsOf: Self.queueFile)).flatMap { try? JSONDecoder().decode([String].self, from: $0) } ?? []
        var q = listed.compactMap { by[$0] }
        if !q.contains(t) { q = [t] }
        queue = q; index = q.firstIndex(of: t) ?? 0; current = t
        position = max(0, min(d.double(forKey: "resumePosition"), t.duration - 1))
        deviceRate = currentDeviceRate()
        waiting = true
        updateNowPlaying()
    }

    var duration: Double { current?.duration ?? 0 }
    var progress: Double { duration > 0 ? min(1, position / duration) : 0 }
    var outputLabel: String {
        deviceRate > 0 ? String(format: "Output %.1f kHz", deviceRate / 1000).replacingOccurrences(of: ".0 kHz", with: " kHz") : "Output"
    }

    private func save(_ value: Any, _ key: String) { if !Snapshot.testing { UserDefaults.standard.set(value, forKey: key) } }
    private func bitPerfectChanged() {
        if bitPerfect, let f = file, current != nil { setDeviceRate(f.processingFormat.sampleRate) }
        else if !bitPerfect, let o = originalRate { setDeviceRate(o) }
    }

    // MARK: transport
    func play(_ tracks: [Track], at i: Int, shuffled: Bool? = nil) {
        guard tracks.indices.contains(i) else { return }
        if shuffled ?? shuffle {
            var rest = tracks; let first = rest.remove(at: i); rest.shuffle(); queue = [first] + rest; index = 0
        } else { queue = tracks; index = i }
        start(queue[index], from: 0)
    }

    func toggle() {
        guard let t = current else { return }
        if waiting { start(t, from: position); return }
        defer { remember() }
        if isPlaying { node.pause(); isPlaying = false } else { try? ensureEngine(); node.play(); isPlaying = true }
        updateNowPlaying()
    }

    func next() {
        guard !queue.isEmpty else { return }
        if index + 1 < queue.count { index += 1; start(queue[index], from: 0) }
        else if repeatMode == .all { index = 0; start(queue[index], from: 0) }
        else { stopAll() }
    }
    /// Turning shuffle on also mixes up what is still to come.
    func toggleShuffle() {
        shuffle.toggle()
        guard shuffle, index + 2 < queue.count else { return }
        queue.replaceSubrange((index + 1)..., with: queue[(index + 1)...].shuffled())
        reschedule()
    }
    func previous() {
        guard !queue.isEmpty else { return }
        if position > 3 || index == 0 { start(queue[index], from: 0) } else { index -= 1; start(queue[index], from: 0) }
    }
    func seek(to s: Double) {
        guard let t = current else { return }
        start(t, from: max(0, min(s, t.duration - 0.5)), keepPlaying: isPlaying)
    }
    func stopAll() {
        gen += 1; node.stop(); isPlaying = false; position = 0; remember(); waiting = false; current = nil; timer?.invalidate()
        if let o = originalRate { setDeviceRate(o) }
    }

    /// The position this instant, for things that move every frame. `position` ticks five times a second.
    var livePosition: Double {
        guard isPlaying, let t = node.lastRenderTime, t.isHostTimeValid,
              let p = node.playerTime(forNodeTime: t), p.sampleRate > 0 else { return position }
        let since = AVAudioTime.seconds(forHostTime: mach_absolute_time()) - AVAudioTime.seconds(forHostTime: t.hostTime)
        let played = (Double(p.sampleTime) - baseSample) / p.sampleRate + min(0.1, max(-0.1, since))
        return min(duration, max(0, startOffset + played))
    }

    // MARK: core
    private func start(_ t: Track, from seconds: Double, keepPlaying: Bool = true) {
        gen += 1; let g = gen
        node.stop(); pending = nil; waiting = false
        guard let f = try? AVAudioFile(forReading: t.url) else {
            errorText = "Can't open \(t.title)"; if keepPlaying { next() }; return
        }
        errorText = nil
        file = f; current = t
        let fmt = f.processingFormat
        if bitPerfect { setDeviceRate(fmt.sampleRate) } else { deviceRate = currentDeviceRate() }
        engine.stop()
        engine.disconnectNodeOutput(node)
        engine.connect(node, to: engine.mainMixerNode, format: fmt)
        do { try ensureEngine() } catch { errorText = "Audio engine: \(error.localizedDescription)"; return }
        let from = AVAudioFramePosition(seconds * fmt.sampleRate)
        startOffset = seconds; baseSample = 0; position = seconds
        let frames = AVAudioFrameCount(max(0, f.length - from))
        node.scheduleSegment(f, startingFrame: from, frameCount: frames, at: nil, completionCallbackType: .dataPlayedBack) { [weak self] _ in
            Task { @MainActor in self?.finished(g) }
        }
        scheduleNextIfCompatible(g)
        if keepPlaying { node.play(); isPlaying = true }
        startTimer(); updateNowPlaying(); remember()
    }

    /// The queue position that follows this song when it ends by itself.
    private var followingIndex: Int? {
        if repeatMode == .one { return index }
        if index + 1 < queue.count { return index + 1 }
        return repeatMode == .all && !queue.isEmpty ? 0 : nil
    }

    /// Replaces a song already lined up for gapless playback when something else should come next.
    private func reschedule() {
        guard current != nil, pending?.track.id != followingIndex.map({ queue[$0].id }) else { return }
        seek(to: position)
    }

    private func scheduleNextIfCompatible(_ g: Int) {
        guard let cur = file, let i = followingIndex else { return }
        let n = queue[i]
        guard n.sampleRate == current?.sampleRate, let nf = try? AVAudioFile(forReading: n.url),
              nf.processingFormat.sampleRate == cur.processingFormat.sampleRate,
              nf.processingFormat.channelCount == cur.processingFormat.channelCount else { return }
        pending = (i, n, nf)
        node.scheduleFile(nf, at: nil, completionCallbackType: .dataPlayedBack) { [weak self] _ in
            Task { @MainActor in self?.finished(g) }
        }
    }

    private func finished(_ g: Int) {
        guard g == gen else { return }
        if let p = pending {            // gapless hand-over: next file is already playing
            pending = nil
            index = p.index; current = p.track; file = p.file
            startOffset = 0; baseSample = currentSample(); position = 0
            scheduleNextIfCompatible(g)
            updateNowPlaying(); remember()
        } else if repeatMode == .one, queue.indices.contains(index) { start(queue[index], from: 0) }
        else { next() }
    }

    private func currentSample() -> Double {
        if let t = node.lastRenderTime, let p = node.playerTime(forNodeTime: t) { return Double(p.sampleTime) }
        return 0
    }

    private func ensureEngine() throws {
        if !engine.isRunning { engine.prepare(); try engine.start() }
    }

    private func configChanged() {
        guard let t = current, !engine.isRunning else { return }
        start(t, from: position, keepPlaying: isPlaying)
    }

    private func startTimer() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.isPlaying, let t = self.node.lastRenderTime, let p = self.node.playerTime(forNodeTime: t), p.sampleRate > 0 else { return }
                self.position = min(self.duration, self.startOffset + (Double(p.sampleTime) - self.baseSample) / p.sampleRate)
                if Date().timeIntervalSince(self.saved) > 5 { self.remember() }     // in case it is force-quit
            }
        }
    }

    // MARK: device sample rate (bit-perfect)
    private func outputDevice() -> AudioDeviceID {
        var dev = AudioDeviceID(0); var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var a = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size, &dev)
        return dev
    }
    func currentDeviceRate() -> Double {
        var r = Float64(0); var size = UInt32(MemoryLayout<Float64>.size)
        var a = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyNominalSampleRate, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        AudioObjectGetPropertyData(outputDevice(), &a, 0, nil, &size, &r)
        return r
    }
    private func availableRates() -> [AudioValueRange] {
        var a = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyAvailableNominalSampleRates, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var size = UInt32(0)
        guard AudioObjectGetPropertyDataSize(outputDevice(), &a, 0, nil, &size) == noErr, size > 0 else { return [] }
        var arr = [AudioValueRange](repeating: AudioValueRange(), count: Int(size) / MemoryLayout<AudioValueRange>.size)
        AudioObjectGetPropertyData(outputDevice(), &a, 0, nil, &size, &arr)
        return arr
    }
    /// Switch the DAC to the track's rate; if unsupported pick the nearest integer multiple, else the highest.
    func setDeviceRate(_ want: Double) {
        let cur = currentDeviceRate()
        if originalRate == nil { originalRate = cur }
        let ranges = availableRates()
        func supported(_ r: Double) -> Bool { ranges.contains { $0.mMinimum - 0.5 <= r && r <= $0.mMaximum + 0.5 } }
        var target = want
        if !supported(want) {
            let mult = (2...8).map { want * Double($0) }.first(where: supported)
            target = mult ?? (ranges.map { $0.mMaximum }.max() ?? cur)
        }
        if abs(cur - target) > 0.5 {
            var r = Float64(target)
            var a = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyNominalSampleRate, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
            AudioObjectSetPropertyData(outputDevice(), &a, 0, nil, UInt32(MemoryLayout<Float64>.size), &r)
            for _ in 0..<20 { if abs(currentDeviceRate() - target) < 0.5 { break }; Thread.sleep(forTimeInterval: 0.025) }
        }
        deviceRate = currentDeviceRate()
    }

    // MARK: device info for Settings
    var outputDeviceName: String {
        var a = AudioObjectPropertyAddress(mSelector: kAudioObjectPropertyName, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var name: Unmanaged<CFString>?; var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(outputDevice(), &a, 0, nil, &size, &name) == noErr, let n = name else { return "Unknown device" }
        return n.takeRetainedValue() as String
    }
    var supportedRates: [Double] {
        let ranges = availableRates()
        return [44100.0, 48000, 88200, 96000, 176400, 192000, 352800, 384000].filter { r in ranges.contains { $0.mMinimum - 0.5 <= r && r <= $0.mMaximum + 0.5 } }
    }

    // MARK: media keys / Now Playing
    private func setupRemote() {
        let c = MPRemoteCommandCenter.shared()
        c.playCommand.addTarget { [weak self] _ in Task { @MainActor in if self?.isPlaying == false { self?.toggle() } }; return .success }
        c.pauseCommand.addTarget { [weak self] _ in Task { @MainActor in if self?.isPlaying == true { self?.toggle() } }; return .success }
        c.togglePlayPauseCommand.addTarget { [weak self] _ in Task { @MainActor in self?.toggle() }; return .success }
        c.nextTrackCommand.addTarget { [weak self] _ in Task { @MainActor in self?.next() }; return .success }
        c.previousTrackCommand.addTarget { [weak self] _ in Task { @MainActor in self?.previous() }; return .success }
    }
    private func updateNowPlaying() {
        guard let t = current else { MPNowPlayingInfoCenter.default().nowPlayingInfo = nil; return }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = [
            MPMediaItemPropertyTitle: t.title, MPMediaItemPropertyArtist: t.artist, MPMediaItemPropertyAlbumTitle: t.album,
            MPMediaItemPropertyPlaybackDuration: t.duration, MPNowPlayingInfoPropertyElapsedPlaybackTime: position,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0]
    }
}
