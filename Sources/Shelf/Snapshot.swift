import AppKit
import SwiftUI

/// Test driver, off unless SHELF_SCRIPT is set. Runs the app invisibly and muted, sends real
/// mouse events to its own window, and saves screenshots.
/// Script commands, separated by ";": size W H | wait S | click X Y | drag X Y X2 Y2 | swipe X Y DX DY | flick X Y DX DY | bench scroll|spin STEP | move X Y | play | state | cpu S | faint | shot PATH | snap PATH | mini PATH | menu PATH | scroll F | esc | type TEXT | key return,down,up,cmdf
/// Coordinates are window points measured from the top left.
@MainActor
enum Snapshot {
    static let script = ProcessInfo.processInfo.environment["SHELF_SCRIPT"]
    static var testing: Bool { script != nil }
    private static var started = false
    private static var serial = 0

    static func runIfRequested(library: Library, player: Player) {
        guard let script, !started else { return }
        started = true
        setvbuf(stdout, nil, _IOLBF, 0)
        NSApp.setActivationPolicy(.accessory)
        hide()
        Task {
            while library.tracks.isEmpty { try? await Task.sleep(nanoseconds: 300_000_000) }
            for command in script.split(separator: ";") {
                let p = command.split(separator: " ", maxSplits: 1).map(String.init)
                let rest = p.count > 1 ? p[1] : ""
                let n = rest.split(separator: " ").compactMap { Double($0) }
                hide()
                guard let w = NSApp.windows.first(where: { $0.canBecomeMain }), let v = w.contentView else { print("no window"); exit(1) }
                switch p.first ?? "" {
                case "size": w.setContentSize(NSSize(width: n[0], height: n[1]))
                case "wait": try? await Task.sleep(nanoseconds: UInt64(n[0] * 1_000_000_000))
                case "click":
                    w.makeKey()
                    send([.mouseMoved, .leftMouseDown], x: n[0], y: n[1], to: w, height: v.bounds.height)
                    try? await Task.sleep(nanoseconds: 80_000_000)
                    send([.leftMouseDragged], x: n[0], y: n[1], to: w, height: v.bounds.height)
                    try? await Task.sleep(nanoseconds: 80_000_000)
                    send([.leftMouseUp], x: n[0], y: n[1], to: w, height: v.bounds.height)
                case "drag":
                    w.makeKey()
                    send([.mouseMoved, .leftMouseDown], x: n[0], y: n[1], to: w, height: v.bounds.height)
                    for step in 1...10 {
                        try? await Task.sleep(nanoseconds: 30_000_000)
                        let f = Double(step) / 10
                        send([.leftMouseDragged], x: n[0] + (n[2] - n[0]) * f, y: n[1] + (n[3] - n[1]) * f, to: w, height: v.bounds.height)
                    }
                    try? await Task.sleep(nanoseconds: 200_000_000)     // held still, so it isn't a flick
                    send([.leftMouseDragged, .leftMouseUp], x: n[2], y: n[3], to: w, height: v.bounds.height)
                    try? await Task.sleep(nanoseconds: 300_000_000)
                case "swipe":   // skips the event system: hands the travel to the swipe view under the point
                    let point = NSPoint(x: n[0], y: v.bounds.height - n[1])
                    guard let c = catchers(in: v).first(where: { $0.bounds.contains($0.convert(point, from: nil)) }) else { print("no swipe view here"); break }
                    for _ in 1...10 { c.feed(n[2] / 10, n[3] / 10); try? await Task.sleep(nanoseconds: 16_000_000) }
                case "bench":   // "bench scroll STEP" or "bench spin STEP": 180 frames, and how long each kept the app busy
                    let spin = rest.hasPrefix("spin"), hover = rest.hasPrefix("hover"), by = n.last ?? 12
                    let list = scrollViews(in: v).filter { $0.documentView != nil }.max { $0.documentView!.frame.height < $1.documentView!.frame.height }
                    let catcher = catchers(in: v).first
                    var late: [Double] = []
                    let used = cpuSeconds()
                    for i in 1...180 {
                        let t0 = CFAbsoluteTimeGetCurrent()
                        if hover { if i % 3 == 0 { NotificationCenter.default.post(name: .init("benchHover"), object: i / 3) } }
                        else if spin { catcher?.feed(-by, 0) }
                        else if let list { list.contentView.scroll(to: NSPoint(x: 0, y: by * Double(i))); list.reflectScrolledClipView(list.contentView) }
                        try? await Task.sleep(nanoseconds: 16_000_000)
                        late.append((CFAbsoluteTimeGetCurrent() - t0) * 1000)
                    }
                    late.sort()
                    print(String(format: "bench %@: median %.0f ms, 95th %.0f ms, worst %.0f ms, over 33 ms %d/180, cpu %.0f ms a frame",
                                 hover ? "hover" : spin ? "spin" : "scroll", late[90], late[171], late[179], late.filter { $0 > 33 }.count, (cpuSeconds() - used) / 180 * 1000))
                case "flick":   // a swipe, then the trackpad's coasting, which carries on while the script does
                    let at = NSPoint(x: n[0], y: v.bounds.height - n[1])
                    guard let c = catchers(in: v).first(where: { $0.bounds.contains($0.convert(at, from: nil)) }) else { print("no swipe view here"); break }
                    for _ in 1...10 { c.feed(n[2] / 10, n[3] / 10); try? await Task.sleep(nanoseconds: 16_000_000) }
                    Task { @MainActor in for _ in 1...300 { c.feed(n[2] / 60, n[3] / 60, coasting: true); try? await Task.sleep(nanoseconds: 16_000_000) } }
                case "move": send([.mouseMoved], x: n[0], y: n[1], to: w, height: v.bounds.height)
                case "play":
                    let a = library.albums.first { $0.tracks.count > 3 } ?? library.albums[0]
                    player.play(a.tracks, at: 1)
                case "repeat": player.repeatMode = RepeatMode(rawValue: Int(n[0])) ?? .off
                case "shuffle": player.toggleShuffle()
                case "playlist":   // "playlist N": a playlist from every 7th song, N of them
                    Playlists.shared.create("Road trip", with: Array(library.tracks.enumerated().filter { $0.offset % 7 == 0 }.map(\.element).prefix(Int(n.first ?? 6))))
                case "next": player.next()
                case "seek": player.seek(to: n[0] * player.duration)
                case "order": print("order", player.queue.map { $0.title.prefix(10) }.joined(separator: " / "))
                case "song":
                    if let t = library.tracks.first(where: { $0.title.trimmingCharacters(in: .whitespaces) == rest }) { player.play([t], at: 0) }
                case "state":
                    print("state playing=\(player.isPlaying) track=\(player.current?.title ?? "-") artist=\(player.current?.artist ?? "-") pos=\(Int(player.position)) queue=\(player.queue.count) index=\(player.index)")
                case "shot": shot(v, rest)
                case "popover":   // an open popover is a window of its own
                    if let c = NSApp.windows.first(where: { String(describing: type(of: $0)).contains("Popover") })?.contentView { shot(c, rest) }
                    else { print("no popover") }
                case "snap":   // the window as the system composites it, 3D transforms included
                    keepVisible = true
                    w.alphaValue = 1; w.setFrameOrigin(NSPoint(x: -5000, y: -5000))
                    try? await Task.sleep(nanoseconds: 500_000_000)
                    snap(w, rest)
                    keepVisible = false; hide()
                case "menu":   // opens the real menu-bar popup and captures that window, chrome and all
                    func button(_ v: NSView) -> NSStatusBarButton? { (v as? NSStatusBarButton) ?? v.subviews.lazy.compactMap(button).first }
                    guard let item = NSApp.windows.compactMap({ $0.contentView.flatMap(button) }).first else { print("no menu item"); break }
                    item.performClick(nil)
                    try? await Task.sleep(nanoseconds: 2_000_000_000)
                    if let popup = NSApp.windows.first(where: { $0.isVisible && $0 is StatusMenu.Panel }) {
                        print("popup", popup.frame)
                        snap(popup, rest)
                        let before = cpuSeconds()
                        try? await Task.sleep(nanoseconds: 3_000_000_000)
                        print(String(format: "cpu open %.0f%%", (cpuSeconds() - before) / 3 * 100))
                        snap(popup, rest + ".later.png")
                    } else { print("no popup", NSApp.windows.map { $0.className }) }
                    item.performClick(nil)
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                    let shut = cpuSeconds()
                    try? await Task.sleep(nanoseconds: 3_000_000_000)
                    print(String(format: "cpu shut %.0f%%, popups left %d", (cpuSeconds() - shut) / 3 * 100, NSApp.windows.filter { $0.isVisible && $0 is StatusMenu.Panel }.count))
                case "scroll":   // fraction of the longest list on the page
                    let lists = scrollViews(in: v).filter { $0.documentView != nil }
                    if let s = lists.max(by: { $0.documentView!.frame.height < $1.documentView!.frame.height }), let doc = s.documentView {
                        let range = max(0, doc.frame.height - s.contentView.bounds.height)
                        s.contentView.scroll(to: NSPoint(x: 0, y: (doc.isFlipped ? n[0] : 1 - n[0]) * range))
                        s.reflectScrolledClipView(s.contentView)
                    }
                case "type", "key":     // type text, or one of: return down up cmdf
                    w.makeKey()
                    let special: [String: (String, UInt16, NSEvent.ModifierFlags)] = ["return": ("\r", 36, []), "down": ("\u{F701}", 125, [.function, .numericPad]),
                                                                                  "up": ("\u{F700}", 126, [.function, .numericPad]), "cmdf": ("f", 3, .command)]
                    let keys = p[0] == "key" ? [special[rest] ?? ("", 0, [])] : rest.map { (String($0), UInt16(0), NSEvent.ModifierFlags()) }
                    for (chars, code, flags) in keys {
                        if let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
                                                    windowNumber: w.windowNumber, context: nil, characters: chars, charactersIgnoringModifiers: chars, isARepeat: false, keyCode: code) {
                            NSApp.postEvent(e, atStart: false)
                        }
                        try? await Task.sleep(nanoseconds: 60_000_000)
                    }
                case "esc":
                    w.makeKey()
                    if let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                windowNumber: w.windowNumber, context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53) {
                        NSApp.postEvent(e, atStart: false)
                    }
                case "cpu":
                    let before = cpuSeconds()
                    try? await Task.sleep(nanoseconds: UInt64(n[0] * 1_000_000_000))
                    print(String(format: "cpu %.0f%% of one core", (cpuSeconds() - before) / n[0] * 100))
                case "faint":   // on screen but nearly invisible, so the window really renders while measuring
                    NSApp.windows.filter { $0.canBecomeMain }.forEach { $0.setFrameOrigin(NSPoint(x: 0, y: 0)); $0.alphaValue = 0.02; $0.ignoresMouseEvents = false; $0.orderFrontRegardless() }
                    keepVisible = true
                case "mini":
                    let host = NSHostingView(rootView: MiniPlayerView().environmentObject(library).environmentObject(player).environmentObject(Artwork.shared).environmentObject(OnlineArt.shared).environmentObject(player.clock))
                    host.frame = NSRect(origin: .zero, size: host.fittingSize)
                    host.layoutSubtreeIfNeeded()
                    shot(host, rest)
                default: print("unknown command", command)
                }
                try? await Task.sleep(nanoseconds: 250_000_000)
            }
            fflush(stdout)
            exit(0)
        }
    }

    private static var keepVisible = false
    private static func scrollViews(in v: NSView) -> [NSScrollView] {
        (v as? NSScrollView).map { [$0] } ?? v.subviews.flatMap(scrollViews)
    }
    private static func catchers(in v: NSView) -> [TrackpadSwipe.Catcher] {
        (v as? TrackpadSwipe.Catcher).map { [$0] } ?? v.subviews.flatMap(catchers)
    }
    private static func cpuSeconds() -> Double {
        var u = rusage(); getrusage(RUSAGE_SELF, &u)
        return Double(u.ru_utime.tv_sec + u.ru_stime.tv_sec) + Double(u.ru_utime.tv_usec + u.ru_stime.tv_usec) / 1e6
    }

    private static func hide() {
        if keepVisible { return }
        NSApp.windows.forEach { $0.alphaValue = 0; $0.ignoresMouseEvents = true; $0.setFrameOrigin(NSPoint(x: -5000, y: -5000)) }
    }

    private static func send(_ types: [NSEvent.EventType], x: Double, y: Double, to w: NSWindow, height: CGFloat) {
        for type in types {
            serial += 1
            guard let e = NSEvent.mouseEvent(with: type, location: NSPoint(x: x, y: height - y), modifierFlags: [],
                                             timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber,
                                             context: nil, eventNumber: serial, clickCount: type == .mouseMoved ? 0 : 1,
                                             pressure: type == .leftMouseDown ? 1 : 0) else { continue }
            NSApp.postEvent(e, atStart: false)
        }
    }

    private typealias Capture = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
    private static func snap(_ w: NSWindow, _ path: String) {
        // Looked up by name: newer SDKs hide it, and capturing our own window needs no permission.
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage") else { print("no capture"); return }
        let capture = unsafeBitCast(symbol, to: Capture.self)
        guard let image = capture(.null, 1 << 3, UInt32(w.windowNumber), 1 << 0)?.takeRetainedValue() else { print("no image"); return }
        try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
        print("snap", path, image.width, image.height)
    }

    private static func shot(_ v: NSView, _ path: String) {
        v.layoutSubtreeIfNeeded()
        guard let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { print("no rep"); return }
        v.cacheDisplay(in: v.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
        print("shot", path)
    }
}
