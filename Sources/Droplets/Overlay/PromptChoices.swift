// ---------------------------------------------------------------------------
// The words of a question and its answers, the same in every style.
// ---------------------------------------------------------------------------

@MainActor extension HUDContent.Prompt {
    enum Answer: Equatable { case permit(PermissionAnswer), confirm, cancel, yes, no }

    struct Choice: Identifiable {
        var title: String
        var emphasis = GlassCapsuleButton.Emphasis.secondary
        /// Said to VoiceOver instead of the title.
        var label: String
        var answer: Answer
        var id: String { title }
    }

    var title: String {
        switch self {
        case .permission(let app, _, _): app.question
        case .confirm(let title, _): title
        case .yesOrNo(let question): question
        }
    }

    var detail: String? {
        switch self {
        case .permission(_, let next, _): next
        case .confirm(_, let doubt): doubt
        case .yesOrNo: nil
        }
    }

    var footnote: String? {
        guard case .permission(_, _, let byAgent) = self else { return nil }
        return byAgent ? String(localized: "Holds until the agent disconnects. It still asks before sending, deleting or buying.") : String(localized: "It still asks before sending, deleting or buying.")
    }

    var choices: [Choice] {
        switch self {
        case .permission(let app, _, let byAgent):
            let show = Choice(
                title: String(localized: "Just Show Me"), emphasis: .quiet, label: String(localized: "Just Show Me"),
                answer: .permit(.showOnly))
            let always = Choice(
                title: String(localized: "Always Allow"), label: String(localized: "Always allow in \(app.name)"),
                answer: .permit(.always))
            let once = Choice(
                title: byAgent ? String(localized: "Allow") : String(localized: "Allow Once"), emphasis: .primary,
                label: byAgent ? String(localized: "Allow this agent in \(app.name)") : String(localized: "Allow once in \(app.name)"),
                answer: .permit(.once))
            // "Always" is for the person's own requests, and for an app that
            // can be told from others.
            return app.bundleId != nil && !byAgent ? [show, always, once] : [show, once]
        case .confirm:
            return [
                Choice(
                    title: String(localized: "Cancel"), emphasis: .quiet, label: String(localized: "Cancel confirmation"),
                    answer: .cancel),
                Choice(
                    title: String(localized: "Confirm"), emphasis: .primary, label: String(localized: "Confirm click"),
                    answer: .confirm),
            ]
        case .yesOrNo:
            return [
                Choice(title: String(localized: "No"), emphasis: .quiet, label: String(localized: "Answer no"), answer: .no),
                Choice(title: String(localized: "Yes"), emphasis: .primary, label: String(localized: "Answer yes"), answer: .yes),
            ]
        }
    }
}

extension DropletsActions {
    func choose(_ answer: HUDContent.Prompt.Answer) {
        switch answer {
        case .permit(let permission): permit(permission)
        case .confirm: confirm()
        case .cancel: cancel()
        case .yes: self.answer(true)
        case .no: self.answer(false)
        }
    }
}
