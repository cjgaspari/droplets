import AppKit

// ---------------------------------------------------------------------------
// HUDStep — one bead: a step of the request, and what it did.
//
// The session sends its steps once, before the first action. How far it came
// since is in the actions it performed, so the beads are put together from
// both. Everything a bead says comes from there; nothing is guessed.
// ---------------------------------------------------------------------------

struct HUDStep: Equatable, Identifiable {
    enum Standing: Equatable {
        case done, current, upcoming, failed
        /// For a yes, and for an answer in words.
        case waiting, asking
        /// Ended before it was finished.
        case stopped
        /// Only pointed out, not carried out.
        case shown

        func words() -> String {
            switch self {
            case .done: String(localized: "Done")
            case .current: String(localized: "Doing now")
            case .waiting: String(localized: "Needs your OK")
            case .asking: String(localized: "Needs your answer")
            case .upcoming: String(localized: "Up next")
            case .failed: String(localized: "Didn't work")
            case .stopped: String(localized: "Not finished")
            case .shown: String(localized: "Only shown")
            }
        }
    }

    /// Its place in the row; a step keeps it for the whole request.
    var id: Int
    var title: String
    /// Beside the title of an open bead.
    var caption: String?
    var standing: Standing
    var details: StepDetails
}

/// What a step did, is doing or will do: shown when its bead is clicked.
struct StepDetails: Equatable {
    struct Fact: Equatable, Identifiable {
        var label: String
        var value: String
        var id: String { label }
    }

    /// An app, window or folder the step is about, a tile of its own.
    struct Item: Equatable, Identifiable {
        var name: String
        var image: NSImage?
        var systemImage = "macwindow"
        var id: String { name }
    }

    var summary: String
    var facts: [Fact] = []
    var items: [Item] = []
    var footnote: String?
}

@MainActor extension HUDStep {
    static func steps(of snapshot: SessionSnapshot) -> [HUDStep] {
        StepWriter(snapshot: snapshot).steps()
    }

    static func title(of action: ProposedAction) -> String {
        let name = StepWriter.name(of: action)
        switch action.kind {
        case .click: return name.map { String(localized: "Click \($0)") } ?? String(localized: "Click here")
        case .type: return String(localized: "Type “\(action.text ?? "")”")
        case .scroll: return action.direction == .up ? String(localized: "Scroll up") : String(localized: "Scroll down")
        case .drag: return String(localized: "Draw")
        case .key: return String(localized: "Press \(action.keys ?? "")")
        case .open: return name.map { String(localized: "Open \($0)") } ?? String(localized: "Open the app")
        case .openURL: return (action.text ?? name).map { String(localized: "Open \($0)") } ?? String(localized: "Open the page")
        case .point: return String(localized: "Point at \(name ?? String(localized: "it"))")
        case .highlight: return String(localized: "Highlight \(action.text ?? name ?? String(localized: "it"))")
        case .answer: return String(localized: "Answer")
        case .decline: return String(localized: "Say why not")
        case .ask: return String(localized: "Ask you")
        }
    }
}

/// Puts the beads of one snapshot into words.
@MainActor private struct StepWriter {
    let snapshot: SessionSnapshot

    func steps() -> [HUDStep] {
        var steps: [HUDStep] = []
        func add(_ title: String, caption: String? = nil, _ standing: HUDStep.Standing, _ details: StepDetails) {
            steps.append(HUDStep(
                id: steps.count, title: title, caption: caption, standing: standing, details: details))
        }

        // How the agent got to its first action.
        for step in snapshot.steps where step.role != .action && step.role != .lookAgain {
            // Of a finished request, what never came up is left out.
            if step.status == .upcoming, snapshot.response != nil { continue }
            let standing = self.standing(of: step)
            add(step.title, caption: step.role == .findTarget ? searchedTarget?.appName : nil, standing,
                details(of: step, standing: standing))
        }

        // What it did.
        for (index, performed) in snapshot.performedActions.enumerated() {
            let isLast = index == snapshot.performedActions.count - 1
            let standing: HUDStep.Standing = switch performed.outcome {
            case .running: .current
            case .done: .done
            case .interrupted: .stopped
            case .failed: .failed
            }
            add(HUDStep.title(of: performed.action), standing, details(
                of: performed.action, standing: standing, appName: performed.appName, location: performed.location,
                undo: isLast && standing == .done ? snapshot.undoOffer : nil
            ))
        }

        // What it wants to do now.
        let planned = snapshot.steps.filter { $0.role == .action }
        var plannedIndex = snapshot.performedActions.count
        if snapshot.proposalIsOpen, let action = snapshot.proposedAction {
            let standing = self.standing(ofProposed: action)
            add(HUDStep.title(of: action), standing, details(
                of: action, standing: standing, appName: snapshot.target?.appName,
                location: snapshot.target?.location, undo: nil
            ))
            plannedIndex += 1
        } else if snapshot.confirming, planned.indices.contains(plannedIndex) {
            // A later step of the plan, which is asked about but not proposed.
            add(planned[plannedIndex].title, .waiting, StepDetails(
                summary: String(localized: "\(Product.name) does this once you allow it."),
                facts: place(snapshot.target?.appName, snapshot.target?.location)
            ))
            plannedIndex += 1
        }

        // The one it could not even begin.
        if snapshot.response == .failed, !snapshot.proposalIsOpen, planned.indices.contains(plannedIndex),
            snapshot.performedActions.last?.outcome == .done {
            add(planned[plannedIndex].title, .failed, StepDetails(
                summary: whatFailed, facts: place(snapshot.target?.appName, snapshot.target?.location)
            ))
        }

        // And what comes after that, while there is an after.
        if snapshot.response == nil {
            for step in planned.dropFirst(plannedIndex) {
                add(step.title, .upcoming, StepDetails(
                    summary: String(localized: "Comes after “\(steps.last?.title ?? "")”."),
                    footnote: String(localized: "Before each step \(Product.name) checks the screen again.")
                ))
            }
            if snapshot.performedActions.count < planned.count,
                let lookAgain = snapshot.steps.first(where: { $0.role == .lookAgain }) {
                add(lookAgain.title, .upcoming, StepDetails(summary: String(localized: "\(Product.name) looks at the screen again and decides what is left to do.")))
            }
        }
        return steps
    }

    private var whatFailed: String { snapshot.statusText ?? String(localized: "This step did not work.") }

    private func standing(of step: Step) -> HUDStep.Standing {
        switch step.status {
        case .completed: return .done
        case .upcoming: return .upcoming
        case .current:
            if snapshot.statusIsError { return .failed }
            switch snapshot.response {
            case nil: return snapshot.confirming ? .waiting : .current
            case .completed: return .done
            case .cancelled: return .stopped
            case .failed: return .failed
            }
        }
    }

    private func standing(ofProposed action: ProposedAction) -> HUDStep.Standing {
        if snapshot.confirming { return .waiting }
        if snapshot.shownOnly { return .shown }
        switch snapshot.response {
        case nil: return snapshot.statusIsError ? .failed : .current
        case .failed: return .failed
        case .cancelled: return action.kind == .decline || action.kind == .ask ? .failed : .stopped
        case .completed:
            switch action.kind {
            case .answer, .decline: return .done
            case .ask: return .asking
            // Nothing was performed, or it would be among those.
            default: return .shown
            }
        }
    }

    // MARK: Words

    static func name(of action: ProposedAction) -> String? {
        [action.label, action.visionTarget, action.app].compactMap { $0 }.first { !$0.isEmpty }
    }

    private func pastSummary(of action: ProposedAction) -> String {
        let name = Self.name(of: action)
        switch action.kind {
        case .click: return name.map { String(localized: "Clicked “\($0)”.") } ?? String(localized: "Clicked the control.")
        case .type: return name.map { String(localized: "Typed into “\($0)”.") } ?? String(localized: "Typed into the field that had the caret.")
        case .scroll:
            let way = (action.direction ?? .down).rawValue
            let times = action.amount ?? 1
            return times > 1 ? String(localized: "Scrolled \(way) \(String(times)) times.") : String(localized: "Scrolled \(way).")
        case .drag: return name.map { String(localized: "Drew on “\($0)”.") } ?? String(localized: "Drew on the drawing area.")
        case .key: return String(localized: "Pressed \(action.keys ?? String(localized: "the keys")).")
        case .open: return String(localized: "Opened \(action.app ?? String(localized: "the app")).")
        case .openURL: return action.app.map { String(localized: "Opened the page in \($0).") } ?? String(localized: "Opened the page.")
        case .point: return name.map { String(localized: "Pointed at “\($0)”. Nothing was clicked.") } ?? String(localized: "Pointed at it. Nothing was clicked.")
        case .highlight: return name.map { String(localized: "Highlighted “\($0)”. Nothing was clicked.") } ?? String(localized: "Highlighted the text. Nothing was clicked.")
        case .answer: return String(localized: "\(Product.name) answered. Nothing was clicked.")
        case .decline: return String(localized: "\(Product.name) can't do this, and says why.")
        case .ask: return String(localized: "\(Product.name) needs to know more before it goes on.")
        }
    }

    // MARK: Details

    private func fact(_ label: String, _ value: String) -> StepDetails.Fact {
        StepDetails.Fact(label: label, value: value)
    }

    private func details(of step: Step, standing: HUDStep.Standing) -> StepDetails {
        switch step.role {
        case .understand:
            return StepDetails(
                summary: String(localized: "This is the request \(Product.name) works on."),
                facts: [
                    fact(String(localized: "Request"), String(localized: "“\(snapshot.request?.text ?? "")”")),
                    fact(String(localized: "Asked by"), snapshot.requestedBy ?? String(localized: "You")),
                ]
            )
        case .findTarget:
            return findTargetDetails(step, standing: standing)
        case .action, .lookAgain, .other:
            let summary = switch standing {
            case .done: String(localized: "This step is finished.")
            case .current: String(localized: "\(Product.name) is on this step now.")
            case .waiting, .asking: String(localized: "\(Product.name) does this once you allow it.")
            case .upcoming: String(localized: "\(Product.name) has not started this step yet.")
            case .failed: whatFailed
            case .stopped: String(localized: "The request ended before this step was finished.")
            case .shown: String(localized: "\(Product.name) only showed this step.")
            }
            return StepDetails(
                summary: summary, facts: step.detail.map { [fact(String(localized: "Detail"), $0)] } ?? [],
                items: items(snapshot.target)
            )
        }
    }

    private var searchedTarget: TargetInfo? { snapshot.searchedTarget ?? snapshot.target }

    /// What the agent looked at, what it settled on, and what decided that.
    private func findTargetDetails(_ step: Step, standing: HUDStep.Standing) -> StepDetails {
        let appName = searchedTarget?.appName
        guard standing != .current else {
            let looking = appName.map { String(localized: "Looking through what is on screen in \($0).") } ?? String(localized: "Looking through what is on screen.")
            return StepDetails(summary: looking, items: items(searchedTarget))
        }
        let looked = appName.map { String(localized: "Looked through what is on screen in \($0).") } ?? String(localized: "Looked at the screen.")
        guard standing == .done else {
            return StepDetails(summary: String(localized: "\(looked) Found nothing to go on with."), items: items(searchedTarget))
        }
        var facts: [StepDetails.Fact] = []
        let found = snapshot.performedActions.first?.action ?? snapshot.proposedAction
        if let found { facts.append(fact(String(localized: "Settled on"), HUDStep.title(of: found))) }
        switch Stage(rawValue: step.detail ?? "") {
        case .rule?: facts.append(fact(String(localized: "Decided by"), String(localized: "A built-in rule, without the model")))
        case .model?: facts.append(fact(String(localized: "Decided by"), String(localized: "The model on this Mac")))
        case .vision?: facts.append(fact(String(localized: "Decided by"), String(localized: "The model, from a picture of the window")))
        case .some(.none), nil: break
        }
        if let confidence = found?.p { facts.append(fact(String(localized: "Confidence"), "\(Int((confidence * 100).rounded()))%")) }
        return StepDetails(summary: looked, facts: facts, items: items(searchedTarget))
    }

    private func details(
        of action: ProposedAction, standing: HUDStep.Standing, appName: String?, location: String?, undo: UndoOffer?
    ) -> StepDetails {
        let summary: String
        var footnote: String?
        switch standing {
        case .done:
            summary = pastSummary(of: action)
            footnote = undo.map { String(localized: "\(HUDContent.undoLabel($0)) takes it back.") }
        case .asking: summary = pastSummary(of: action)
        case .waiting:
            summary = String(localized: "\(Product.name) does this once you allow it.")
            footnote = String(localized: "Nothing happens until you answer.")
        case .current: summary = String(localized: "\(Product.name) is on this step now.")
        case .upcoming: summary = String(localized: "\(Product.name) has not started this step yet.")
        case .shown: summary = String(localized: "\(Product.name) showed you where. Nothing was done.")
        case .stopped:
            let began = snapshot.performedActions.last?.outcome == .interrupted
            summary = began ? String(localized: "\(Product.name) was stopped in the middle of this step.") : String(localized: "The request ended before this step.")
            footnote = began ? String(localized: "Have a look at \(appName ?? String(localized: "the app")): it may be half done.") : nil
        case .failed:
            summary = action.kind == .decline || action.kind == .ask ? pastSummary(of: action) : whatFailed
        }

        var facts: [StepDetails.Fact] = []
        switch action.kind {
        case .type: facts.append(fact(String(localized: "Text"), action.text ?? ""))
        case .openURL: facts.append(fact(String(localized: "Address"), action.text ?? ""))
        case .answer: facts.append(fact(String(localized: "Answer"), action.text ?? ""))
        case .decline: facts.append(fact(String(localized: "Answer"), action.text ?? ""))
        case .ask: facts.append(fact(String(localized: "Question"), action.question ?? ""))
        case .click, .scroll, .drag, .key, .open, .point, .highlight: break
        }
        if action.kind != .open, action.kind != .openURL { facts += place(appName, location) }
        facts.removeAll { $0.value.isEmpty }

        var items: [StepDetails.Item] = []
        if action.kind == .open || action.kind == .openURL, let app = action.app {
            items = [.init(name: app, image: AppIcons.icon(named: app, bundleId: action.appBundleId), systemImage: "app")]
        }
        return StepDetails(summary: summary, facts: facts, items: items, footnote: footnote)
    }

    private func place(_ appName: String?, _ location: String?) -> [StepDetails.Fact] {
        [(String(localized: "App"), appName), (String(localized: "Window"), location)].compactMap { label, value in
            value.flatMap { $0.isEmpty ? nil : fact(label, $0) }
        }
    }

    private func items(_ target: TargetInfo?) -> [StepDetails.Item] {
        guard let target else { return [] }
        var items = [StepDetails.Item(name: target.appName, image: target.icon, systemImage: "app")]
        if let location = target.location, !location.isEmpty, location != target.appName {
            items.append(.init(name: location, image: target.windowThumbnail))
        }
        return items
    }
}

@MainActor enum AppIcons {
    private static var found: [String: NSImage] = [:]

    /// The running app's icon, or that of the installed one before it runs.
    /// Kept, because the overlay asks again with every update.
    static func icon(named name: String, bundleId: String?) -> NSImage? {
        let key = bundleId ?? name
        if let icon = found[key] { return icon }
        let icon = NSWorkspace.shared.runningApplications
            .first { $0.bundleIdentifier == bundleId || (bundleId == nil && $0.localizedName == name) }?.icon
            ?? bundleId.flatMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }
                .map { NSWorkspace.shared.icon(forFile: $0.path) }
        found[key] = icon
        return icon
    }
}
