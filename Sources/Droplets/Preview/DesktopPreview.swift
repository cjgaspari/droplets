import AppKit
import SwiftUI

// ---------------------------------------------------------------------------
// The overlay over the real desktop, in a borderless see-through panel like
// the app's own, so the glass bends real windows and the real wallpaper.
//
// CHOICE: the panel covers the screen and lets every click through, so it
// never blocks the desktop. Its buttons cannot be clicked there: drive it
// from the prototype window (style, state, Play demo).
// ---------------------------------------------------------------------------

final class DesktopPreview {
    static let shared = DesktopPreview()

    private var panel: NSPanel?

    func setVisible(_ visible: Bool, model: PreviewModel) {
        visible ? show(model: model) : hide()
    }

    private func show(model: PreviewModel) {
        guard panel == nil, let screen = NSScreen.main else { return }
        let frame = screen.visibleFrame
        let panel = ClickThroughPanel(
            contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .floating
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.isReleasedWhenClosed = false

        let hostingView = NSHostingView(rootView: DesktopPreviewRoot(model: model))
        hostingView.frame = NSRect(origin: .zero, size: frame.size)
        hostingView.autoresizingMask = [.width, .height]
        panel.contentView = hostingView
        panel.setFrame(frame, display: true)
        panel.orderFrontRegardless()
        self.panel = panel
    }

    private func hide() {
        panel?.orderOut(nil)
        panel = nil
    }
}

/// It looks active, or its glass would be grey.
private final class ClickThroughPanel: NSPanel {
    @objc(_hasActiveAppearance) private func hasActiveAppearance() -> Bool { true }
}

private struct DesktopPreviewRoot: View {
    var model: PreviewModel

    var body: some View {
        OverlayHost(model: model, topInset: 0)
            .preferredColorScheme(model.appearance.colorScheme)
    }
}
