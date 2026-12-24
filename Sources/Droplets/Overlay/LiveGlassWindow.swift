import AppKit
import SwiftUI

/// Keeps the color in the glass of an ordinary window while another one is
/// active. Without it, picking a color in Settings would show only grey drops
/// in the preview.
///
/// CHOICE: SwiftUI makes that window, so its class cannot be a subclass of ours
/// like `HUDPanel`. The undocumented method is replaced for all windows and
/// answers as before for every one that did not ask for this.
private enum LiveGlassWindows {
    private static let windows = NSHashTable<NSWindow>.weakObjects()

    private static let isInstalled: Bool = {
        guard let method = class_getInstanceMethod(NSWindow.self, LiveGlass.activeAppearance) else { return false }
        typealias Original = @convention(c) (NSWindow, Selector) -> Bool
        let original = unsafeBitCast(method_getImplementation(method), to: Original.self)
        let replacement: @convention(block) (NSWindow) -> Bool = { window in
            windows.contains(window) || original(window, LiveGlass.activeAppearance)
        }
        method_setImplementation(method, imp_implementationWithBlock(replacement))
        return true
    }()

    static func add(_ window: NSWindow) {
        guard isInstalled else { return }
        windows.add(window)
    }
}

private struct LiveGlassMarker: NSViewRepresentable {
    final class Marker: NSView {
        override func viewDidMoveToWindow() {
            if let window { LiveGlassWindows.add(window) }
        }
    }

    func makeNSView(context: Context) -> Marker { Marker() }
    func updateNSView(_ view: Marker, context: Context) {}
}

extension View {
    /// The glass of this window keeps its color while another window is active.
    func keepsGlassLive() -> some View { background { LiveGlassMarker() } }
}
