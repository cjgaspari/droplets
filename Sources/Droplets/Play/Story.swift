import AppKit

// ---------------------------------------------------------------------------
// Stories: what the pretend backend does with a request. A story is a list of
// beats, and each beat sends the same events a real agent would. Nothing is
// heard, clicked or typed anywhere.
// ---------------------------------------------------------------------------

/// Something the overlay can show, to go straight to it.
enum Moment: String, CaseIterable, Identifiable {
    case idle, muted, typing, listening
    case working, acting, paused, longPlan
    case permission, agentPermission, confirm, yesNo, question
    case done, undo, answer, shown, declined, stopped, failed, notice

    var id: Self { self }

    enum Group: String, CaseIterable, Identifiable {
        case waiting = "Waiting", working = "Working", asking = "Asking", ending = "Ending"
        var id: Self { self }
        var moments: [Moment] { Moment.allCases.filter { $0.group == self } }
    }

    var group: Group {
        switch self {
        case .idle, .muted, .typing, .listening: .waiting
        case .working, .acting, .paused, .longPlan: .working
        case .permission, .agentPermission, .confirm, .yesNo, .question: .asking
        case .done, .undo, .answer, .shown, .declined, .stopped, .failed, .notice: .ending
        }
    }

    var title: String {
        switch self {
        case .idle: "Idle"
        case .muted: "Microphone Off"
        case .typing: "Typing"
        case .listening: "Listening"
        case .working: "Finding"
        case .acting: "Clicking"
        case .paused: "Paused"
        case .longPlan: "Long Plan"
        case .permission: "Asks Permission"
        case .agentPermission: "Agent Asks"
        case .confirm: "Confirms Action"
        case .yesNo: "Yes or No"
        case .question: "Open Question"
        case .done: "Done"
        case .undo: "Undo Offer"
        case .answer: "Long Answer"
        case .shown: "Only Shown"
        case .declined: "Declined"
        case .stopped: "Stopped"
        case .failed: "Failed"
        case .notice: "Long Error"
        }
    }

    func next(_ step: Int) -> Moment {
        let all = Moment.allCases
        return all[(all.firstIndex(of: self)! + step + all.count) % all.count]
    }
}

struct Beat {
    enum Question { case permission, confirm, yesNo }

    /// The moment the overlay is at once the events are sent.
    var moment: Moment?
    var events: [SessionEvent]
    /// Seconds until the next beat.
    var hold = 0.0
    /// Sent when that time is over.
    var after: [SessionEvent] = []
    var desk: (inout Desk) -> Void = { _ in }
    var deskAfter: (inout Desk) -> Void = { _ in }
    /// The story goes on when it is answered.
    var question: Question?
}

enum Story {
    static let organizeRequest = "Put the Q3 receipts in a folder named Finance"
    static let askRequest = "What did I spend in Q3?"
    static let unclearRequest = "Open the budget"

    /// Requests worth trying, for the menu and for the answer to anything else.
    static let examples = [organizeRequest, askRequest, unclearRequest]

    /// CHOICE: a few words decide which story a typed request gets. What fits
    /// none is declined, so that nobody takes this for a working agent.
    static func beats(for request: String) -> [Beat] {
        let words = request.lowercased()
        if words.contains("receipt") && !words.hasSuffix("?") || words.contains("folder") || words.contains("organi") {
            return organize(request)
        }
        if words.hasSuffix("?") || words.hasPrefix("what") || words.hasPrefix("how") { return answer(request) }
        if words.contains("budget") { return unclear(request) }
        return start(request) + [
            Beat(moment: .declined, events: ending(ProposedAction(
                kind: .decline,
                text: "This is a demo without an agent behind it. Try “\(organizeRequest)”, “\(askRequest)” or “\(unclearRequest)”."
            ))),
        ]
    }

    static func beats(for moment: Moment) -> [Beat] {
        switch moment {
        case .answer: return answer(askRequest)
        case .yesNo: return unclear(unclearRequest)
        case .question:
            return start("Move the receipts") + [
                Beat(moment: .question, events: ending(ProposedAction(
                    kind: .ask, question: "Which folder should the receipts go in?"))),
            ]
        case .declined: return beats(for: "Book me a flight")
        case .failed:
            return start(organizeRequest) + [
                Beat(moment: .failed, events: [
                    .error("No files named Q3 on the Desktop. Say which folder they are in and I'll look there."),
                    .responseDone(.failed), .state(.listening),
                ], desk: { $0 = Desk(hasReceipts: false) }),
            ]
        case .notice:
            return [Beat(moment: .notice, events: [
                .state(.listening),
                .error("The microphone “Studio Display” went away while \(Product.name) was listening. Choose another one in Settings, or type your request."),
            ])]
        case .longPlan: return longPlan()
        case .muted: return [Beat(moment: .muted, events: [.state(.micMuted)])]
        case .idle, .typing: return [Beat(moment: moment, events: [.state(.listening)])]
        case .listening: return heard(organizeRequest) + organize(organizeRequest)
        case .working, .acting, .paused, .permission, .agentPermission, .confirm, .done, .undo, .shown, .stopped:
            return organize(organizeRequest, byAgent: moment == .agentPermission)
        }
    }

    // MARK: Beginnings

    /// Word by word, with the waveform moving.
    static func heard(_ request: String) -> [Beat] {
        let words = request.split(separator: " ")
        var beats = (1...words.count).map { count in
            Beat(moment: count == words.count - 2 ? .listening : nil, events: [
                .state(.listening), .inputLevel(0.25 + 0.4 * abs(sin(Double(count) * 1.3))),
                .transcriptPartial(words.prefix(count).joined(separator: " ")),
            ], hold: 0.22)
        }
        beats[beats.count - 1].hold = 0.6
        beats[beats.count - 1].after = [.inputLevel(0), .transcriptFinal(request)]
        return beats
    }

    private static let understand = Step(title: "Understand", status: .completed, role: .understand)

    static func finder() -> TargetInfo {
        TargetInfo(
            appName: "Finder", pid: 0, icon: MockIcons.finder, windowThumbnail: MockIcons.windowThumbnail,
            location: "Desktop")
    }

    private static func start(_ request: String, byAgent: Bool = false) -> [Beat] {
        [Beat(moment: .working, events: [
            .requestStarted(id: UUID().uuidString, text: request),
        ] + (byAgent ? [.requestedBy("Claude Code")] : []) + [
            .state(.acting), .target(finder()), .statusText("Finding target…"), .progress(0.2),
            .stepsUpdated([
                understand, Step(title: "Find target", status: .current, detail: "model", role: .findTarget),
            ]),
        ], hold: 2.0)]
    }

    private static func plan(_ titles: [String]) -> SessionEvent {
        .stepsUpdated(
            [understand, Step(title: "Find target", status: .completed, detail: "model", role: .findTarget)]
                + titles.enumerated().map { index, title in
                    Step(title: title, status: index == 0 ? .current : .upcoming, role: .action)
                } + [Step(title: "Look again", status: .upcoming, role: .lookAgain)])
    }

    private static func ending(_ action: ProposedAction) -> [SessionEvent] {
        [.proposedAction(action), .statusText("Done"), .responseDone(.completed), .state(.listening)]
    }

    // MARK: The stories

    private static func organize(_ request: String, byAgent: Bool = false) -> [Beat] {
        let newFolder = ProposedAction(kind: .click, label: "New Folder", spot: .newFolder)
        let name = ProposedAction(kind: .type, label: "Folder name", text: "Finance", spot: .folderName)
        let move = ProposedAction(kind: .click, label: "Move 4 Items", spot: .folder)
        let app = AppPermissionRequest(bundleId: "com.apple.finder", name: "Finder")
        let details = ConfirmationDetails(action: "Click", target: "“Move 4 Items”", app: "Finder")

        var find = start(request, byAgent: byAgent)
        find[0].desk = { $0 = Desk(areReceiptsSelected: true) }
        return find + [
            Beat(moment: byAgent ? .agentPermission : .permission, events: [
                plan(["Click New Folder", "Type “Finance”", "Click Move 4 Items"]), .proposedAction(newFolder),
                .progress(0.6),
                .confirmDetails(ConfirmationDetails(action: "Click", target: "“New Folder”", app: "Finder")),
                .statusText(app.question), .permissionRequest(app),
            ], question: .permission),
            Beat(moment: .acting, events: [
                .confirmResolved, .progress(0.7), .statusText("Clicking New Folder…"), .performing(newFolder),
            ], hold: 1.2, after: [.performed], deskAfter: { ($0.folderName, $0.isNamingFolder) = ("untitled folder", true) }),
            Beat(events: [.progress(0.75), .statusText("Typing “Finance”…"), .performing(name)], hold: 1.3, after: [
                .performed, .undoOffer(UndoOffer(label: "Undo typing", shortcut: "⌘Z")),
            ], deskAfter: { ($0.folderName, $0.isNamingFolder) = ("Finance", false) }),
            Beat(moment: .confirm, events: [
                .proposedAction(move), .progress(0.82), .confirmDetails(details),
                .statusText("Confirm: \(details.summary)"), .confirmRequest,
            ], question: .confirm),
            Beat(events: [
                .confirmResolved, .progress(0.9), .statusText("Clicking Move 4 Items…"), .performing(move),
            ], hold: 1.2, after: [.performed], deskAfter: { ($0.areReceiptsMoved, $0.areReceiptsSelected) = (true, false) }),
            Beat(moment: .done, events: [
                .undoOffer(UndoOffer(label: "Undo Move", shortcut: "⌘Z")), .progress(1),
            ] + ending(ProposedAction(kind: .answer, text: "Moved 4 receipts into Finance on your Desktop."))),
        ]
    }

    private static func answer(_ request: String) -> [Beat] {
        let text = """
            You spent $1,284.60 in the third quarter, over 4 receipts:

            July: $318.00 for the hotel in Lisbon.
            August: $742.10 for train tickets and the car.
            September: $224.50 for meals, over two receipts.

            That is $96 less than in the second quarter. The largest one is Q3-receipt-02.pdf.
            """
        let words = text.split(separator: " ", omittingEmptySubsequences: false)
        let writing = stride(from: 6, to: words.count, by: 6).map { count in
            Beat(events: [
                .statusText("Answering…"), .progress(nil),
                .answerProgress(requestId: "", text: words.prefix(count).joined(separator: " ")),
            ], hold: 0.28)
        }
        return start(request) + writing + [
            Beat(moment: .answer, events: ending(ProposedAction(kind: .answer, text: text))),
        ]
    }

    private static func unclear(_ request: String) -> [Beat] {
        let open = ProposedAction(kind: .open, label: "Budget 2027.pdf", app: "Preview", appBundleId: "com.apple.Preview")
        return start(request) + [
            Beat(moment: .yesNo, events: ending(ProposedAction(
                kind: .ask, question: "Did you mean Budget 2027.pdf? Reply yes or no.")), question: .yesNo),
            Beat(events: [
                .requestStarted(id: UUID().uuidString, text: "Open Budget 2027.pdf"), .state(.acting), .target(finder()),
                plan(["Open Budget 2027.pdf"]), .statusText("Opening Budget 2027.pdf…"), .progress(0.8), .performing(open),
            ], hold: 1.4, after: [.performed]),
            Beat(moment: .done, events: ending(ProposedAction(
                kind: .answer, text: "This is where Budget 2027.pdf would open."))),
        ]
    }

    private static func longPlan() -> [Beat] {
        let titles = (1...16).map { "Rename Q3-receipt-\(String(format: "%02d", $0)).pdf" }
        let first = ProposedAction(kind: .click, label: "Q3-receipt-01.pdf")
        return start("Rename every receipt by its date") + [
            Beat(moment: .longPlan, events: [
                plan(titles), .progress(0.3), .statusText("Clicking Q3-receipt-01.pdf…"), .performing(first),
            ]),
        ]
    }
}
