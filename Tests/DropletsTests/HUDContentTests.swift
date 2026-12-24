import Testing
@testable import Droplets
import Foundation

/// What the island, its beads and its sheets say.
@MainActor @Suite struct HUDContentTests {
    private let started = SessionEvent.requestStarted(id: "1", text: "Open Mail and search for Anna")
    private let mail = ProposedAction(
        kind: .open, label: "Mail", p: 0.9, needsConfirmation: false, stage: .rule, app: "Mail")
    private let search = ProposedAction(
        kind: .type, label: "Search", p: nil, needsConfirmation: false, stage: .rule, text: "Anna")
    private let send = ProposedAction(kind: .click, label: "Send", p: 0.8, needsConfirmation: true, stage: .model)

    /// As the session sends them: once, before the first action.
    private var plan: SessionEvent {
        .stepsUpdated([
            Step(title: "Understand", status: .completed, role: .understand),
            Step(title: "Find target", status: .completed, detail: "rule", role: .findTarget),
            Step(title: "Open Mail", status: .current, role: .action),
            Step(title: "Type \"Anna\"", status: .upcoming, role: .action),
            Step(title: "Look again", status: .upcoming, role: .lookAgain),
        ])
    }

    private func snapshot(_ events: [SessionEvent]) -> SessionSnapshot {
        var snapshot = SessionSnapshot()
        events.forEach { snapshot.apply($0) }
        return snapshot
    }

    private func content(_ events: [SessionEvent], isTyping: Bool = false) -> HUDContent {
        HUDContent(snapshot: snapshot(events), isTyping: isTyping)
    }

    private func standings(_ events: [SessionEvent]) -> [HUDStep.Standing] {
        HUDStep.steps(of: snapshot(events)).map(\.standing)
    }

    private func ask(_ question: String) -> ProposedAction {
        ProposedAction(kind: .ask, question: question)
    }

    // MARK: Island

    @Test func nothingGoingOnIsASmallIslandAndNothingElse() {
        for events: [SessionEvent] in [[], [.state(.listening)], [.state(.micMuted)]] {
            let idle = content(events)
            #expect(idle.island.isCompact && idle.island.startsTyping)
            #expect(idle.island.title == "Ask Droplets")
            #expect(idle.target == nil && idle.trailing == nil && idle.steps.isEmpty)
            #expect(idle.prompt == nil && idle.message == nil)
        }
        #expect(content([.state(.listening)]).island.glyph == .microphone(isOn: true))
        #expect(content([.state(.listening), .awaitsPhrase(true)]).island.title == "Say “Hey Droplets”")
    }

    @Test func speechShowsWhileItIsHeard() {
        let hearing = content([.state(.listening), .transcriptPartial("Open")]).island
        #expect(hearing.glyph == .hearing && hearing.title == "Open")
        #expect(!hearing.isCompact && !hearing.startsTyping)
        #expect(content([.state(.listening), .transcriptPartial("Open"), .transcriptFinal("Open")]).island.isCompact)
        #expect(content([.state(.listening), .transcriptPartial("Open"), .state(.micMuted)]).island.isCompact)
        #expect(content([.state(.listening), .holdingToTalk(true)]).island.glyph == .hearing)
    }

    @Test func allAppsAllowedShowsInEveryState() {
        for events: [SessionEvent] in [
            [], [.state(.listening), .transcriptPartial("Open")], [started], [started, .responseDone(.completed)],
        ] {
            #expect(!content(events).island.actsEverywhere)
            #expect(content([.actingPolicy(.always)] + events).island.actsEverywhere)
        }
    }

    @Test func stopIsThereWhileARequestRunsAndUndoTakesItsPlace() {
        let undo = SessionEvent.undoOffer(UndoOffer(label: "Undo typing", shortcut: "⌘Z"))
        #expect(content([started]).trailing == .stop)
        #expect(content([started, undo]).trailing == .stop)
        #expect(content([started, .confirmRequest]).trailing == .stop)
        #expect(content([started, .responseDone(.completed)]).trailing == nil)
        #expect(content([started, undo, .responseDone(.completed)]).trailing == .undo(label: "Undo typing (⌘Z)"))
    }

    @Test func aPausedRequestCanBeResumedAndSaysWhy() {
        let paused = content([
            started, .livePaused(LivePauseInfo(reason: "you moved the mouse")),
        ])
        #expect(paused.showsResume && paused.trailing == .stop)
        #expect(paused.island.glyph == .paused)
        #expect(paused.message?.rows.map(\.text) == ["Paused — you moved the mouse"])
    }

    @Test func aRequestTheUserStoppedIsNotAFailureAndOneDropletsGaveUpIs() {
        #expect(content([started, .responseDone(.cancelled)]).island.glyph == .stopped)
        let gaveUp = content([
            started, .proposedAction(ProposedAction(kind: .decline, text: "I can't see Anna.")),
            .responseDone(.cancelled),
        ])
        #expect(gaveUp.island.glyph == .failed)
        #expect(gaveUp.message?.rows.map(\.text) == ["I can't see Anna."])
        #expect(gaveUp.message?.rows.first?.isError == true)
    }

    @Test func anErrorIsSaidInFull() {
        let error = "Screen capture failed because Droplets may not record the screen"
        let failed = content([started, .error(error), .responseDone(.failed)])
        #expect(failed.island.glyph == .failed && failed.island.tone == .bad)
        #expect(failed.message?.rows.map(\.text) == [error])
        // Also without a request, when the island has no room for it.
        let quiet = content([.error(error)])
        #expect(quiet.island.isCompact && quiet.island.title == "Needs attention")
        #expect(quiet.message?.rows.map(\.text) == [error] && quiet.message?.canBeClosed == true)
        #expect(!quiet.isAboutRequest)
        let short = content([.error("Screen capture failed")])
        #expect(short.island.title == "Screen capture failed" && short.message == nil)
    }

    /// What Settings › General says about the island while nothing goes on.
    @Test func theIdleIslandIsAsLargeAsThePersonWants() {
        func isCompact(_ events: [SessionEvent], _ idle: IdleIsland) -> Bool {
            HUDContent(snapshot: snapshot(events), idle: idle, wakes: true).island.isCompact
        }
        let waiting: [SessionEvent] = [.awaitsPhrase(true), .state(.listening)]
        #expect(isCompact(waiting, .small) && isCompact(waiting, .hidden) && !isCompact(waiting, .large))
        #expect(isCompact([], .large))
        #expect(!isCompact([.actingPolicy(.always)], .large))
        // "Hey Droplets", and then a pause.
        let awake = HUDContent(snapshot: snapshot(waiting + [.awaitsPhrase(false)]), wakes: true).island
        #expect(awake.glyph == .hearing && awake.title == "Listening…")
    }

    @Test func undoAndNoticesStayForAMoment() {
        let undo = SessionEvent.undoOffer(UndoOffer(label: "Undo typing", shortcut: "⌘Z"))
        let done = snapshot([started, undo, .responseDone(.completed)])
        func later(_ seconds: Double) -> HUDContent { HUDContent(snapshot: done, now: Date().addingTimeInterval(seconds)) }
        #expect(later(8).island.isCompact && later(8).trailing == .undo(label: "Undo typing (⌘Z)"))
        #expect(later(20).trailing == nil)

        var noticed = snapshot([.statusText("Hold ⌥Space to talk")])
        #expect(HUDContent(snapshot: noticed).island.title == "Hold ⌥Space to talk")
        #expect(HUDContent(snapshot: noticed, now: Date().addingTimeInterval(6)).island.title == "Ask Droplets")
        noticed.dismissNotices()
        #expect(HUDContent(snapshot: noticed).island.title == "Ask Droplets")
    }

    /// The field lies over the island and hides its words.
    @Test func whatTheFieldCoversIsSaidBelow() {
        let events = [started, .statusText("Opening Mail…")]
        #expect(content(events).message == nil)
        #expect(content(events).island.title == "Opening Mail…")
        let typing = content(events, isTyping: true)
        #expect(typing.island.title.isEmpty && typing.island.percent == nil)
        #expect(typing.message?.rows.map(\.text) == ["Opening Mail…"])
        #expect(content([started, .statusText("Done"), .responseDone(.completed)], isTyping: true).message == nil)
        let long = "Waiting until you leave the mouse alone, which you do not"
        #expect(content([started, .statusText(long)]).message?.rows.map(\.text) == [long])
    }

    @Test func aClosedOrPutAwayRequestLeavesOnlyTheIsland() {
        #expect(HUDContent(snapshot: snapshot([started]), isHidden: true).steps.isEmpty)
        var done = snapshot([started, plan, .responseDone(.completed)])
        #expect(!HUDContent(snapshot: done).steps.isEmpty)
        done.dismissed = true
        #expect(HUDContent(snapshot: done, isKept: true).steps.isEmpty)
    }

    @Test func aFinishedRequestStaysWhileItIsLookedAt() {
        let done = snapshot([started, plan, .responseDone(.completed)])
        let later = Date().addingTimeInterval(60)
        #expect(HUDContent(snapshot: done, now: later).steps.isEmpty)
        #expect(HUDContent(snapshot: done, isKept: true, openStepID: 1, now: later).openStep?.id == 1)
    }

    // MARK: Questions

    @Test func aHintAboutTheClickShowsBesideTheQuestion() {
        let app = AppPermissionRequest(bundleId: "com.apple.mail", name: "Mail")
        let asked: [SessionEvent] = [started, plan, .statusText(app.question), .permissionRequest(app)]
        #expect(content(asked).prompt == .permission(app, next: nil, byAgent: false))
        #expect(content(asked).message == nil)
        #expect(content([started, .requestedBy("Claude Code"), .permissionRequest(app)]).prompt
            == .permission(app, next: nil, byAgent: true))
        let hint = "That click came from a program. Use the mouse or trackpad itself."
        let hinted = content(asked + [.statusText(hint)])
        #expect(hinted.prompt != nil && hinted.message?.rows.map(\.text) == [hint])
    }

    @Test func aRiskyStepNamesWhatItDoesAndWhyItIsAsked() {
        var details = ConfirmationDetails(action: "Click", target: "“Send”", app: "Mail")
        details.doubt = "It may send something."
        let asked = content([
            started, .proposedAction(send), .confirmDetails(details),
            .statusText("Confirm: \(details.summary)"), .confirmRequest,
        ])
        #expect(asked.prompt == .confirm(title: "Click “Send” in Mail?", doubt: "It may send something."))
        #expect(asked.island.title == "Needs your OK")
        #expect(asked.steps.last?.standing == .waiting)
    }

    @Test func onlyAQuestionThatYesAnswersHasYesAndNo() {
        let yesOrNo = "Did you mean Pay now? Reply yes or no."
        #expect(content([started, .proposedAction(ask(yesOrNo)), .responseDone(.completed)]).prompt == .yesOrNo(yesOrNo))
        let open = content([started, .proposedAction(ask("Which app?")), .responseDone(.completed)])
        #expect(open.prompt == nil && open.message?.rows.map(\.text) == ["Which app?"])
        // It stays for half a minute.
        #expect(open.message?.canBeClosed == true)
    }

    // MARK: Steps

    @Test func theBeadsFollowWhatIsDone() {
        var events = [started, plan, .proposedAction(mail)]
        #expect(standings(events) == [.done, .done, .current, .upcoming, .upcoming])
        events += [.performing(mail)]
        #expect(standings(events) == [.done, .done, .current, .upcoming, .upcoming])
        events += [.performing(search)]
        #expect(standings(events) == [.done, .done, .done, .current])
        events += [.proposedAction(send), .confirmRequest]
        #expect(standings(events) == [.done, .done, .done, .done, .waiting])
        events += [.confirmResolved, .performing(send)]
        #expect(standings(events) == [.done, .done, .done, .done, .current])
        events += [.statusText("Done"), .responseDone(.completed)]
        #expect(standings(events) == [.done, .done, .done, .done, .done])
        #expect(HUDStep.steps(of: snapshot(events)).map(\.title)
            == ["Understand", "Find target", "Open Mail", "Type “Anna”", "Click Send"])
        #expect(HUDStep.steps(of: snapshot(events)).map(\.id) == [0, 1, 2, 3, 4])
    }

    @Test func aLaterStepOfThePlanIsAskedAboutUnderItsOwnName() {
        let events = [started, plan, .proposedAction(mail), .performing(mail), .confirmRequest]
        let steps = HUDStep.steps(of: snapshot(events))
        #expect(steps.map(\.standing) == [.done, .done, .done, .waiting, .upcoming])
        #expect(steps[3].title == "Type \"Anna\"")
    }

    @Test func aStoppedStepIsNotCalledDone() {
        let events = [started, plan, .proposedAction(mail), .performing(mail)]
        #expect(standings(events + [.responseDone(.cancelled)]) == [.done, .done, .stopped])
        #expect(standings(events + [.responseDone(.failed)]) == [.done, .done, .failed])
        // Carried out before that; the next one could not begin.
        #expect(standings(events + [.performed, .responseDone(.cancelled)]) == [.done, .done, .done])
        #expect(standings(events + [.performed, .responseDone(.failed)]) == [.done, .done, .done, .failed])
        // Stopped before it began.
        #expect(standings([started, plan, .proposedAction(mail), .responseDone(.cancelled)]) == [.done, .done, .stopped])
    }

    @Test func aStepThatWasOnlyShownIsNotCalledDone() throws {
        let shown = snapshot([started, plan, .proposedAction(mail), .shownOnly, .responseDone(.completed)])
        let step = try #require(HUDStep.steps(of: shown).last)
        #expect(step.standing == .shown && step.details.summary.contains("Nothing was done"))
    }

    @Test func eachStepNamesTheAppItWasDoneIn() {
        let finder = TargetInfo(appName: "Finder", pid: 1, location: "Desktop")
        let events = [
            started, .target(finder), plan, .proposedAction(mail), .performing(mail),
            .target(TargetInfo(appName: "Mail", pid: 2, location: "Inbox")), .performing(search),
        ]
        let steps = HUDStep.steps(of: snapshot(events))
        #expect(steps[1].caption == "Finder" && steps[1].details.summary.contains("Finder"))
        #expect(steps[1].details.items.map(\.name) == ["Finder", "Desktop"])
        #expect(steps[3].details.facts.map(\.value) == ["Anna", "Mail", "Inbox"])
        #expect(content(events).target?.appName == "Mail")
    }

    @Test func everyBeadHasSomethingToSay() {
        let events: [SessionEvent] = [
            started, .target(Story.finder()), plan, .proposedAction(mail), .performing(mail),
            .performing(search), .undoOffer(UndoOffer(label: "Undo typing", shortcut: "⌘Z")),
            .statusText("Done"), .responseDone(.completed),
        ]
        let details = HUDStep.steps(of: snapshot(events)).map(\.details)
        #expect(details[0].facts.first?.value == "“Open Mail and search for Anna”")
        #expect(details[0].facts.last?.value == "You")
        #expect(details[1].facts.map(\.value) == ["Open Mail", "A built-in rule, without the model", "90%"])
        #expect(details[2].summary == "Opened Mail.")
        #expect(details[3].summary == "Typed into “Search”.")
        #expect(details[3].facts.first?.value == "Anna")
        #expect(details[3].footnote == "Undo typing (⌘Z) takes it back.")
    }
}
