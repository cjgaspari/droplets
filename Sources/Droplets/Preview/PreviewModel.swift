import AppKit
import Observation
import SwiftUI

// ---------------------------------------------------------------------------
// The preview's state: which style is shown, and on what. The request itself
// is played by one `RequestPlayer`, whatever the style: every style shows the
// same `HUDContent`, so they have the same states and can be compared.
// ---------------------------------------------------------------------------

enum OverlayStyle: String, CaseIterable, Identifiable {
    /// `classic` is called Skyfall Glass on screen.
    case classic, droplets, rail, spotlight

    var id: Self { self }

    var title: String {
        switch self {
        case .classic: "Skyfall Glass"
        case .droplets: "Droplets"
        case .rail: "Rail"
        case .spotlight: "Spotlight"
        }
    }

    var summary: String {
        switch self {
        case .classic:
            "Skyfall's card and bar, rebuilt in glass and trimmed. Steps, chips and buttons are glass on the glass card."
        case .droplets:
            "An island under the menu bar. Status, target and Stop split off as liquid droplets and merge back."
        case .rail:
            "A glass column at the screen edge. Clear glass tiles stack on a frosted plate, with a liquid control dock."
        case .spotlight:
            "A centered command capsule. Steps list like results, with a glass highlight on the current one."
        }
    }

    var shortcutKey: KeyEquivalent {
        switch self {
        case .classic: "1"
        case .droplets: "2"
        case .rail: "3"
        case .spotlight: "4"
        }
    }
}

enum Wallpaper: String, CaseIterable, Identifiable {
    case meadow, tahoe, sunset, night

    var id: Self { self }

    var title: String {
        switch self {
        case .meadow: "Meadow"
        case .tahoe: "Tahoe Blue"
        case .sunset: "Sunset"
        case .night: "Night"
        }
    }
}

enum AppearanceChoice: String, CaseIterable, Identifiable {
    case system, light, dark

    var id: Self { self }

    var title: String {
        switch self {
        case .system: "System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

@Observable
final class PreviewModel {
    var style: OverlayStyle = .droplets
    let player = RequestPlayer()
    var wallpaper: Wallpaper = .meadow
    var appearance: AppearanceChoice = .system
    var previewOverDesktop = false {
        didSet { DesktopPreview.shared.setVisible(previewOverDesktop, model: self) }
    }
}
