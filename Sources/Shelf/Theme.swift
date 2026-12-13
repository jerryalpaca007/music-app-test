import SwiftUI
import AppKit

enum Theme {
    static let bg = Color(red: 0.039, green: 0.039, blue: 0.039)
    static let bar = Color(red: 0.051, green: 0.051, blue: 0.051)
    static let idle = Color(white: 0.72)          // accent while nothing is playing
    static let dim = Color.white.opacity(0.55)
    static let hair = Color.white.opacity(0.1)
}

func stableKey(_ s: String) -> String {
    var h: UInt64 = 0xcbf29ce484222325
    for b in s.utf8 { h ^= UInt64(b); h = h &* 0x100000001b3 }
    return String(h, radix: 16)
}

func placeholderColors(_ id: String) -> [Color] {
    let h = Double(UInt64(stableKey(id), radix: 16)! % 360) / 360
    return [Color(hue: h, saturation: 0.55, brightness: 0.75), Color(hue: (h + 0.12).truncatingRemainder(dividingBy: 1), saturation: 0.7, brightness: 0.3)]
}

extension NSImage {
    /// A vivid colour drawn from the artwork, kept bright enough for a dark UI.
    func vividColor() -> Color {
        guard let cg = cgImage(forProposedRect: nil, context: nil, hints: nil) else { return Theme.idle }
        let n = 16
        var px = [UInt8](repeating: 0, count: n * n * 4)
        guard let ctx = CGContext(data: &px, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return Theme.idle }
        ctx.interpolationQuality = .medium
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: n, height: n))
        var r = 0.0, g = 0.0, b = 0.0, w = 0.0
        for i in 0..<(n * n) {
            let pr = Double(px[i*4]) / 255, pg = Double(px[i*4+1]) / 255, pb = Double(px[i*4+2]) / 255
            let mx = max(pr, pg, pb), mn = min(pr, pg, pb)
            let sat = mx == 0 ? 0 : (mx - mn) / mx
            let wt = sat * sat * mx + 0.001
            r += pr * wt; g += pg * wt; b += pb * wt; w += wt
        }
        let c = NSColor(red: r / w, green: g / w, blue: b / w, alpha: 1)
        var h: CGFloat = 0, s: CGFloat = 0, br: CGFloat = 0, a: CGFloat = 0
        c.usingColorSpace(.deviceRGB)?.getHue(&h, saturation: &s, brightness: &br, alpha: &a)
        return Color(hue: Double(h), saturation: Double(max(s, 0.55)), brightness: Double(min(max(br, 0.7), 0.95)))
    }
}

@MainActor
enum AccentStore {
    static var cache: [String: Color] = [:]
    static func color(id: String, image: NSImage?) -> Color {
        if let c = cache[id] { return c }
        guard let image else { return Theme.idle }
        let c = image.vividColor(); cache[id] = c; return c
    }
}

struct Cover: View {
    @EnvironmentObject var art: Artwork
    let id: String
    let path: String?
    var large = false                   // shown big enough to need the full picture
    var body: some View {
        let _ = art.tick
        Color.clear.overlay {
            if let img = large ? art.full(id: id, path: path) : art.image(id: id, path: path) {
                Image(nsImage: img).resizable().scaledToFill().allowsHitTesting(false)
            } else {
                LinearGradient(colors: placeholderColors(id), startPoint: .topLeading, endPoint: .bottomTrailing)
            }
        }
        .clipped()
        .contentShape(Rectangle())
    }
}

struct Scrubber: View {
    var value: Double
    var height: CGFloat = 3
    var tint: Color?                    // defaults to the accent of what is playing
    @Environment(\.accent) private var accent
    var live = false                    // report while dragging, not only on release
    var onSeek: (Double) -> Void
    @State private var dragging: Double?
    var body: some View {
        GeometryReader { g in
            let v = dragging ?? value
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.2))
                Capsule().fill(tint ?? accent).frame(width: max(0, g.size.width * v))
            }
            .frame(height: height).frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { let x = min(1, max(0, $0.location.x / g.size.width)); dragging = x; if live { onSeek(x) } }
                .onEnded { let x = min(1, max(0, $0.location.x / g.size.width)); dragging = nil; onSeek(x) })
        }
        .frame(height: 16)
    }
}

/// The colour taken from the playing track's artwork, used everywhere something is highlighted.
private struct AccentKey: EnvironmentKey { static let defaultValue = Theme.idle }
extension EnvironmentValues {
    var accent: Color {
        get { self[AccentKey.self] }
        set { self[AccentKey.self] = newValue }
    }
}
@MainActor
func playingAccent(_ track: Track?, _ art: Artwork) -> Color {
    track.map { AccentStore.color(id: $0.albumID, image: art.image(for: $0)) } ?? Theme.idle
}

struct Eyebrow: ViewModifier {
    func body(content: Content) -> some View {
        content.font(.system(size: 11, weight: .medium)).tracking(2).textCase(.uppercase).foregroundStyle(Theme.dim)
    }
}
extension View { func eyebrow() -> some View { modifier(Eyebrow()) } }

/// Follows the NSScrollView behind a SwiftUI ScrollView.
@MainActor
final class ScrollTracker: ObservableObject {
    @Published var start: CGFloat = 0        // how far down, 0...1
    @Published var visible: CGFloat = 1      // share of the content on screen
    private weak var scroll: NSScrollView?
    private var watchers: [NSObjectProtocol] = []

    func attach(_ view: NSScrollView) {
        guard scroll !== view else { return update() }
        watchers.forEach(NotificationCenter.default.removeObserver)
        scroll = view
        view.contentView.postsBoundsChangedNotifications = true
        view.documentView?.postsFrameChangedNotifications = true
        let watch = { [weak self] (name: Notification.Name, object: Any?) -> NSObjectProtocol in
            NotificationCenter.default.addObserver(forName: name, object: object, queue: .main) { _ in
                DispatchQueue.main.async { self?.update() }
            }
        }
        watchers = [watch(NSView.boundsDidChangeNotification, view.contentView),
                    watch(NSView.frameDidChangeNotification, view.documentView)]
        update()
    }

    func update() {
        guard let scroll, let doc = scroll.documentView else { return }
        let clip = scroll.contentView.bounds
        let range = doc.frame.height - clip.height
        let v = min(1, clip.height / max(1, doc.frame.height))
        let y = doc.isFlipped ? clip.minY : range - clip.minY
        let s = range > 0 ? min(1, max(0, y / range)) : 0
        if abs(v - visible) > 0.0005 { visible = v }
        if abs(s - start) > 0.0005 { start = s }
    }

    func move(to fraction: CGFloat) {
        guard let scroll, let doc = scroll.documentView else { return }
        let range = max(0, doc.frame.height - scroll.contentView.bounds.height)
        let f = min(1, max(0, fraction))
        scroll.contentView.scroll(to: NSPoint(x: 0, y: (doc.isFlipped ? f : 1 - f) * range))
        scroll.reflectScrolledClipView(scroll.contentView)
    }
}

/// Put inside a ScrollView's content so the tracker can find the scroll view.
struct ScrollProbe: NSViewRepresentable {
    let tracker: ScrollTracker
    final class Probe: NSView {
        var tracker: ScrollTracker?
        override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); find() }
        func find() {
            DispatchQueue.main.async { [weak self] in
                guard let self, let scroll = self.enclosingScrollView else { return }
                self.tracker?.attach(scroll)
            }
        }
    }
    func makeNSView(context: Context) -> Probe { let v = Probe(); v.tracker = tracker; return v }
    func updateNSView(_ view: Probe, context: Context) { view.find() }
}

/// A scroll bar that is always on screen when there is something to scroll.
struct ScrollBar: View {
    @ObservedObject var tracker: ScrollTracker
    @State private var over = false
    @State private var grab: CGFloat?        // where inside the thumb the drag began
    var body: some View {
        GeometryReader { g in
            let thumb = max(36, g.size.height * tracker.visible)
            let travel = max(1, g.size.height - thumb)
            let top = travel * tracker.start
            ZStack(alignment: .top) {
                Capsule().fill(Color.white.opacity(0.08)).frame(width: over ? 8 : 6)
                Capsule().fill(Color.white.opacity(over || grab != nil ? 0.6 : 0.35))
                    .frame(width: over ? 8 : 6, height: thumb).offset(y: top)
            }
            .frame(width: 14, height: g.size.height)
            .contentShape(Rectangle())
            .onHover { over = $0 }
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { d in
                    let hold = grab ?? ((top...(top + thumb)).contains(d.startLocation.y) ? d.startLocation.y - top : thumb / 2)
                    grab = hold
                    tracker.move(to: (d.location.y - hold) / travel)
                }
                .onEnded { _ in grab = nil })
        }
        .frame(width: 14)
        .padding(.vertical, 4)
        .opacity(tracker.visible < 0.999 ? 1 : 0)
        .allowsHitTesting(tracker.visible < 0.999)
    }
}

/// A vertical ScrollView with that scroll bar. `inset` keeps the content clear of it.
struct BarScroll<Content: View>: View {
    var inset: CGFloat = 0
    @ViewBuilder let content: Content
    @State private var tracker = ScrollTracker()       // not observed here, so scrolling redraws only the bar
    var body: some View {
        ScrollView(showsIndicators: false) {
            content
                .padding(.trailing, inset)
                .background(alignment: .top) { ScrollProbe(tracker: tracker).frame(width: 1, height: 1) }
        }
        .overlay(alignment: .trailing) { ScrollBar(tracker: tracker) }
    }
}

/// Two-finger swipes (and mouse wheels) over this view. Reports the total travel of the gesture,
/// including the trackpad's glide, then says when it has stopped.
struct TrackpadSwipe: NSViewRepresentable {
    var active = true
    var stuck: () -> Bool = { false }      // pushed past the end of a row, with nowhere to go
    var changed: (CGSize) -> Void
    var ended: () -> Void

    final class Catcher: NSView {
        var active = true
        var stuck: () -> Bool = { false }
        private var spent = false       // this swipe is over; ignore the rest of its coasting
        var changed: (CGSize) -> Void = { _ in }
        var ended: () -> Void = {}
        private var monitor: Any?
        private var total = CGSize.zero
        private var stop: DispatchWorkItem?

        override func hitTest(_ point: NSPoint) -> NSView? { nil }      // clicks pass through

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let m = monitor { NSEvent.removeMonitor(m); monitor = nil }
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] e in
                guard let self, self.active, e.window === self.window,
                      self.bounds.contains(self.convert(e.locationInWindow, from: nil)) else { return e }
                // a mouse wheel moves in notches and only one way, so it counts as sideways
                if e.hasPreciseScrollingDeltas { self.feed(e.scrollingDeltaX, e.scrollingDeltaY, coasting: !e.momentumPhase.isEmpty) }
                else { self.feed((e.scrollingDeltaX + e.scrollingDeltaY) * 40, 0) }
                // fingers lifted while pulled past the end: go back now, not after the coasting
                if (e.phase.contains(.ended) || e.phase.contains(.cancelled)) && self.stuck() { self.finish() }
                return nil
            }
        }

        func feed(_ dx: CGFloat, _ dy: CGFloat, coasting: Bool = false) {
            if coasting && spent { return }
            guard dx != 0 || dy != 0 else { return }
            spent = false
            total.width += dx; total.height += dy
            changed(total)
            if coasting && stuck() { finish(); return }
            stop?.cancel()
            let work = DispatchWorkItem { [weak self] in self?.total = .zero; self?.ended() }
            stop = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: work)
        }

        private func finish() {
            stop?.cancel()
            spent = true
            total = .zero
            ended()
        }
    }

    func makeNSView(context: Context) -> Catcher { let v = Catcher(); updateNSView(v, context: context); return v }
    func updateNSView(_ v: Catcher, context: Context) { v.active = active; v.stuck = stuck; v.changed = changed; v.ended = ended }
}
