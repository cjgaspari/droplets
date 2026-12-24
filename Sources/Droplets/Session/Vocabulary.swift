import Foundation

/// The name on screen, written in this one place.
enum Product {
    static let name = "Droplets"
}

/// What found the next action.
enum Stage: String, Sendable {
    case rule, model, vision, none
}

enum Direction: String, Sendable, CaseIterable {
    case up, down
}

/// Exactly what a yes would do.
struct ConfirmationDetails: Sendable, Equatable {
    /// What will happen, such as "Click".
    var action: String
    var target: String
    var app: String
    /// Why this is asked.
    var doubt: String?
    var summary: String { "\(action) \(target) in \(app)" }
}

struct UndoOffer: Sendable, Equatable {
    var label: String
    var shortcut: String?
}

/// Why a running request waits: the person took over.
struct LivePauseInfo: Sendable, Equatable {
    var reason: String
}

/// Yes and no answer it; any other question needs words.
func isYesNoQuestion(_ question: String) -> Bool { question.hasPrefix("Did you mean ") }

/// How large the island is while nothing goes on.
enum IdleIsland: String, CaseIterable, Identifiable {
    /// The small island.
    case small
    /// The large island, while it listens or may act in every app.
    case large
    /// Nothing until something happens.
    case hidden

    var id: Self { self }

    var title: String {
        switch self {
        case .small: String(localized: "Small")
        case .large: String(localized: "Large")
        case .hidden: String(localized: "Hidden")
        }
    }
}
