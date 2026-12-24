import AppKit
import CoreGraphics
import Foundation

// ---------------------------------------------------------------------------
// Session events — the contract between a driver and the UI
//
// Modelled on the duplex event contract (design reference only): every state
// change crosses the boundary as one of these events, so
// any driver (real or demo) drives the same overlay.
// ---------------------------------------------------------------------------

/// What the agent is doing right now.
enum SessionState: String, Sendable {
    /// Microphone live, waiting for a request.
    case listening
    /// Speech output is playing (no speech output yet; kept for the contract).
    case speaking
    /// A request is being resolved.
    case acting
    /// A request is being cancelled.
    case stopping
    /// The microphone is off or muted.
    case micMuted
}

/// One step of a request, a bead under the island.
struct Step: Sendable, Equatable {
    var title: String
    var status: StepStatus
    /// Extra caption, e.g. the cascade stage behind "Find target".
    var detail: String?
    var role: StepRole

    init(title: String, status: StepStatus, detail: String? = nil, role: StepRole = .other) {
        self.title = title
        self.status = status
        self.detail = detail
        self.role = role
    }
}

/// What a step stands for, so the overlay can say what it did.
enum StepRole: Sendable, Equatable {
    /// Taking in the request.
    case understand
    /// Finding what to act on.
    case findTarget
    /// One planned action.
    case action
    /// Looking again after the planned actions, to decide what comes next.
    case lookAgain
    case other
}

/// An action the agent carried out, and where.
struct PerformedAction: Sendable {
    enum Outcome: Sendable, Equatable {
        case running
        case done
        /// The agent was paused in the middle of it.
        case interrupted
        case failed
    }

    var action: ProposedAction
    /// The app in front, and its window, when the action began.
    var appName: String?
    var location: String?
    var outcome: Outcome

    init(action: ProposedAction, appName: String?, location: String?, outcome: Outcome = .running) {
        self.action = action
        self.appName = appName
        self.location = location
        self.outcome = outcome
    }
}

enum StepStatus: Sendable, Equatable {
    case completed
    case current
    case upcoming
}

/// The kind of action a request proposes: the whole action vocabulary.
enum ActionKind: String, Sendable {
    case click
    case type
    case scroll
    case drag
    case key
    case open
    case openURL
    case point
    case highlight
    case answer
    case decline
    case ask
}

/// A proposed (never injected) action for the pointer preview and the overlay.
struct ProposedAction: Sendable {
    var kind: ActionKind
    var label: String?
    /// Screen point in top-left-origin coordinates, like the AX walk; nil
    /// when the action carries no point (press, open, answer, ...).
    var point: CGPoint?
    var p: Double?
    var needsConfirmation: Bool
    /// The cascade stage that produced it.
    var stage: Stage
    /// Vision-stage target phrase (the pointer label for vision hits).
    var visionTarget: String?
    /// The key combo for `press`, as `cmd+t`.
    var keys: String?
    /// The text for `type`, the reply for `answer`, the reason for `decline`.
    var text: String?
    /// The app name for `open`.
    var app: String?
    /// The app bundle id for `open`/`openURL`, so the preview can load the
    /// icon from the installed bundle before the app is running.
    var appBundleId: String?
    /// The clarification question for `ask`.
    var question: String?
    /// Scroll direction and amount for `scroll`.
    var direction: Direction?
    var amount: Int?
    /// Highlight rectangle size in points.
    var width: Double?
    var height: Double?
    /// Where it is in the practice window; the player turns it into `point`.
    var spot: PracticeSpot?

    init(
        kind: ActionKind, label: String? = nil, point: CGPoint? = nil, p: Double? = 0.96,
        needsConfirmation: Bool = false, stage: Stage = .model, visionTarget: String? = nil,
        keys: String? = nil, text: String? = nil, app: String? = nil,
        appBundleId: String? = nil,
        question: String? = nil, direction: Direction? = nil, amount: Int? = nil,
        width: Double? = nil, height: Double? = nil, spot: PracticeSpot? = nil
    ) {
        self.spot = spot
        self.kind = kind
        self.label = label
        self.point = point
        self.p = p
        self.needsConfirmation = needsConfirmation
        self.stage = stage
        self.visionTarget = visionTarget
        self.keys = keys
        self.text = text
        self.app = app
        self.appBundleId = appBundleId
        self.question = question
        self.direction = direction
        self.amount = amount
        self.width = width
        self.height = height
    }
}

extension ProposedAction {
    /// The same thing done to the same target; where it is may have moved.
    func isSameStep(as other: ProposedAction) -> Bool {
        kind == other.kind && label == other.label && text == other.text && keys == other.keys
            && app == other.app && direction == other.direction
    }

}

/// The target window's application: chip content plus a small thumbnail.
/// `windowThumbnail` is nil when Screen Recording permission is missing.
struct TargetInfo: @unchecked Sendable {
    var appName: String
    var pid: Int32
    var icon: NSImage?
    var windowThumbnail: NSImage?
    /// The focused window's title, e.g. "Desktop".
    var location: String?

    init(
        appName: String, pid: Int32, icon: NSImage? = nil,
        windowThumbnail: NSImage? = nil, location: String? = nil
    ) {
        self.appName = appName
        self.pid = pid
        self.icon = icon
        self.windowThumbnail = windowThumbnail
        self.location = location
    }
}

/// How a request ended.
enum ResponseStatus: String, Sendable {
    case completed
    case cancelled
    case failed
}

/// One in-flight (or just-finished) request.
struct RequestInfo: Sendable {
    var id: String
    var text: String
    var startedAt: Date

    init(id: String, text: String, startedAt: Date = Date()) {
        self.id = id
        self.text = text
        self.startedAt = startedAt
    }

    /// Elapsed time since the request started; stops when it ends.
    func elapsed(until end: Date?) -> TimeInterval {
        max(0, (end ?? Date()).timeIntervalSince(startedAt))
    }
}

/// The session event stream.
enum SessionEvent: Sendable {
    case state(SessionState)
    /// Speech counts only after "Hey Droplets" now.
    case awaitsPhrase(Bool)
    /// Microphone RMS level (0...1-ish).
    case inputLevel(Double)
    /// The Mac's own sound should be taken out of the microphone's signal, and
    /// this microphone can't do it.
    case echoCancellationMissing(Bool)
    case transcriptPartial(String)
    case transcriptFinal(String)
    case requestStarted(id: String, text: String)
    /// A coding agent of this name made the request that just started.
    case requestedBy(String)
    case stepsUpdated([Step])
    case progress(Double?)
    case statusText(String)
    case target(TargetInfo)
    case proposedAction(ProposedAction)
    /// This step is being done right now, at the point it was checked at.
    case performing(ProposedAction)
    /// That step was carried out; what follows is about the next one.
    case performed
    /// An answer being written: the whole text so far. The finished answer
    /// follows as `proposedAction`.
    case answerProgress(requestId: String, text: String)
    case confirmRequest
    /// The pending confirmation resolved (accepted, canceled or timed out).
    case confirmResolved
    /// The exact action/target/app of the pending confirmation.
    case confirmDetails(ConfirmationDetails?)
    case responseDone(ResponseStatus)
    case error(String)
    /// The voice engine is starting. No `statusText`: at launch this is no news
    /// to open the bar for.
    case voiceStarting(String)
    /// The microphone or the voice models did not start.
    case voiceFailed(String)
    /// The talk key went down, or up again.
    case holdingToTalk(Bool)
    /// What the agent does with an action it found (at start and on change).
    case actingPolicy(ActingPolicy)
    /// The next step needs a yes for this app (`confirmDetails` names it).
    case permissionRequest(AppPermissionRequest)
    /// The proposed action stays on screen and is not performed.
    case shownOnly
    /// Live execution paused (reason non-nil) or resumed (nil).
    case livePaused(LivePauseInfo?)
    /// The undo affordance after the latest live action (nil hides it).
    case undoOffer(UndoOffer?)
}