import Foundation

// ---------------------------------------------------------------------------
// SessionSnapshot — the current value of every event, for first render and
// tests. The UI renders the stream through this: events fold into the
// snapshot, the snapshot is what the views read.
// ---------------------------------------------------------------------------

struct SessionSnapshot: Sendable {
    // Session state.
    var state: SessionState = .micMuted
    /// False when the microphone is off (menu/settings toggle or permission).
    var micEnabled: Bool = false
    /// Speech counts only after "Hey Droplets" now.
    var awaitsPhrase = false
    /// Latest `inputLevel` value.
    var inputLevel: Double = 0
    /// Sound from this Mac should be ignored, but the microphone can't do it.
    var echoCancellationMissing = false
    /// Latest partial transcript (live speech).
    var transcript: String = ""
    /// When speech meant for the agent was last heard.
    var heardAt: Date?
    /// The talk key is down.
    var holdingToTalk = false

    // Request lifecycle.
    /// The current (or just-finished) request; nil when nothing has run.
    var request: RequestInfo?
    /// The coding agent that made it; nil for the person's own.
    var requestedBy: String?
    var steps: [Step] = []
    var progress: Double?
    /// Raw session text. A replacement also replaces the meaning of this line.
    var statusText: String? {
        didSet {
            isActionDone = false
            isVoiceMissingError = false
        }
    }
    /// The action finished, before responseDone. A question can also complete a response.
    var isActionDone: Bool = false
    /// A missing voice stack, including the app's more detailed warning.
    var isVoiceMissingError: Bool = false
    /// True when `statusText` is an error message (red).
    var statusIsError: Bool = false
    /// The latest error is about the microphone or the voice models, not a request.
    var errorIsAboutVoice = false
    var target: TargetInfo?
    /// The app the agent looked through for the first step; `target` moves on
    /// when a step opens another one.
    var searchedTarget: TargetInfo?
    var proposedAction: ProposedAction?
    /// The step being done, or done last; nil while one is only proposed.
    var performing: ProposedAction?
    /// Every action of this request that was begun, in order. The session
    /// sends its steps before the first action; this says how far it came.
    var performedActions: [PerformedAction] = []
    /// The last of them was carried out. It is still shown as the running one
    /// until the next begins, so that the overlay does not flicker in between.
    private var lastActionIsDone = false
    /// `proposedAction` was not begun yet.
    var proposalIsOpen = false
    /// The answer so far while the model writes it; nil once it is finished.
    var partialAnswer: String?
    /// A confirmation is pending on the proposed action.
    var confirming: Bool = false
    /// Exact action, target and app shown while confirming.
    var confirmDetails: ConfirmationDetails?
    var response: ResponseStatus?
    var responseDoneAt: Date?

    // Live control (round 12).
    /// What the agent does with an action it found.
    var policy: ActingPolicy = .ask
    /// The app the pending question is about; nil for any other confirmation.
    var permission: AppPermissionRequest?
    /// The proposed action was shown and not performed.
    var shownOnly: Bool = false
    /// True when a live plan paused for physical takeover; needs an explicit
    /// resume action.
    var paused: Bool = false
    var pausedReason: String?
    /// Undo offered after the latest live action; nil hides the undo control.
    var undoOffer: UndoOffer?
    /// When something was last said that is not about a running request, such
    /// as why "all apps" was refused.
    var noticeAt: Date?
    /// The person hid the overlay: only something new opens it again.
    var noticesHidden = false
    /// Since when `undoOffer` stays on screen; nil when it need not.
    var undoShownSince: Date?
    /// The person put the finished request away: it does not linger.
    var dismissed = false

    init() {}

    /// How long ago the request started, in seconds (nil when idle).
    func elapsedSeconds(now: Date = Date()) -> TimeInterval? {
        guard let request else { return nil }
        return request.elapsed(until: responseDoneAt ?? now)
    }

    /// True while a request or confirmation is on screen. A finished
    /// request stays visible for `linger` seconds after `responseDone`.
    func isActive(now: Date = Date(), linger: TimeInterval = 4) -> Bool {
        if request == nil || dismissed { return false }
        if confirming || paused { return true }
        guard let responseDoneAt else { return true }
        // A question waits for its answer.
        // An action that was only shown stays while the person finds it.
        let linger = proposedAction?.kind == .ask ? max(linger, 30) : (shownOnly ? max(linger, 10) : linger)
        return now.timeIntervalSince(responseDoneAt) < linger
    }

    /// True while the bar has something to say that is not a request: speech is
    /// coming in, the microphone is starting or needs attention, a message just
    /// came, or the last action can be undone. `wakes`: only what follows "Hey Droplets" counts,
    /// and it was just said.
    func isAttending(wakes: Bool, now: Date = Date()) -> Bool {
        if noticesHidden { return false }
        // Also with the microphone off: that is what a failed start leaves.
        if statusIsError, errorIsAboutVoice { return true }
        if statusText != nil, let noticeAt, now.timeIntervalSince(noticeAt) < (statusIsError ? 8 : 4) { return true }
        if offersUndo(now: now) { return true }
        guard micEnabled else { return false }
        // Turned on, and not listening yet.
        if state == .micMuted || holdingToTalk { return true }
        if wakes, state == .listening, !awaitsPhrase { return true }
        // By time: speech that turns out to be nothing gets no final transcript.
        if let heardAt, now.timeIntervalSince(heardAt) < 3 { return true }
        return false
    }

    /// The last action can be undone, and that is still news.
    func offersUndo(now: Date = Date()) -> Bool {
        guard !noticesHidden, undoOffer != nil, let undoShownSince else { return false }
        return now.timeIntervalSince(undoShownSince) < 15
    }

    /// The person has seen the error about the microphone.
    mutating func dismissVoiceError() {
        guard statusIsError, errorIsAboutVoice else { return }
        statusText = nil
        statusIsError = false
    }

    /// The person hides the bar: nothing but new events opens it again.
    mutating func dismissNotices() {
        dismissVoiceError()
        noticesHidden = true
    }

    /// The person turns the microphone on: what went wrong before is over. If it
    /// goes wrong again, that is reported again.
    mutating func turnMicrophoneOn() {
        dismissVoiceError()
        noticesHidden = false
        micEnabled = true
    }

    /// Something to open the bar for, also after the person hid it.
    private mutating func note() {
        noticesHidden = false
        // What is said about a running request stays with its card.
        if request == nil || response != nil { noticeAt = Date() }
    }

    /// Classify the driver's raw error here, before VoiceHealth replaces the
    /// line. A different failure must survive model installation.
    private static func saysVoiceIsMissing(_ message: String) -> Bool {
        message == "voice stack unavailable"
            || message == "voice stack unavailable (sherpa-onnx dylib, Parakeet model or Silero VAD missing)"
    }

    /// Fold one event in. The single place events mutate state, shared by the
    /// live session and the snapshot tests.
    mutating func apply(_ event: SessionEvent) {
        switch event {
        case let .state(state):
            self.state = state
            // Keep micEnabled in sync with the state.
            if state == .listening {
                // It started after all.
                if !micEnabled { dismissVoiceError() }
                micEnabled = true
            } else if state == .micMuted {
                micEnabled = false
                transcript = ""
            }
            // On any state change (except errors), clear the custom status
            // text so the default for the new state is shown. Errors stay
            // until something replaces them.
            if !statusIsError {
                statusText = nil
            }
        case let .awaitsPhrase(awaits):
            awaitsPhrase = awaits
        case let .inputLevel(level):
            inputLevel = level
        case let .echoCancellationMissing(missing):
            echoCancellationMissing = missing
        case let .transcriptPartial(text):
            transcript = text
            heardAt = Date()
            noticesHidden = false
        case .transcriptFinal:
            transcript = ""
        case let .holdingToTalk(holding):
            // The words may come only after the key is up.
            if holdingToTalk, !holding { heardAt = Date() }
            holdingToTalk = holding
            if holding { noticesHidden = false }
        case let .requestStarted(id, text):
            request = RequestInfo(id: id, text: text)
            searchedTarget = nil
            requestedBy = nil
            steps = []
            progress = nil
            statusText = nil
            statusIsError = false
            proposedAction = nil
            performing = nil
            performedActions = []
            lastActionIsDone = false
            proposalIsOpen = false
            partialAnswer = nil
            confirming = false
            confirmDetails = nil
            permission = nil
            shownOnly = false
            response = nil
            responseDoneAt = nil
            paused = false
            pausedReason = nil
            undoOffer = nil
            undoShownSince = nil
            noticeAt = nil
            noticesHidden = false
            dismissed = false
        case let .requestedBy(agent):
            requestedBy = agent
        case let .stepsUpdated(steps):
            self.steps = steps
        case let .progress(progress):
            self.progress = progress
        case let .voiceStarting(text):
            statusText = text
            statusIsError = false
        case let .statusText(text):
            statusText = text
            statusIsError = false
            note()
            isActionDone = text == "Done"
        case let .target(target):
            self.target = target
            // Later only its picture, which is taken on the side.
            if performedActions.isEmpty || searchedTarget?.pid == target.pid { searchedTarget = target }
        case let .proposedAction(action):
            proposedAction = action
            finishLastAction()
            proposalIsOpen = true
            performing = nil
            partialAnswer = nil
        case let .performing(action):
            begin(action)
            proposalIsOpen = false
            performing = action
        case .performed:
            lastActionIsDone = true
        case let .answerProgress(requestId, text):
            // The model writes on after a stop: that text is nobody's.
            guard request?.id == requestId, response == nil else { break }
            partialAnswer = text
        case .confirmRequest:
            confirming = true
            settleLastAction(as: .done)
            performing = nil
        case .confirmResolved:
            confirming = false
            confirmDetails = nil
            permission = nil
        case let .confirmDetails(details):
            confirmDetails = details
        case let .responseDone(status):
            response = status
            switch status {
            case .completed: finishLastAction()
            case .cancelled: settleLastAction(as: .interrupted)
            case .failed: settleLastAction(as: .failed)
            }
            if status != .completed { isActionDone = false }
            partialAnswer = nil
            responseDoneAt = Date()
            if undoOffer != nil { undoShownSince = responseDoneAt }
            confirming = false
            confirmDetails = nil
            permission = nil
            paused = false
            pausedReason = nil
            progress = nil
        case let .error(message):
            statusText = message
            statusIsError = true
            errorIsAboutVoice = false
            note()
            isVoiceMissingError = Self.saysVoiceIsMissing(message)
        case let .voiceFailed(message):
            statusText = message
            statusIsError = true
            errorIsAboutVoice = true
            noticesHidden = false
            isVoiceMissingError = Self.saysVoiceIsMissing(message)
        case let .actingPolicy(policy):
            self.policy = policy
        case let .permissionRequest(app):
            permission = app
            confirming = true
            settleLastAction(as: .done)
            performing = nil
        case .shownOnly:
            shownOnly = true
        case let .livePaused(info):
            if let info {
                paused = true
                settleLastAction(as: .interrupted)
                performing = nil
                pausedReason = info.reason
                statusText = "Paused — \(info.reason)"
                statusIsError = false
            } else {
                paused = false
                pausedReason = nil
            }
        case let .undoOffer(offer):
            undoOffer = offer
            undoShownSince = offer == nil ? nil : Date()
        }
    }

    private mutating func begin(_ action: ProposedAction) {
        settleLastAction(as: .done)
        if let last = performedActions.last, last.outcome == .interrupted {
            if last.action.isSameStep(as: action) {
                // Resumed: the same step again, from the start.
                performedActions.removeLast()
            } else {
                // The plan went on with the next step, so that one was finished.
                performedActions[performedActions.count - 1].outcome = .done
            }
        }
        var action = action
        // The session knows how sure it was only when it proposes a step.
        if action.p == nil, let proposedAction, proposedAction.isSameStep(as: action) { action.p = proposedAction.p }
        performedActions.append(
            PerformedAction(action: action, appName: target?.appName, location: target?.location))
        lastActionIsDone = false
    }

    /// The agent went on after it, so it was finished, also when it had been
    /// paused in it.
    private mutating func finishLastAction() {
        guard let last = performedActions.last, last.outcome == .running || last.outcome == .interrupted
        else { return }
        performedActions[performedActions.count - 1].outcome = .done
    }

    /// The end of the action that is running, if one is. What was carried out
    /// stays done, whatever became of the request.
    private mutating func settleLastAction(as outcome: PerformedAction.Outcome) {
        guard performedActions.last?.outcome == .running else { return }
        performedActions[performedActions.count - 1].outcome = lastActionIsDone ? .done : outcome
    }
}
