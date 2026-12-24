import AppKit
import SwiftUI
import Testing
@testable import Droplets

/// The island and its drops in a real panel: what takes clicks, what the
/// buttons do, and where the panel is.
@MainActor @Suite struct HUDPanelTests {
    private func snapshot(_ events: [SessionEvent] = []) -> SessionSnapshot {
        var snapshot = SessionSnapshot()
        for event: SessionEvent in [
            .requestStarted(id: "1", text: "Open the weather forecast"), .state(.acting),
            .target(TargetInfo(appName: "Finder", pid: 0)),
            .stepsUpdated([
                Step(title: "Understand", status: .completed, role: .understand),
                Step(title: "Find target", status: .current, role: .findTarget),
            ]),
        ] + events { snapshot.apply(event) }
        return snapshot
    }

    private func panels(_ content: HUDContent) -> PanelController {
        _ = NSApplication.shared
        let panels = PanelController()
        panels.resetHUDPosition()
        panels.update(content, pointer: nil, targetPid: 0)
        return panels
    }

    private func wait(_ done: () -> Bool) async throws {
        // Other tests can hold the main thread, so wait for it, not for a time.
        let deadline = ContinuousClock.now + .seconds(10)
        while !done(), .now < deadline { try await Task.sleep(for: .milliseconds(50)) }
        #expect(done())
    }

    /// Clicks everywhere on the content, on a grid finer than its buttons.
    private func clickEverywhere(_ content: HUDContent, _ actions: DropletsActions) {
        _ = NSApplication.shared
        let view = EventForwardingHostingView(
            rootView: DropletsView(model: DropletsModel(content: content), actions: actions))
        let window = OverlayPanel(content: view)
        // Ordered in far off any screen: SwiftUI hit-tests only then.
        window.setFrame(NSRect(origin: NSPoint(x: -20_000, y: -20_000), size: view.fittingSize), display: true)
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }
        view.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        for y in stride(from: 4, to: view.frame.height, by: 8) {
            for x in stride(from: 4, to: view.frame.width, by: 8) {
                for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                    window.sendEvent(NSEvent.mouseEvent(
                        with: type, location: NSPoint(x: x, y: y), modifierFlags: [],
                        timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                        context: nil, eventNumber: 0, clickCount: 1, pressure: 1
                    )!)
                }
            }
        }
    }

    // MARK: Leaving

    @Test func theIslandLeavesWhenTheDropsHaveMergedBack() async throws {
        let panels = panels(HUDContent(snapshot: SessionSnapshot()))
        panels.showHUD()
        #expect(panels.isHUDShown)
        panels.hideHUD()
        #expect(!panels.isHUDShown && panels.hudPanel.isVisible)
        // Needed again before it is gone: it stays.
        panels.showHUD(toFront: false)
        try await Task.sleep(for: DropletMetrics.morphTime + .milliseconds(500))
        #expect(panels.isHUDShown && panels.hudPanel.alphaValue == 1)
        panels.hideHUD()
        // Other tests can hold the main thread, so wait for it, not for a time.
        let deadline = ContinuousClock.now + .seconds(10)
        while panels.hudPanel.isVisible, .now < deadline { try await Task.sleep(for: .milliseconds(50)) }
        #expect(!panels.hudPanel.isVisible && panels.hudPanel.alphaValue == 1)
    }

    // MARK: Buttons

    @Test func everyDropOfARunningRequestDoesItsPart() {
        var pressed: Set<String> = []
        var actions = DropletsActions()
        actions.startTyping = { pressed.insert("type") }
        actions.revealTarget = { pressed.insert("reveal") }
        actions.stop = { pressed.insert("stop") }
        actions.resume = { pressed.insert("resume") }
        actions.toggleStep = { pressed.insert("step \($0)") }
        clickEverywhere(HUDContent(snapshot: snapshot()), actions)
        #expect(pressed == ["reveal", "stop", "step 0", "step 1"])
        pressed = []
        let paused = SessionEvent.livePaused(LivePauseInfo(reason: "you took over"))
        clickEverywhere(HUDContent(snapshot: snapshot([paused])), actions)
        #expect(pressed == ["reveal", "stop", "resume", "step 0", "step 1"])
    }

    @Test func aFinishedRequestOffersUndoAndItsStepsAndTyping() {
        var pressed: Set<String> = []
        var actions = DropletsActions()
        actions.startTyping = { pressed.insert("type") }
        actions.undo = { pressed.insert("undo") }
        actions.toggleStep = { pressed.insert("step \($0)") }
        let done = snapshot([
            .undoOffer(UndoOffer(label: "Undo typing")), .responseDone(.completed),
        ])
        clickEverywhere(HUDContent(snapshot: done), actions)
        #expect(pressed == ["type", "undo", "step 0", "step 1"])
    }

    @Test func theMicrophoneButtonDoesNotStartTyping() {
        var typed = 0, toggled = 0
        var actions = DropletsActions()
        actions.startTyping = { typed += 1 }
        actions.toggleMicrophone = { toggled += 1 }
        clickEverywhere(HUDContent(snapshot: SessionSnapshot()), actions)
        #expect(toggled > 0 && typed > toggled)
    }

    @Test(arguments: ["Did you mean Pay now? Reply yes or no.", "Which app did you mean?"])
    func yesAndNoGiveTheirAnswer(question: String) {
        var given: Set<Bool> = []
        var closed = 0
        var actions = DropletsActions()
        actions.answer = { given.insert($0) }
        actions.close = { closed += 1 }
        let asked = snapshot([
            .proposedAction(ProposedAction(kind: .ask, question: question)),
            .responseDone(.completed),
        ])
        clickEverywhere(HUDContent(snapshot: asked), actions)
        #expect(given == (isYesNoQuestion(question) ? [true, false] : []))
        #expect((closed > 0) != isYesNoQuestion(question))
    }

    // MARK: Panel

    @Test func theIslandHangsUnderTheMenuBar() {
        let panels = panels(HUDContent(snapshot: SessionSnapshot()))
        let anchor = PanelController.defaultAnchor(on: panels.targetScreen)
        #expect(panels.hudFrame.maxY == anchor.y && abs(panels.hudFrame.midX - anchor.x) <= 1)
        #expect(anchor.y < panels.targetScreen.visibleFrame.maxY)
        let top = panels.hudFrame.maxY
        panels.update(HUDContent(snapshot: snapshot([.confirmRequest])), pointer: nil, targetPid: 0)
        #expect(panels.hudFrame.maxY == top)
        #expect(panels.hudPanel.frame.contains(panels.hudFrame))
    }

    @Test func thePanelNeverTakesTheKeyboard() {
        let panel = panels(HUDContent(snapshot: snapshot())).hudPanel
        #expect(!panel.canBecomeKey && !panel.canBecomeMain)
        #expect(panel.styleMask.contains(.nonactivatingPanel))
        // Without this the glass of every drop is grey.
        #expect(LiveGlass.keepsTint)
        #expect(panel.perform(LiveGlass.activeAppearance) != nil)
    }

    @Test func thePanelKeepsItsRoomUntilTheDropsHaveMergedBack() async throws {
        let panels = panels(HUDContent(snapshot: snapshot([.confirmRequest])))
        let tall = panels.hudPanel.frame
        panels.update(HUDContent(snapshot: SessionSnapshot()), pointer: nil, targetPid: 0)
        #expect(panels.hudPanel.frame.height == tall.height)
        try await wait { panels.hudPanel.frame.height < tall.height }
        #expect(panels.hudPanel.frame.maxY == tall.maxY)
        #expect(panels.hudPanel.frame.height == panels.hudFrame.height + 2 * DropletMetrics.margin)
    }

    /// A slider in Settings, while the overlay is up.
    @Test func thePanelFollowsTheTheme() {
        let panels = panels(HUDContent(snapshot: snapshot()))
        let before = panels.hudFrame
        ThemeStore.shared.theme.islandHeight += 10
        ThemeStore.shared.theme.islandWidth += 60
        panels.themeChanged()
        #expect(panels.hudFrame.height == before.height + 10)
        // Wider by itself, and by the two round drops beside it.
        #expect(panels.hudFrame.width == before.width + 80)
        #expect(panels.hudFrame.maxY == before.maxY)
        ThemeStore.shared.theme = DropletTheme()
    }

    @Test func theContentStaysOnTheScreen() {
        let visible = NSRect(x: 0, y: 80, width: 1000, height: 600)
        let size = NSSize(width: 400, height: 200)
        func clamped(_ x: CGFloat, _ y: CGFloat, _ size: NSSize) -> NSRect {
            PanelController.clamped(NSRect(origin: NSPoint(x: x, y: y), size: size), to: visible)
        }
        #expect(clamped(300, 300, size).origin == NSPoint(x: 300, y: 300))
        #expect(clamped(-50, 0, size).origin == NSPoint(x: 8, y: 88))
        #expect(clamped(900, 900, size).origin == NSPoint(x: 592, y: 472))
        // Too tall for it: the island stays in reach.
        #expect(clamped(300, 0, NSSize(width: 400, height: 900)).maxY == 672)
    }

    /// The panel is larger than the drops: beside them clicks belong to the app.
    @Test func onlyTheDropsTakeClicks() async throws {
        let panels = panels(HUDContent(snapshot: snapshot()))
        panels.showHUD()
        defer { panels.hideHUD() }
        try await Task.sleep(for: .milliseconds(1_300))
        let hud = panels.hudFrame
        let own = panels.hudPanel.windowNumber
        /// Windows of other apps and other tests do not count.
        func isHit(_ x: CGFloat, _ y: CGFloat) -> Bool {
            var window = 0
            repeat {
                window = NSWindow.windowNumber(at: NSPoint(x: x, y: y), belowWindowWithWindowNumber: window)
            } while window != 0 && window != own
            return window == own
        }
        let islandY = hud.maxY - DropletMetrics.dropSize / 2
        #expect(isHit(hud.midX, islandY))
        #expect(isHit(hud.minX + 8, islandY))
        // Between the app's drop and the island, between the layers, around.
        #expect(!isHit(hud.minX + DropletMetrics.dropSize + DropletMetrics.gap / 2, islandY))
        #expect(!isHit(hud.midX, hud.maxY - DropletMetrics.dropSize - 6))
        #expect(!isHit(hud.midX, hud.maxY + DropletMetrics.margin / 2))
        #expect(!isHit(hud.minX - DropletMetrics.margin / 2, islandY))
        #expect(!isHit(hud.minX + 8, hud.minY + 8))
    }

    @Test func theIslandMakesRoomForItsOwnClickAndComesBack() async throws {
        let panels = panels(HUDContent(snapshot: snapshot()))
        panels.showHUD()
        defer { panels.hideHUD() }
        let height = try #require(NSScreen.screens.first).frame.maxY
        let under = CGRect(x: panels.hudFrame.midX, y: height - panels.hudFrame.midY, width: 0, height: 0)
        await panels.makeRoom(for: under.offsetBy(dx: 0, dy: 500))
        #expect(panels.hudPanel.isVisible)
        // The window server decides who gets a click, not `isVisible`: a panel
        // that fades out still takes it.
        let number = CGWindowID(panels.hudPanel.windowNumber)
        func isOnScreen() -> Bool {
            let found = CGWindowListCopyWindowInfo([.optionIncludingWindow], number) as? [[CFString: Any]]
            return found?.first?[kCGWindowIsOnscreen] as? Bool ?? false
        }
        try await Task.sleep(for: .milliseconds(300))
        #expect(isOnScreen())
        let started = ContinuousClock.now
        await panels.makeRoom(for: under)
        #expect(!panels.hudPanel.isVisible && !isOnScreen())
        #expect(ContinuousClock.now - started < .milliseconds(200))
        // An update in the meantime must not put it back in the way.
        panels.showHUD()
        #expect(!panels.hudPanel.isVisible)
        await panels.comeBack()
        #expect(panels.hudPanel.isVisible)
    }

    // MARK: Drawing

    /// A plan of twenty steps, each with a long name.
    @Test(arguments: [true, false]) func theLongestPlanFitsThePanel(isVerbose: Bool) {
        ThemeStore.shared.theme.hasVerboseSteps = isVerbose
        defer { ThemeStore.shared.theme = DropletTheme() }
        let steps = (0..<20).map { index in
            Step(title: "Click a control with a very long name \(index)", status: index == 9 ? .current : .upcoming)
        }
        let content = HUDContent(snapshot: snapshot([.stepsUpdated(steps)]), openStepID: 3)
        let size = NSHostingView(rootView: DropletsView(model: DropletsModel(content: content))).fittingSize
        #expect(size.width <= DropletMetrics.contentWidth)
    }

    @Test func stepsWithNamesTakeMoreRows() {
        func height() -> CGFloat {
            let steps = (0..<8).map { Step(title: "Rename \($0)", status: .upcoming) }
            let content = HUDContent(snapshot: snapshot([.stepsUpdated(steps)]))
            return NSHostingView(rootView: DropletsView(model: DropletsModel(content: content))).fittingSize.height
        }
        defer { ThemeStore.shared.theme = DropletTheme() }
        let verbose = height()
        ThemeStore.shared.theme.hasVerboseSteps = false
        // Eight names need two rows, eight icons one.
        #expect(verbose == height() + DropletMetrics.beadHeight + DropletMetrics.gap)
    }

    @Test func aLongAnswerScrollsInsteadOfFillingTheScreen() {
        func height(_ sentences: Int) -> CGFloat {
            let text = String(repeating: "A sentence of the answer. ", count: sentences)
            let content = HUDContent(snapshot: snapshot([.answerProgress(requestId: "1", text: text)]))
            return NSHostingView(rootView: DropletsView(model: DropletsModel(content: content))).fittingSize.height
        }
        #expect(height(10) > height(1))
        #expect(height(400) < height(1) + DropletMetrics.messageMaxHeight)
    }

    // MARK: Closing

    @Test func aClosedResultDoesNotLinger() {
        var done = snapshot([.responseDone(.completed)])
        #expect(done.isActive())
        done.dismissed = true
        #expect(!done.isActive())
        done.apply(.requestStarted(id: "2", text: "Next"))
        #expect(done.isActive())
    }

}
