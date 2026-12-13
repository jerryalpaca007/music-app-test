import SwiftUI
import AppKit
import Combine

/// The menu-bar disc and the mini player under it. SwiftUI's MenuBarExtra always draws a window
/// behind its content, so this uses a clear panel of its own: only the cover and the record show.
@MainActor
final class StatusMenu: NSObject {
    static let shared = StatusMenu()

    private var item: NSStatusItem?
    private var panel: Panel?
    private var monitors: [Any] = []
    private var watch: AnyCancellable?
    private var content: (() -> AnyView)?

    final class Panel: NSPanel {
        override var canBecomeKey: Bool { true }
        override var canBecomeMain: Bool { false }
    }
    /// Buttons work on the first click, even while another app is in front.
    private final class Host: NSHostingView<AnyView> {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    }

    func install(player: Player, content: @escaping () -> AnyView) {
        guard item == nil else { return }
        self.content = content
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.target = self
        item.button?.action = #selector(toggle)
        watch = player.$isPlaying.sink { [weak item] playing in
            item?.button?.image = NSImage(systemSymbolName: playing ? "opticaldisc.fill" : "opticaldisc", accessibilityDescription: "Shelf")
        }
        self.item = item
    }

    @objc private func toggle() {
        if panel == nil { open() } else { close() }
    }

    private func open() {
        guard let anchor = item?.button?.window, let content else { return }
        // Room for the record slid right out; the empty part is clear and lets clicks through.
        let size = NSSize(width: MiniPlayerView.total + 2 * MiniPlayerView.margin, height: MiniPlayerView.side + 2 * MiniPlayerView.margin)
        let panel = Panel(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false                  // the card and record draw their own
        panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.appearance = NSAppearance(named: .darkAqua)
        panel.isReleasedWhenClosed = false
        panel.contentView = Host(rootView: content())

        // the cover sits centred under the disc icon, moved over if the record would leave the screen
        let screen = (anchor.screen ?? NSScreen.main)?.visibleFrame ?? .zero
        let x = min(max(anchor.frame.midX - MiniPlayerView.margin - MiniPlayerView.controls - MiniPlayerView.gap - MiniPlayerView.side / 2, screen.minX), screen.maxX - size.width)
        panel.setFrameOrigin(NSPoint(x: x, y: anchor.frame.minY + MiniPlayerView.margin - 6 - size.height))
        panel.makeKeyAndOrderFront(nil)
        self.panel = panel

        let clicks: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown]
        monitors = [
            NSEvent.addGlobalMonitorForEvents(matching: clicks) { [weak self] _ in MainActor.assumeIsolated { self?.close() } },
            NSEvent.addLocalMonitorForEvents(matching: clicks) { [weak self] event in
                MainActor.assumeIsolated { if event.window?.canBecomeMain == true { self?.close() } }
                return event
            },
            NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard event.keyCode == 53 else { return event }     // esc
                MainActor.assumeIsolated { self?.close() }
                return nil
            },
        ].compactMap { $0 }
    }

    /// Throws the view away too, so nothing spins or plays while the menu is shut.
    func close() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        panel?.orderOut(nil)
        panel?.contentView = nil
        panel = nil
    }
}
