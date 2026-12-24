import AppKit
import Observation
import SwiftUI

// ---------------------------------------------------------------------------
// RequestPlayer — the pretend backend and what drives the overlay. It plays a
// story, waits where the overlay asks something, and takes every click. The
// preview window and the live overlay each have one of their own.
//
// To connect a real agent, send its `SessionEvent`s to `send` and replace the
// answers in "What the overlay asks for".
// ---------------------------------------------------------------------------

@Observable
final class RequestPlayer {
    /// The last moment that was reached.
    private(set) var moment = Moment.idle
    private(set) var desk = Desk()
    private(set) var isPlayingDemo = false
    /// A request is running and could be interrupted.
    private(set) var isActing = false
    var idle = IdleIsland.small { didSet { render() } }
    /// Asks, only points, or acts without asking.
    var policy = ActingPolicy.ask { didSet { send([.actingPolicy(policy)]) } }

    /// What the window draws; the live overlay has its own copy in `panels`.
    let model: DropletsModel

    /// Where a spot of the practice window is on the screen, from its top left
    /// corner; nil leaves the agent's cursor away.
    @ObservationIgnored var locate: (PracticeSpot) -> CGPoint? = { _ in nil }
    @ObservationIgnored var revealTarget: () -> Void = {}
    @ObservationIgnored var cursor = CursorLook()

    @ObservationIgnored private(set) var snapshot = SessionSnapshot()
    @ObservationIgnored private var panels: PanelController?
    @ObservationIgnored private var field: RequestFieldController?

    @ObservationIgnored private var story: [Beat] = []
    @ObservationIgnored private var beatIndex = 0
    @ObservationIgnored private var storyTask: Task<Void, Never>?
    @ObservationIgnored private var renderTask: Task<Void, Never>?
    @ObservationIgnored private var tick: Timer?
    /// Finder was allowed with "Always Allow".
    @ObservationIgnored private var isFinderAllowed = false

    @ObservationIgnored private var openStepID: Int?
    @ObservationIgnored private var isTyping = false
    @ObservationIgnored private var typedText = ""
    /// A click on the island turned the microphone off for the typing.
    @ObservationIgnored private var restoresMicrophone = false
    /// The person turned the microphone off: a request that ends leaves it off.
    @ObservationIgnored private var isMuted = false
    /// A moment that was gone to stays, instead of folding after a few seconds.
    @ObservationIgnored private var heldAt: Date?
    var isHeld: Bool { heldAt != nil }
    @ObservationIgnored private var expiredRequestID: String?
    @ObservationIgnored var isHovered = false

    init() {
        snapshot.apply(.state(.listening))
        model = DropletsModel(content: HUDContent(snapshot: snapshot))
    }

    // MARK: The live overlay

    func showPanels() {
        guard panels == nil else { return }
        let panels = PanelController()
        let field = RequestFieldController()
        panels.actions = actions
        panels.onLayout = { [weak panels, weak field] in
            if let panels { field?.follow(panels) }
        }
        field.submit = { [weak self] in self?.submit($0) }
        field.cancel = { [weak self] in self?.endTyping() }
        (self.panels, self.field) = (panels, field)
        render()
    }

    func hidePanels() {
        field?.hide()
        panels?.hidePointer()
        panels?.hideHUD()
        (panels, field) = (nil, nil)
        jump(to: .idle)
    }

    func themeChanged() { panels?.themeChanged() }

    func cursorChanged(_ look: CursorLook) {
        cursor = look
        panels?.rippleStore.look = look
        render()
    }

    func resetPosition() { panels?.resetHUDPosition() }

    // MARK: Playing

    /// A request of the person's own, typed or spoken.
    func ask(_ request: String, spoken: Bool = false) {
        isPlayingDemo = false
        if spoken { isMuted = false }
        play((spoken ? Story.heard(request) : []) + Story.beats(for: request))
    }

    func toggleDemo() {
        isPlayingDemo ? stopDemo() : playDemo()
    }

    /// The whole request over and over; its questions answer themselves.
    func playDemo() {
        jump(to: .idle)
        (isPlayingDemo, heldAt) = (true, nil)
        playDemoRound()
    }

    private func playDemoRound() {
        desk = Desk()
        play([Beat(events: [.state(.listening)], hold: 1.4)]
            + Story.heard(Story.organizeRequest) + Story.beats(for: Story.organizeRequest))
    }

    private func stopDemo() {
        jump(to: .idle)
    }

    private func play(_ story: [Beat]) {
        (heldAt, openStepID, isTyping) = (nil, nil, false)
        self.story = story
        run(from: 0)
    }

    private func run(from start: Int) {
        storyTask?.cancel()
        heldAt = nil
        storyTask = Task { [weak self] in
            // Before it began, another state may have been gone to, with a
            // shorter story.
            guard !Task.isCancelled, let count = self?.story.count, start < count else { return }
            for index in start..<count {
                guard let self, await self.perform(index) else { return }
            }
            guard let self else { return }
            self.isActing = false
            guard self.isPlayingDemo else { return }
            guard await self.pause(6) else { return }
            self.playDemoRound()
        }
    }

    /// False when the story ends here or waits for an answer.
    private func perform(_ index: Int) async -> Bool {
        beatIndex = index
        let beat = story[index]
        if beat.question == .permission {
            if policy == .showOnly { return onlyShow(beat) }
            if policy.actsEverywhere || isFinderAllowed { return true }
        }
        if beat.question == .confirm, policy == .neverAsk { return true }
        begin(beat)
        if beat.question != nil {
            guard isPlayingDemo, await pause(2.8) else { return false }
            return !Task.isCancelled
        }
        if let click = snapshot.performing, click.kind == .click, let point = click.point {
            // The cursor gets there first; then the island makes room, as it
            // must when the button lies under it.
            guard await pause(0.45) else { return false }
            await panels?.makeRoom(for: CGRect(origin: point, size: .zero))
            panels?.ripple(at: point)
            await panels?.comeBack()
        }
        guard await pause(beat.hold) else { return false }
        finish(beat)
        return true
    }

    private func begin(_ beat: Beat) {
        beat.desk(&desk)
        isActing = beat.events.contains { if case .responseDone = $0 { false } else { true } } && beat.hold > 0
        send(beat.events)
        if let moment = beat.moment { self.moment = moment }
    }

    private func finish(_ beat: Beat) {
        beat.deskAfter(&desk)
        send(beat.after)
    }

    private func onlyShow(_ beat: Beat) -> Bool {
        send(beat.events.filter { if case .permissionRequest = $0 { false } else { true } })
        endOnlyShown()
        return false
    }

    private func endOnlyShown() {
        send([.confirmResolved, .shownOnly, .responseDone(.completed), .state(.listening)])
        (moment, isActing) = (.shown, false)
    }

    /// CHOICE: slow motion slows the story too, or the steps would overtake the
    /// glass.
    private func pause(_ seconds: Double) async -> Bool {
        try? await Task.sleep(for: .seconds(seconds / min(1, ThemeStore.shared.theme.speed)))
        return !Task.isCancelled
    }

    /// Straight to a moment, which then stays. An answer goes on from there.
    func jump(to moment: Moment) {
        storyTask?.cancel()
        (isPlayingDemo, isActing, openStepID, isMuted) = (false, false, nil, moment == .muted)
        endTypingQuietly()
        snapshot = SessionSnapshot()
        snapshot.apply(.state(.listening))
        snapshot.apply(.actingPolicy(policy))
        desk = Desk()
        story = Story.beats(for: moment)

        let stop: Moment = switch moment {
        case .paused, .stopped: .acting
        case .undo: .done
        case .shown: .permission
        default: moment
        }
        for (index, beat) in story.enumerated() {
            beatIndex = index
            beat.desk(&desk)
            beat.events.forEach(apply)
            if beat.moment == stop { break }
            beat.deskAfter(&desk)
            beat.after.forEach(apply)
        }
        heldAt = Date()
        switch moment {
        case .paused: apply(.livePaused(LivePauseInfo(reason: "you moved the mouse")))
        case .stopped: [.responseDone(.cancelled), .state(.listening)].forEach(apply)
        case .shown: [.confirmResolved, .shownOnly, .responseDone(.completed), .state(.listening)].forEach(apply)
        // The request has folded; its undo is still offered.
        case .undo: heldAt = Date().addingTimeInterval(8)
        case .typing: isTyping = true
        default: break
        }
        self.moment = moment
        render()
        if moment == .typing { field?.focus() }
    }

    // MARK: Events

    func send(_ events: [SessionEvent]) {
        events.forEach(apply)
        scheduleRender()
    }

    private func apply(_ event: SessionEvent) {
        switch event {
        case .state(.listening) where isMuted: snapshot.apply(.state(.micMuted))
        case .proposedAction(let action): snapshot.apply(.proposedAction(placed(action)))
        case .performing(let action): snapshot.apply(.performing(placed(action)))
        case .answerProgress(_, let text):
            snapshot.apply(.answerProgress(requestId: snapshot.request?.id ?? "", text: text))
        default: snapshot.apply(event)
        }
    }

    private func placed(_ action: ProposedAction) -> ProposedAction {
        var action = action
        action.point = action.spot.flatMap { locate($0) }
        return action
    }

    // MARK: What the overlay asks for

    var actions: DropletsActions {
        DropletsActions(
            startTyping: { [weak self] in self?.beginTyping() },
            toggleMicrophone: { [weak self] in self?.toggleMicrophone() },
            resetPosition: { [weak self] in self?.resetPosition() },
            revealTarget: { [weak self] in self?.revealTarget() },
            stop: { [weak self] in self?.stop() },
            undo: { [weak self] in self?.undo() },
            resume: { [weak self] in self?.resume() },
            toggleStep: { [weak self] in self?.toggleStep($0) },
            confirm: { [weak self] in self?.goOn() },
            cancel: { [weak self] in self?.stop() },
            permit: { [weak self] in self?.permit($0) },
            answer: { [weak self] in self?.answer(yes: $0) },
            close: { [weak self] in self?.close() }
        )
    }

    /// The field for a window that has the keyboard anyway.
    var inlineField: InlineRequestField {
        InlineRequestField(
            text: Binding(get: { [weak self] in self?.typedText ?? "" }, set: { [weak self] in self?.typedText = $0 }),
            submit: { [weak self] in
                guard let self else { return }
                let text = self.typedText.trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty { self.submit(text) }
            },
            cancel: { [weak self] in self?.endTyping() }
        )
    }

    /// Closes the field, or else what is on screen: for a style with one ✕.
    func closeWhatIsOpen() { isTyping ? endTyping() : close() }

    private func goOn() {
        guard beatIndex + 1 < story.count else { return }
        run(from: beatIndex + 1)
    }

    private func permit(_ answer: PermissionAnswer) {
        isPlayingDemo = false
        if answer == .showOnly {
            storyTask?.cancel()
            heldAt = nil
            return endOnlyShown()
        }
        if answer == .always { isFinderAllowed = true }
        goOn()
    }

    private func answer(yes: Bool) {
        if yes { return goOn() }
        heldAt = nil
        snapshot.dismissed = true
        send([.statusText("Okay, cancelled")])
        moment = .idle
    }

    func stop() {
        guard snapshot.request != nil, snapshot.response == nil else { return }
        storyTask?.cancel()
        (isPlayingDemo, isActing, heldAt) = (false, false, nil)
        send([.confirmResolved, .responseDone(.cancelled), .state(.listening)])
        moment = .stopped
    }

    /// As if the person had taken the mouse.
    func takeOver() {
        guard isActing, snapshot.response == nil, snapshot.request != nil else { return }
        storyTask?.cancel()
        (isPlayingDemo, isActing) = (false, false)
        send([.livePaused(LivePauseInfo(reason: "you moved the mouse"))])
        moment = .paused
    }

    private func resume() {
        send([.livePaused(nil)])
        run(from: beatIndex)
    }

    func undo() {
        (isPlayingDemo, heldAt) = (false, nil)
        storyTask?.cancel()
        if desk.areReceiptsMoved {
            (desk.areReceiptsMoved, desk.areReceiptsSelected) = (false, false)
        } else {
            desk.folderName = nil
        }
        snapshot.dismissed = true
        send([.undoOffer(nil), .statusText("Moved them back")])
        moment = .idle
    }

    private func toggleStep(_ stepID: Int) {
        openStepID = openStepID == stepID ? nil : stepID
        render()
    }

    /// Opens a step's details, for a picture of them.
    func openStep(_ stepID: Int) {
        openStepID = stepID
        render()
    }

    private func close() {
        heldAt = nil
        if snapshot.request != nil, snapshot.response != nil { snapshot.dismissed = true } else { snapshot.dismissNotices() }
        moment = .idle
        render()
    }

    private func toggleMicrophone() {
        // Beside a request, only the button changes: a new state would wipe
        // what the request says.
        if model.content.isAboutRequest, !isTyping {
            isMuted = snapshot.micEnabled
            snapshot.micEnabled.toggle()
            return render()
        }
        heldAt = nil
        if snapshot.micEnabled {
            isMuted = true
            send([.state(.micMuted)])
            moment = .muted
        } else {
            isMuted = false
            endTypingQuietly()
            snapshot.turnMicrophoneOn()
            send([.state(.listening)])
            moment = .idle
        }
    }

    // MARK: Typing

    /// Also from the menu and with the shortcut, over whatever is on screen.
    func beginTyping() {
        if !isTyping, snapshot.micEnabled {
            restoresMicrophone = true
            snapshot.micEnabled = false
        }
        isTyping = true
        heldAt = nil
        moment = .typing
        render()
        field?.focus()
    }

    private func submit(_ text: String) {
        endTypingQuietly()
        ask(text)
    }

    private func endTyping() {
        endTypingQuietly()
        moment = .idle
        render()
    }

    private func endTypingQuietly() {
        isTyping = false
        typedText = ""
        if restoresMicrophone { snapshot.turnMicrophoneOn() }
        restoresMicrophone = false
    }

    // MARK: Drawing

    /// One step is several events in a row. Each on its own would start a morph
    /// towards something that is never meant to be seen.
    private func scheduleRender() {
        guard renderTask == nil else { return }
        renderTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(16))
            guard let self else { return }
            self.renderTask = nil
            self.render()
        }
    }

    private func render() {
        let now = heldAt ?? Date()
        let isActive = snapshot.isActive(now: now)
        // A finished request stays while its details are open or the mouse is on
        // it: it would leave while it is being read.
        let isKept = !isActive && snapshot.response != nil && !snapshot.dismissed && heldAt == nil
            && expiredRequestID != snapshot.request?.id
            && (openStepID != nil || isHovered || panels?.isPointerOverHUD == true)
        if !isActive, !isKept, heldAt == nil, let request = snapshot.request { expiredRequestID = request.id }

        let wasTyping = model.content.island.isTyping
        let content = HUDContent(
            snapshot: snapshot, isTyping: isTyping, isKept: isKept, openStepID: openStepID, idle: idle, now: now)
        model.inputLevel = snapshot.inputLevel
        model.show(content)
        renderPanels(content, isActive: isActive || isKept, wasTyping: wasTyping, now: now)

        let isAttending = snapshot.isAttending(wakes: false, now: now)
        if heldAt == nil, isActive || isKept || isAttending { startTick() } else { stopTick() }
    }

    private func renderPanels(_ content: HUDContent, isActive: Bool, wasTyping: Bool, now: Date) {
        guard let panels, let field else { return }
        panels.model.inputLevel = snapshot.inputLevel
        let pointer = PointerPreviewView.content(of: snapshot, now: now).flatMap { shown -> PointerPreviewView? in
            guard shown.action.point != nil else { return nil }
            return PointerPreviewView(
                action: shown.action, phase: shown.phase, look: cursor, requestID: snapshot.request?.id)
        }
        panels.update(content, pointer: pointer, targetPid: 0)
        if isActive || isTyping || idle != .hidden || content.island.glyph == .hearing
            || snapshot.isAttending(wakes: false, now: now) {
            panels.showHUD(toFront: isActive || isTyping)
        } else {
            panels.hideHUD()
        }
        if isTyping { field.show(over: panels, unfolding: !wasTyping) } else { field.hide() }
        if pointer != nil { panels.showPointer() } else { panels.hidePointer() }
    }

    /// What shows for a while only has to leave when its time is up.
    private func startTick() {
        guard tick == nil else { return }
        tick = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.render() }
        }
    }

    private func stopTick() {
        tick?.invalidate()
        tick = nil
    }
}

/// The overlay inside a window.
struct InlineDroplets: View {
    var player: RequestPlayer
    @Environment(\.appearsActive) private var appearsActive

    var body: some View {
        DropletsView(model: player.model, actions: actions)
            .onHover { player.isHovered = $0 }
            .environment(\.glassIsLive, appearsActive || LiveGlass.keepsTint)
    }

    private var actions: DropletsActions {
        var actions = player.actions
        actions.inlineField = player.inlineField
        return actions
    }
}
