import AppKit

// ---------------------------------------------------------------------------
// HUDContent — what the overlay shows, worked out from the session.
//
// A plain value: the views draw it, the panel is laid out for it, and a change
// of it is what the glass animates. The microphone level is not in it, or
// every change of that would lay the panel out again.
// ---------------------------------------------------------------------------

struct HUDContent: Equatable {
    var island: Island
    /// The app the agent works in; the drop left of the island.
    var target: Target?
    var showsResume = false
    /// The drop right of the island: Stop, and Undo in its place afterwards.
    var trailing: Trailing?
    var steps: [HUDStep] = []
    /// The step whose details are open.
    var openStep: HUDStep?
    var prompt: Prompt?
    var message: Message?
    /// Its message is about a request, and not about the agent itself.
    var isAboutRequest = false
    /// What was asked, in the person's words. The Droplets leave it out.
    var request: String?
    /// The offer behind `Trailing.undo`, for a button with room for its name.
    var undoOffer: UndoOffer?
    var isMicrophoneOn = false

    struct Island: Equatable {
        enum Glyph: Equatable {
            /// Nothing is going on: also the button for the microphone.
            case microphone(isOn: Bool)
            case hearing, working, asking, question, paused, done, shown, declined, stopped, failed
        }

        enum Tone: Equatable { case plain, asking, good, bad }

        var glyph: Glyph
        var title: String
        var percent: Int?
        var tone: Tone = .plain
        /// The small capsule that waits under the menu bar.
        var isCompact = false
        /// The request field lies over it; it has no words of its own.
        var isTyping = false
        /// A click on it starts typing.
        var startsTyping = false
        /// Allowed to act in all apps: a red dot.
        var actsEverywhere = false
        /// The title is news, and not just the name of the island.
        var isNotice = false
        var help: String
    }

    struct Target: Equatable {
        var appName: String
        var location: String?
        var icon: NSImage?
    }

    enum Trailing: Equatable {
        case stop
        case undo(label: String)
    }

    /// A question that needs a click. The buttons that let the agent act take a
    /// real one only.
    enum Prompt: Equatable {
        case permission(AppPermissionRequest, next: String?, byAgent: Bool)
        case confirm(title: String, doubt: String?)
        case yesOrNo(String)
    }

    struct Message: Equatable {
        struct Row: Equatable, Identifiable {
            var systemImage: String
            var text: String
            var isError = false
            var isGood = false
            var id: String { systemImage + text }
        }

        var rows: [Row]
        /// It stays for a while, so it can be put away.
        var canBeClosed: Bool
    }
}

// MARK: - From the session

@MainActor extension HUDContent {
    /// - Parameters:
    ///   - isTyping: the request field lies over the island.
    ///   - isHidden: the person closed this request while it was running.
    ///   - isKept: the person is looking at it, so it stays after its time.
    ///   - idle: what the person wants to see while nothing goes on.
    ///   - wakes: only what follows "Hey Droplets" counts.
    init(
        snapshot: SessionSnapshot, isTyping: Bool = false, isHidden: Bool = false, isKept: Bool = false,
        openStepID: Int? = nil, idle: IdleIsland = .small, wakes: Bool = false, now: Date = Date()
    ) {
        let undo = snapshot.undoOffer.map { offer in
            Trailing.undo(label: Self.undoLabel(offer))
        }
        let hasRequest = snapshot.request != nil && !isHidden && !snapshot.dismissed
            && (snapshot.isActive(now: now) || isKept)
        guard hasRequest else {
            // What was said stays for a moment, or with the large island.
            let showsNotice = !snapshot.noticesHidden
                && (idle == .large || snapshot.isAttending(wakes: wakes, now: now))
            island = Self.quietIsland(
                snapshot, isTyping: isTyping, showsNotice: showsNotice, idle: idle, wakes: wakes)
            isMicrophoneOn = snapshot.micEnabled
            if snapshot.offersUndo(now: now) { (trailing, undoOffer) = (undo, snapshot.undoOffer) }
            if showsNotice, !isTyping, snapshot.statusIsError, let problem = snapshot.statusText,
                !DropletMetrics.fitsIsland(problem) {
                message = Message(
                    rows: [.init(systemImage: "exclamationmark.triangle.fill", text: problem, isError: true)],
                    canBeClosed: true
                )
            }
            return
        }
        isAboutRequest = true
        request = snapshot.request?.text
        isMicrophoneOn = snapshot.micEnabled
        island = Self.requestIsland(snapshot, isTyping: isTyping)
        target = snapshot.target.map { Target(appName: $0.appName, location: $0.location, icon: $0.icon) }
        showsResume = snapshot.paused
        if snapshot.response == nil {
            trailing = .stop
        } else {
            (trailing, undoOffer) = (undo, snapshot.undoOffer)
        }
        steps = HUDStep.steps(of: snapshot)
        openStep = steps.first { $0.id == openStepID }
        prompt = Self.prompt(snapshot)
        message = Self.message(snapshot, isTyping: isTyping)
    }

    static func undoLabel(_ offer: UndoOffer) -> String {
        let label = offer.label
        return offer.shortcut.map { String(localized: "\(label) (\($0))") } ?? label
    }

    /// No request on screen: waiting, hearing one, or being typed into.
    private static func quietIsland(
        _ snapshot: SessionSnapshot, isTyping: Bool, showsNotice: Bool, idle: IdleIsland, wakes: Bool
    ) -> Island {
        let microphone = Island.Glyph.microphone(isOn: snapshot.micEnabled)
        let everywhere = snapshot.policy.actsEverywhere
        if isTyping {
            return Island(
                glyph: microphone, title: "", isTyping: true, startsTyping: true,
                actsEverywhere: everywhere, help: String(localized: "Type a request. Esc closes the field.")
            )
        }
        // The talk key is down, or "Hey Droplets" was just said: before the
        // first word.
        let isAwaiting = snapshot.micEnabled
            && (snapshot.holdingToTalk || (wakes && snapshot.state == .listening && !snapshot.awaitsPhrase))
        if !snapshot.transcript.isEmpty || isAwaiting {
            return Island(
                glyph: .hearing, title: snapshot.transcript.isEmpty ? String(localized: "Listening…") : snapshot.transcript,
                actsEverywhere: everywhere, help: String(localized: "Listening")
            )
        }
        let notice = showsNotice ? snapshot.statusText : nil
        if snapshot.statusIsError, let notice {
            return Island(
                // In full below, if it is long.
                glyph: .failed, title: DropletMetrics.fitsIsland(notice) ? notice : String(localized: "Needs attention"), tone: .bad,
                isCompact: true, startsTyping: true, actsEverywhere: everywhere, isNotice: true, help: notice
            )
        }
        let waitsForPhrase = snapshot.micEnabled && snapshot.awaitsPhrase
        let help = !snapshot.micEnabled ? String(localized: "Microphone off. Click to type a request. Drag to move.") : waitsForPhrase ? String(localized: "Waiting for “Hey \(Product.name)”. Click to type a request. Drag to move.") : String(localized: "Microphone on. Click to type a request. Drag to move.")
        // CHOICE: the large island for those who chose the whole bar.
        let isLarge = idle == .large && (snapshot.micEnabled || everywhere)
        let title = if waitsForPhrase {
            String(localized: "Say “Hey \(Product.name)”")
        } else if !isLarge {
            String(localized: "Ask \(Product.name)")
        } else if snapshot.state == .speaking {
            String(localized: "Speaking…")
        } else {
            snapshot.micEnabled ? String(localized: "Listening…") : String(localized: "Microphone off")
        }
        return Island(
            glyph: microphone, title: notice ?? title, isCompact: !isLarge, startsTyping: true,
            actsEverywhere: everywhere, isNotice: notice != nil, help: help
        )
    }

    private static func requestIsland(_ snapshot: SessionSnapshot, isTyping: Bool) -> Island {
        var island = standing(of: snapshot)
        island.actsEverywhere = snapshot.policy.actsEverywhere
        if snapshot.response == nil, !isTyping, !snapshot.statusIsError {
            island.percent = snapshot.progress.map { Int((min(1, max(0, $0)) * 100).rounded()) }
        }
        if isTyping {
            island.title = ""
            island.isTyping = true
        }
        // While a request runs, a click must not turn it into typing.
        island.startsTyping = isTyping || snapshot.response != nil
        return island
    }

    /// The request in one glyph and a few words. What does not fit is in the
    /// message below.
    private static func standing(of snapshot: SessionSnapshot) -> Island {
        let status = snapshot.statusText
        func island(_ glyph: Island.Glyph, _ title: String, _ tone: Island.Tone = .plain) -> Island {
            Island(glyph: glyph, title: title, tone: tone, help: status ?? title)
        }
        if snapshot.confirming { return island(.asking, String(localized: "Needs your OK"), .asking) }
        if snapshot.statusIsError || snapshot.response == .failed { return island(.failed, String(localized: "Didn't work"), .bad) }
        if snapshot.paused { return island(.paused, String(localized: "Paused"), .asking) }
        let conclusion = snapshot.proposalIsOpen ? snapshot.proposedAction?.kind : nil
        switch snapshot.response {
        case nil:
            return island(.working, status ?? (snapshot.state == .stopping ? String(localized: "Stopping…") : String(localized: "Working…")))
        case .cancelled:
            // Ended by the agent, which says why, and not by the person.
            let gaveUp = conclusion == .decline || conclusion == .ask
            return gaveUp
                ? island(.failed, String(localized: "Couldn't finish"), .bad) : island(.stopped, String(localized: "Stopped"))
        case .completed, .failed:
            if snapshot.shownOnly { return island(.shown, String(localized: "Shown, not done")) }
            switch conclusion {
            case .ask: return island(.question, String(localized: "Has a question"), .asking)
            case .decline: return island(.declined, String(localized: "Can't do that"))
            default: return island(.done, String(localized: "Done"), .good)
            }
        }
    }

    private static func prompt(_ snapshot: SessionSnapshot) -> Prompt? {
        let details = snapshot.confirmDetails
        if let app = snapshot.permission {
            return .permission(app, next: details.map { String(localized: "Next: \($0.action) \($0.target)") }, byAgent: snapshot.requestedBy != nil)
        }
        if snapshot.confirming {
            let step = details?.summary
                ?? snapshot.proposedAction.map { HUDStep.title(of: $0) }
            return .confirm(
                title: step.map { String(localized: "\($0)?") } ?? String(localized: "Go on with this step?"),
                doubt: details?.doubt
            )
        }
        if snapshot.proposalIsOpen, let action = snapshot.proposedAction, action.kind == .ask,
            let question = action.question, isYesNoQuestion(question) {
            return .yesOrNo(question)
        }
        return nil
    }

    private static func message(_ snapshot: SessionSnapshot, isTyping: Bool) -> Message? {
        var rows: [Message.Row] = []
        if let status = statusBelow(snapshot, isTyping: isTyping) {
            rows.append(Message.Row(
                systemImage: snapshot.statusIsError ? "exclamationmark.triangle.fill" : "info.circle.fill",
                text: status, isError: snapshot.statusIsError
            ))
        }
        if let partial = snapshot.partialAnswer {
            rows.append(Message.Row(systemImage: "text.bubble.fill", text: partial))
        } else if snapshot.proposalIsOpen, let action = snapshot.proposedAction {
            let gaveUp = snapshot.response == .cancelled
            switch action.kind {
            case .answer:
                rows.append(Message.Row(systemImage: "checkmark.circle.fill", text: action.text ?? "", isGood: true))
            case .decline:
                rows.append(Message.Row(
                    systemImage: gaveUp ? "exclamationmark.triangle.fill" : "hand.raised.fill",
                    text: action.text ?? "", isError: gaveUp
                ))
            case .ask where !isYesNoQuestion(action.question ?? ""):
                rows.append(Message.Row(
                    systemImage: "questionmark.circle.fill", text: action.question ?? ""))
            default: break
            }
        }
        if snapshot.shownOnly {
            rows.append(Message.Row(
                systemImage: "eye.fill", text: snapshot.policy == .showOnly ? String(localized: "Shown only. To let \(Product.name) do it for you, change “When it finds an action” in Settings.") : String(localized: "Shown only. \(Product.name) did not do this step.")))
        }
        rows.removeAll { $0.text.isEmpty }
        guard !rows.isEmpty else { return nil }
        let stays = snapshot.shownOnly || (snapshot.response != nil && snapshot.proposedAction?.kind == .ask)
        return Message(rows: rows, canBeClosed: stays)
    }

    /// A status the island does not say, or not in full.
    private static func statusBelow(_ snapshot: SessionSnapshot, isTyping: Bool) -> String? {
        guard !snapshot.isActionDone, let status = snapshot.statusText else { return nil }
        if snapshot.statusIsError { return status }
        if snapshot.paused { return status }
        // The prompt asks that already; a hint about the click it needs is
        // something else.
        if snapshot.confirming { return statusAsksToConfirm(snapshot) ? nil : status }
        guard snapshot.response == nil else { return nil }
        return isTyping || !DropletMetrics.fitsIsland(status) ? status : nil
    }
}

extension HUDContent {
    /// The status is the question that is also asked with buttons.
    fileprivate static func statusAsksToConfirm(_ snapshot: SessionSnapshot) -> Bool {
        guard let status = snapshot.statusText else { return false }
        return status == snapshot.permission?.question || status.hasPrefix("Confirm: ")
    }
}
