import AppKit
import Observation
import SwiftUI

// ---------------------------------------------------------------------------
// What Settings can change about the Droplets: colors, how strong the tints
// are, sizes and motion. The defaults are the design as it was drawn. Both the
// preview window and the live overlay read this one theme.
// ---------------------------------------------------------------------------

/// A color that can be saved.
nonisolated struct ThemeColor: Codable, Equatable, Sendable {
    var red: Double
    var green: Double
    var blue: Double

    init(red: Double, green: Double, blue: Double) { (self.red, self.green, self.blue) = (red, green, blue) }

    init(_ color: Color) {
        let resolved = NSColor(color).usingColorSpace(.sRGB) ?? .systemBlue
        self.init(red: resolved.redComponent, green: resolved.greenComponent, blue: resolved.blueComponent)
    }

    var color: Color { Color(.sRGB, red: red, green: green, blue: blue) }
}

nonisolated struct DropletTheme: Codable, Equatable, Sendable {
    enum GlassKind: String, Codable, CaseIterable, Identifiable {
        case regular, clear
        var id: Self { self }
        var title: String { self == .regular ? "Regular" : "Clear" }
    }

    /// Nil is the system's own color, which follows light, dark and the accent
    /// chosen in System Settings.
    var accent: ThemeColor?
    var done: ThemeColor?
    var problem: ThemeColor?
    var stop: ThemeColor?
    /// 1 is as drawn; 0 leaves the glass without color.
    var tintStrength = 1.0
    var glass = GlassKind.regular
    var reducesTransparency = false

    var islandHeight = 46.0
    var islandWidth = 300.0
    var beadHeight = 28.0
    /// Every step says its name. Otherwise only the one the request is at does,
    /// and the others are icons.
    var hasVerboseSteps = true
    /// The merge distance follows it: one point more, or drops do not split.
    var gap = 6.0
    var sheetCorners = 26.0

    var speed = 1.0
    var bounce = 0.04

    /// Only the look; sizes and motion stay as they are.
    enum Preset: String, CaseIterable, Identifiable {
        case original, ocean, candy, graphite
        var id: Self { self }
        var title: String { rawValue.capitalized }

        var colors: (accent: ThemeColor?, done: ThemeColor?, problem: ThemeColor?, stop: ThemeColor?) {
            switch self {
            case .original: (nil, nil, nil, nil)
            case .ocean:
                (ThemeColor(red: 0.05, green: 0.48, blue: 0.86), ThemeColor(red: 0.05, green: 0.66, blue: 0.68),
                 ThemeColor(red: 0.95, green: 0.42, blue: 0.32), ThemeColor(red: 0.95, green: 0.42, blue: 0.32))
            case .candy:
                (ThemeColor(red: 0.68, green: 0.32, blue: 0.95), ThemeColor(red: 0.98, green: 0.36, blue: 0.64),
                 ThemeColor(red: 1.00, green: 0.45, blue: 0.20), ThemeColor(red: 0.90, green: 0.18, blue: 0.45))
            case .graphite:
                (ThemeColor(red: 0.42, green: 0.45, blue: 0.50), ThemeColor(red: 0.36, green: 0.40, blue: 0.44),
                 ThemeColor(red: 0.75, green: 0.30, blue: 0.28), ThemeColor(red: 0.28, green: 0.30, blue: 0.34))
            }
        }
    }

    mutating func use(_ preset: Preset) { (accent, done, problem, stop) = preset.colors }

    func matches(_ preset: Preset) -> Bool {
        let colors = preset.colors
        return accent == colors.accent && done == colors.done && problem == colors.problem && stop == colors.stop
    }
}

@Observable
final class ThemeStore {
    static let shared = ThemeStore(defaults: .standard)
    private static let key = "droplets.theme"

    @ObservationIgnored private let defaults: UserDefaults
    /// The overlay's panels are laid out by hand, so they need to hear of it.
    @ObservationIgnored var changed: [() -> Void] = []

    var theme: DropletTheme {
        didSet {
            guard theme != oldValue else { return }
            defaults.set(try? JSONEncoder().encode(theme), forKey: Self.key)
            for tell in changed { tell() }
        }
    }

    init(defaults: UserDefaults) {
        self.defaults = defaults
        theme = defaults.data(forKey: Self.key).flatMap(Self.theme) ?? DropletTheme()
    }

    /// What was saved over the defaults: a setting that is newer than the saved
    /// theme must not throw the others away.
    private static func theme(from saved: Data) -> DropletTheme? {
        guard let original = try? JSONEncoder().encode(DropletTheme()),
            var values = try? JSONSerialization.jsonObject(with: original) as? [String: Any],
            let changes = try? JSONSerialization.jsonObject(with: saved) as? [String: Any]
        else { return nil }
        values.merge(changes) { $1 }
        return (try? JSONSerialization.data(withJSONObject: values))
            .flatMap { try? JSONDecoder().decode(DropletTheme.self, from: $0) }
    }
}

enum DropletColors {
    private static var theme: DropletTheme { ThemeStore.shared.theme }
    static var accent: Color { theme.accent?.color ?? .accentColor }
    static var done: Color { theme.done?.color ?? .green }
    static var problem: Color { theme.problem?.color ?? .red }
    static var stop: Color { theme.stop?.color ?? .red }

    static func tint(_ color: Color, _ opacity: Double) -> Color {
        color.opacity(min(1, opacity * theme.tintStrength))
    }
}
