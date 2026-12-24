import Foundation

// ---------------------------------------------------------------------------
// ActingPolicy — may the agent click and type, and who said so
//
// The default is to ask, once per app, at the moment there is something to
// do. The answer covers routine steps only: a risky action (sending,
// deleting, buying…) keeps its own confirmation, unless the person turned
// every confirmation off (`neverAsk`).
// ---------------------------------------------------------------------------

/// What the agent does with an action it found.
enum ActingPolicy: String, CaseIterable, Sendable {
    /// Ask before acting in an app that is not allowed yet.
    case ask
    /// Point at it, never act.
    case showOnly
    /// Act in every app; risky actions still ask.
    case always
    /// Act in every app and confirm nothing, risky actions included.
    case neverAsk

    /// No app needs a yes first.
    var actsEverywhere: Bool { self == .always || self == .neverAsk }

    var title: String {
        switch self {
        case .ask: return "Ask for each app"
        case .showOnly: return "Only show me"
        case .always: return "Allow in all apps"
        case .neverAsk: return "Never ask, not even before sending or deleting"
        }
    }
}

/// The app a permission question is about.
struct AppPermissionRequest: Equatable, Sendable {
    /// The bundle identifier; nil when the app has none. Such an app can be
    /// allowed for one request only: a name alone is no identity.
    var bundleId: String?
    var name: String
    /// The step opens the app rather than acting in the one in front.
    var opens: Bool

    init(bundleId: String?, name: String, opens: Bool = false) {
        self.bundleId = bundleId
        self.name = name
        self.opens = opens
    }

    var question: String {
        opens ? "Let \(Product.name) open and use \(name)?" : "Let \(Product.name) click and type in \(name)?"
    }

    /// Identity within one request.
    var key: String { bundleId ?? "name:\(name)" }
}

enum PermissionAnswer: Sendable {
    /// Act in this app until the request ends.
    case once
    /// Act in this app from now on.
    case always
    /// Leave the action on screen and do nothing.
    case showOnly
}
