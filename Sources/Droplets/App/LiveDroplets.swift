import AppKit
import Observation
import SwiftUI

// ---------------------------------------------------------------------------
// The live app: the island under the real menu bar, above every window, and a
// practice window for it to work in. Requests are pretend; the overlay, its
// panels, dragging and typing are the real thing.
// ---------------------------------------------------------------------------

@Observable
final class LiveDroplets {
    let player = RequestPlayer()
    private(set) var isOn = false
    private(set) var isPracticeShown = false

    @ObservationIgnored private var practice: NSWindow?
    @ObservationIgnored private var closing: NSObjectProtocol?
    @ObservationIgnored private var hotKey: GlobalHotKey?

    init() {
        player.locate = { [weak self] in self?.place(of: $0) }
        player.revealTarget = { [weak self] in self?.showPractice() }
        ThemeStore.shared.changed.append { [weak self] in self?.player.themeChanged() }
    }

    func toggle() { isOn ? turnOff() : turnOn() }

    func turnOn() {
        guard !isOn else { return }
        isOn = true
        showPractice()
        player.showPanels()
        // ⌃Space, in every app, as long as the overlay is there.
        hotKey = GlobalHotKey(keyCode: 49, modifiers: 0x1000) { [weak self] in self?.player.beginTyping() }
    }

    func turnOff() {
        guard isOn else { return }
        isOn = false
        hotKey = nil
        player.hidePanels()
        practice?.close()
    }

    // MARK: Practice window

    /// Showing what the live request does, or that of another player.
    func showPractice(of other: RequestPlayer? = nil) {
        let window = practice ?? makePractice(of: other ?? player)
        practice = window
        window.orderFrontRegardless()
        isPracticeShown = true
    }

    private func makePractice(of player: RequestPlayer) -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: PracticeFinder.size),
            styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.title = "Practice Finder"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        let host = NSHostingView(rootView: PracticeRoot(player: player))
        host.sizingOptions = []
        host.safeAreaRegions = []
        window.contentView = PanelContainer(holding: host)
        // Its toolbar is empty: it only puts the window's buttons on the line of
        // the drawn title.
        window.toolbar = NSToolbar()
        window.toolbarStyle = .unifiedCompact
        window.setFrame(NSRect(origin: .zero, size: PracticeFinder.size), display: false)
        if let visible = NSScreen.main?.visibleFrame {
            // Clear of the island and of what opens under it.
            window.setFrameOrigin(NSPoint(
                x: visible.midX - PracticeFinder.size.width / 2,
                y: max(visible.minY + 20, visible.maxY - 330 - PracticeFinder.size.height)))
        }
        closing = NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification, object: window, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.isPracticeShown = false }
        }
        return window
    }

    /// From the top left corner of the main screen, like the Accessibility tree.
    private func place(of spot: PracticeSpot) -> CGPoint? {
        guard let practice, practice.isVisible, let screen = NSScreen.screens.first else { return nil }
        return CGPoint(
            x: practice.frame.minX + spot.point.x, y: screen.frame.maxY - practice.frame.maxY + spot.point.y)
    }
}

private struct PracticeRoot: View {
    var player: RequestPlayer
    var body: some View { PracticeFinder(desk: player.desk, drawsTrafficLights: false) }
}
