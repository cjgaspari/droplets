import AppKit
import SwiftUI

// ---------------------------------------------------------------------------
// The panels of the overlay and where they are.
//
// - The HUD panel holds the island and its drops. It hangs under the menu bar
//   of the target screen, grows down with what it shows, and can be dragged.
//   One panel for all of it, because glass only flows within a window.
// - The pointer and ripple panels fill the screen and let every click through.
// - None of them ever takes the focus. Only the request field may become key,
//   and only while the person is typing.
// ---------------------------------------------------------------------------

/// The overlay panel: non-activating, borderless, floating.
/// CHOICE: it shows in screenshots and recordings. An agent that looks at the
/// screen itself should set `sharingType = .none`.
class OverlayPanel: NSPanel {
    init(content: NSView, frame: CGRect = .zero) {
        super.init(
            contentRect: frame,
            styleMask: [.nonactivatingPanel, .borderless, .fullSizeContentView],
            backing: .buffered,
            defer: true
        )
        isFloatingPanel = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        isOpaque = false
        backgroundColor = .clear
        // The glass brings its own.
        hasShadow = false
        hidesOnDeactivate = false
        isMovableByWindowBackground = false
        contentView = PanelContainer(holding: content)
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// The island and its drops. It never becomes active, and still has to look it:
/// AppKit takes the color and the light out of glass in an inactive window.
/// CHOICE: that is an undocumented method; see `LiveGlass` for macOS without it.
final class HUDPanel: OverlayPanel {
    @objc(_hasActiveAppearance) private func hasActiveAppearance() -> Bool { true }

    /// The empty margin around the island may reach behind the menu bar. AppKit
    /// would move the panel down for it.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }

    override init(content: NSView, frame: CGRect = .zero) {
        super.init(content: content, frame: frame)
        // AppKit fades a panel out for a quarter of a second, and it takes
        // clicks until the end of that: also the agent's own.
        animationBehavior = .none
    }
}

/// The typed-request field: the one panel allowed to become key (while the
/// user is typing).
final class RequestFieldPanel: NSPanel {
    init(content: NSView) {
        super.init(
            contentRect: .zero,
            styleMask: [.nonactivatingPanel, .borderless, .fullSizeContentView],
            backing: .buffered,
            defer: true
        )
        isFloatingPanel = true
        level = .floating + 1
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        // Fading out, it would still take clicks: see `HUDPanel`.
        animationBehavior = .none
        // Also while one of the agent's alerts is open.
        worksWhenModal = true
        contentView = content
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

/// An NSHostingView that accepts first mouse in non-activating panels.
/// Without this override, AppKit swallows the first click on a non-activating
/// panel and SwiftUI controls never receive it.
final class EventForwardingHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Holds a hosting view, so that it is not the window's own content view. In an
/// app with the SwiftUI life cycle such a view sizes its window itself, against
/// `PanelController`, until AppKit gives up and ends the app.
final class PanelContainer: NSView {
    init(holding content: NSView) {
        super.init(frame: content.frame)
        content.frame = bounds
        content.autoresizingMask = [.width, .height]
        addSubview(content)
    }

    required init?(coder: NSCoder) { nil }
}

/// Places the panels and keeps them in place.
@MainActor
final class PanelController {
    let hudPanel: HUDPanel
    let pointerPanel: OverlayPanel
    let ripplePanel: OverlayPanel

    let model: DropletsModel
    var actions = DropletsActions() {
        didSet { hudHost.rootView = HUDStage(model: model, actions: actions) }
    }

    private let hudHost: EventForwardingHostingView<HUDStage>
    /// Never shown: measures the content as it will be when it has arrived.
    private var sizer: NSHostingView<DropletsView>
    /// Where the content rests, without the room around it.
    private(set) var hudFrame = NSRect.zero
    private var contentSize = CGSize.zero
    /// The highest content since the panel last fitted: what shrinks or merges
    /// back still needs its old room for a moment.
    private var roomHeight: CGFloat = 0
    private var fitTask: Task<Void, Never>?
    /// Taken away for a click of the agent's own under it.
    private var isOutOfTheWay = false
    /// Nothing is left to show: the panel goes when the drops have merged back.
    private var leaveTask: Task<Void, Never>?

    private let pointerHost: EventForwardingHostingView<PointerPreviewView>
    private let rippleHost: EventForwardingHostingView<RippleOverlayView>
    let rippleStore = RippleStore()
    let pointerTrack = PointerTrack()

    /// Target pid (for the screen choice), updated with each snapshot.
    private var targetPid: Int32 = 0
    /// Offset from the default position, in screen points. Nil = default.
    private var hudOffset: NSPoint?
    /// Called after the HUD is laid out or dragged, so the typed-request
    /// field can stay on the island.
    var onLayout: (() -> Void)?
    /// Local mouse monitor: a drag on the HUD moves it, while clicks still
    /// reach SwiftUI controls.
    private var dragMonitor: Any?
    private var dragStart: NSPoint?
    private var dragLast: NSPoint?
    private var draggingHUD = false
    private let dragThreshold: CGFloat = 4

    /// CHOICE: new keys. The old offset was from the bar's place above the
    /// Dock and would put the island somewhere odd.
    private static let offsetXKey = "droplets.islandOffsetX"
    private static let offsetYKey = "droplets.islandOffsetY"

    init() {
        let model = DropletsModel(content: HUDContent(snapshot: SessionSnapshot()))
        self.model = model
        sizer = NSHostingView(rootView: DropletsView(model: DropletsModel(content: model.content)))
        hudHost = EventForwardingHostingView(rootView: HUDStage(model: model, actions: DropletsActions()))
        // `relayout` sizes the panel.
        hudHost.sizingOptions = []
        // The margin reaches up behind the menu bar, which is no reason to move
        // the island down.
        hudHost.safeAreaRegions = []
        hudPanel = HUDPanel(content: hudHost)
        pointerHost = EventForwardingHostingView(rootView: PointerPreviewView(
            action: ProposedAction(kind: .click, label: nil, point: .zero, p: nil, needsConfirmation: false, stage: .rule)
        ))
        rippleHost = EventForwardingHostingView(rootView: RippleOverlayView(store: rippleStore))
        pointerPanel = OverlayPanel(content: pointerHost)
        pointerPanel.ignoresMouseEvents = true
        ripplePanel = OverlayPanel(content: rippleHost)
        ripplePanel.ignoresMouseEvents = true
        hudOffset = Self.loadOffset()
        contentSize = sizer.fittingSize
        relayout()

        dragMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp]
        ) { [weak self] event in
            guard let self else { return event }
            return self.handleHUDDrag(event)
        }

        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.relayout() }
        }
    }

    /// The content at the top of the panel, with room around it for the glow
    /// of the glass.
    struct HUDStage: View {
        var model: DropletsModel
        var actions: DropletsActions

        var body: some View {
            DropletsView(model: model, actions: actions)
                .fixedSize(horizontal: false, vertical: true)
                .padding(DropletMetrics.margin)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
    }

    /// The theme changed: other sizes, the same content.
    func themeChanged() {
        // A new one, because the old one hears of the theme only later.
        sizer = NSHostingView(rootView: DropletsView(model: DropletsModel(content: model.content)))
        contentSize = sizer.fittingSize
        relayout()
    }

    // MARK: Showing

    func update(_ content: HUDContent, pointer: PointerPreviewView?, targetPid: Int32) {
        self.targetPid = targetPid
        if content != model.content {
            sizer.rootView = DropletsView(model: DropletsModel(content: content))
            contentSize = sizer.fittingSize
        }
        if let pointer { pointerHost.rootView = pointer }
        // The room first: glass that leaves the panel is cut off.
        relayout(hasPointer: pointer != nil)
        model.show(content, animated: hudPanel.isVisible)
    }

    func showHUD(toFront: Bool = true) {
        if let leaveTask {
            leaveTask.cancel()
            self.leaveTask = nil
            hudPanel.alphaValue = 1
        }
        guard !isOutOfTheWay, toFront || !hudPanel.isVisible else { return }
        hudPanel.orderFrontRegardless()
    }

    /// On screen, and not about to leave.
    var isHUDShown: Bool { hudPanel.isVisible && leaveTask == nil }

    func hideHUD() {
        guard isHUDShown else { return }
        leaveTask = Task { [weak self] in
            try? await Task.sleep(for: DropletMetrics.morphTime)
            guard !Task.isCancelled, let self else { return }
            self.fade(to: 0)
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled else { return }
            self.hudPanel.orderOut(nil)
            self.hudPanel.alphaValue = 1
            self.leaveTask = nil
        }
    }

    func showPointer() { pointerPanel.orderFrontRegardless() }
    func hidePointer() { pointerPanel.orderOut(nil) }

    /// The mouse is on the island or one of its drops, not beside them.
    var isPointerOverHUD: Bool {
        hudPanel.isVisible
            && NSWindow.windowNumber(at: NSEvent.mouseLocation, belowWindowWithWindowNumber: 0) == hudPanel.windowNumber
    }

    /// Drop a click ripple at `point` (the pointer preview's coordinate
    /// space) on the click-through overlay.
    func ripple(at point: CGPoint) {
        ripplePanel.setFrame(targetScreen.frame, display: true)
        ripplePanel.orderFrontRegardless()
        rippleStore.addRipple(at: point)
    }

    // MARK: Room for the agent's own mouse

    /// The island hangs over window toolbars. A click the agent makes there would
    /// land on the island, so it goes away for that moment.
    /// `area` has its origin at the top left, like the Accessibility tree.
    ///
    /// CHOICE: out of sight, not `ignoresMouseEvents`: once that was set, the
    /// window server gives the whole panel its clicks, also between the drops.
    func makeRoom(for area: CGRect) async {
        guard hudPanel.isVisible, let mainScreen = NSScreen.screens.first else { return }
        let onScreen = NSRect(
            x: area.minX, y: mainScreen.frame.maxY - area.maxY, width: area.width, height: area.height)
        // `intersects` is false for a point.
        guard hudFrame.insetBy(dx: -4, dy: -4).intersects(onScreen.insetBy(dx: -1, dy: -1)) else { return }
        isOutOfTheWay = true
        hudPanel.orderOut(nil)
        // The window server needs a moment, and only it knows when.
        let deadline = ContinuousClock.now + .milliseconds(500)
        while isOnScreen(hudPanel), ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(5))
        }
    }

    func comeBack() async {
        guard isOutOfTheWay else { return }
        // The click is still on its way to the app below.
        try? await Task.sleep(for: .milliseconds(50))
        isOutOfTheWay = false
        fadeIn()
    }

    private func fadeIn() {
        hudPanel.alphaValue = 0
        hudPanel.orderFrontRegardless()
        fade(to: 1)
    }

    private func fade(to alpha: CGFloat) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.18
            hudPanel.animator().alphaValue = alpha
        }
    }

    /// As the window server has it. `isVisible` changes at once.
    private func isOnScreen(_ panel: NSPanel) -> Bool {
        let found = CGWindowListCopyWindowInfo([.optionIncludingWindow], CGWindowID(panel.windowNumber))
        let window = (found as? [[CFString: Any]])?.first
        return window?[kCGWindowIsOnscreen] as? Bool ?? false
    }

    // MARK: Layout

    /// The screen the overlay belongs to: the one with the target window, or
    /// the main screen.
    var targetScreen: NSScreen {
        if targetPid != 0, let screen = screenForWindow(of: targetPid) { return screen }
        return NSScreen.main ?? NSScreen.screens[0]
    }

    /// Where the middle of the island's top edge belongs: under the menu bar,
    /// or under the notch when the menu bar hides itself.
    static func defaultAnchor(on screen: NSScreen) -> NSPoint {
        NSPoint(
            x: screen.frame.midX,
            y: min(screen.visibleFrame.maxY, screen.frame.maxY - screen.safeAreaInsets.top) - 8
        )
    }

    func relayout(hasPointer: Bool? = nil) {
        let screen = targetScreen
        let anchor = Self.defaultAnchor(on: screen)
        let offset = hudOffset ?? .zero
        hudFrame = Self.clamped(
            NSRect(
                x: anchor.x + offset.x - contentSize.width / 2, y: anchor.y + offset.y - contentSize.height,
                width: contentSize.width, height: contentSize.height
            ),
            to: screen.visibleFrame
        )
        fitRoom()
        placeHUDPanel()

        // Pointer preview: the whole target screen, click-through.
        if hasPointer ?? pointerPanel.isVisible {
            pointerPanel.setFrame(screen.frame, display: true)
        }
        // Ripples share the pointer preview's screen and coordinate space.
        ripplePanel.setFrame(screen.frame, display: true)
        onLayout?()
    }

    private func placeHUDPanel() {
        let margin = DropletMetrics.margin
        let width = max(DropletMetrics.contentWidth, hudFrame.width) + 2 * margin
        let height = roomHeight + 2 * margin
        let frame = NSRect(
            x: (hudFrame.midX - width / 2).rounded(), y: hudFrame.maxY + margin - height, width: width, height: height)
        guard frame != hudPanel.frame else { return }
        hudPanel.setFrame(frame, display: true)
    }

    /// Larger at once, smaller only when the drops have merged back.
    private func fitRoom() {
        roomHeight = max(roomHeight, contentSize.height)
        fitTask?.cancel()
        fitTask = nil
        guard roomHeight > contentSize.height else { return }
        fitTask = Task { [weak self] in
            try? await Task.sleep(for: DropletMetrics.morphTime)
            guard !Task.isCancelled, let self else { return }
            self.fitTask = nil
            self.roomHeight = self.contentSize.height
            self.placeHUDPanel()
        }
    }

    /// Where the island is while a request is typed; the field lies over it.
    var typingIslandFrame: NSRect {
        let content = model.content
        let side = DropletMetrics.dropSize + DropletMetrics.gap
        let leading = content.target == nil ? 0 : side
        let trailing = (content.showsResume ? side : 0) + (content.trailing == nil ? 0 : side)
        let width = DropletMetrics.typingWidth
        return NSRect(
            x: hudPanel.frame.midX - (leading + width + trailing) / 2 + leading,
            y: hudFrame.maxY - DropletMetrics.dropSize, width: width, height: DropletMetrics.dropSize
        )
    }

    /// Inside the visible frame, the top edge before all else.
    static func clamped(_ frame: NSRect, to visible: NSRect, margin: CGFloat = 8) -> NSRect {
        let bounds = visible.insetBy(dx: margin, dy: margin)
        var frame = frame
        frame.origin.x = frame.width > bounds.width
            ? bounds.midX - frame.width / 2 : min(max(frame.minX, bounds.minX), bounds.maxX - frame.width)
        frame.origin.y = min(max(frame.minY, bounds.minY), bounds.maxY - frame.height)
        return frame
    }

    // MARK: Dragging

    var hasCustomHUDPosition: Bool { hudOffset != nil }

    func resetHUDPosition() {
        hudOffset = nil
        UserDefaults.standard.removeObject(forKey: Self.offsetXKey)
        UserDefaults.standard.removeObject(forKey: Self.offsetYKey)
        relayout()
    }

    private func dragHUD(by delta: NSSize) {
        let screen = targetScreen
        let moved = Self.clamped(hudFrame.offsetBy(dx: delta.width, dy: delta.height), to: screen.visibleFrame)
        let anchor = Self.defaultAnchor(on: screen)
        hudOffset = NSPoint(x: moved.midX - anchor.x, y: moved.maxY - anchor.y)
        relayout()
    }

    private func persistOffset() {
        guard let hudOffset else { return }
        UserDefaults.standard.set(Double(hudOffset.x), forKey: Self.offsetXKey)
        UserDefaults.standard.set(Double(hudOffset.y), forKey: Self.offsetYKey)
    }

    /// Track a drag that starts on the HUD. Clicks stay with SwiftUI; once the
    /// pointer moves past the threshold the HUD follows it, and the mouse-up is
    /// swallowed so a button does not also fire.
    private func handleHUDDrag(_ event: NSEvent) -> NSEvent? {
        switch event.type {
        case .leftMouseDown:
            dragStart = event.window === hudPanel ? NSEvent.mouseLocation : nil
            dragLast = dragStart
            draggingHUD = false
            return event
        case .leftMouseDragged:
            guard let start = dragStart, let last = dragLast else { return event }
            let now = NSEvent.mouseLocation
            if !draggingHUD {
                if hypot(now.x - start.x, now.y - start.y) < dragThreshold { return event }
                draggingHUD = true
            }
            dragHUD(by: NSSize(width: now.x - last.x, height: now.y - last.y))
            dragLast = now
            return nil
        case .leftMouseUp:
            let dragged = draggingHUD
            dragStart = nil
            dragLast = nil
            draggingHUD = false
            guard dragged else { return event }
            persistOffset()
            return nil
        default:
            return event
        }
    }

    private static func loadOffset() -> NSPoint? {
        let defaults = UserDefaults.standard
        guard defaults.object(forKey: offsetXKey) != nil,
              defaults.object(forKey: offsetYKey) != nil else { return nil }
        return NSPoint(x: defaults.double(forKey: offsetXKey), y: defaults.double(forKey: offsetYKey))
    }

    /// The screen whose on-screen window belongs to `pid` (CGWindowList needs
    /// no permissions for window bounds/owner).
    private func screenForWindow(of pid: Int32) -> NSScreen? {
        guard let info = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return nil
        }
        for window in info {
            guard let owner = window[kCGWindowOwnerPID as String] as? Int32, owner == pid else { continue }
            guard let bounds = window[kCGWindowBounds as String] as? [String: Any],
                  let x = bounds["X"] as? CGFloat, let y = bounds["Y"] as? CGFloat,
                  let w = bounds["Width"] as? CGFloat, let h = bounds["Height"] as? CGFloat else { continue }
            let windowFrame = CGRect(x: x, y: y, width: w, height: h) // top-left origin
            for screen in NSScreen.screens {
                // Convert the window's top-left rect into the screen's
                // bottom-left frame.
                let appKitY = screen.frame.maxY - windowFrame.maxY
                if screen.frame.contains(CGRect(x: windowFrame.minX, y: appKitY, width: windowFrame.width, height: windowFrame.height)) {
                    return screen
                }
            }
        }
        return nil
    }
}
