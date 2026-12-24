import AppKit
import SwiftUI

// ---------------------------------------------------------------------------
// The glass every drop is made of, the measures that make drops split and
// merge, and the buttons.
// ---------------------------------------------------------------------------

enum DropletMetrics {
    private static var theme: DropletTheme { ThemeStore.shared.theme }

    /// The merge distance is just over the gap: under it, a new drop fades in
    /// instead of splitting off its neighbour; far over it (22 for a gap of
    /// 10), pointed necks stay between drops at rest.
    static var gap: CGFloat { theme.gap }
    static var mergeDistance: CGFloat { gap + 1 }

    static var dropSize: CGFloat { theme.islandHeight }
    static var compactHeight: CGFloat { theme.islandHeight - 10 }
    static var islandMinWidth: CGFloat { theme.islandWidth }
    static let islandPadding: CGFloat = 18
    static let glyphWidth: CGFloat = 20
    static let islandSpacing: CGFloat = 10
    /// The island while a request is typed: always this wide, so that the
    /// field over it knows its place. CHOICE: a little over the least width,
    /// because requests are sentences.
    static var typingWidth: CGFloat { max(340, islandMinWidth) }
    static var typingFieldWidth: CGFloat { typingWidth - 2 * islandPadding - glyphWidth - islandSpacing }

    static let islandTitleMaxWidth: CGFloat = 340
    /// About what fits into that; a longer status is said below in full.
    /// Chinese, Japanese and Korean characters are twice as wide.
    static func fitsIsland(_ title: String) -> Bool {
        title.unicodeScalars.reduce(0) { $0 + ($1.value >= 0x2E80 ? 2 : 1) } <= 46
    }

    static var beadHeight: CGFloat { theme.beadHeight }
    static var longestBeadTitle: Int { theme.hasVerboseSteps ? 60 : 28 }
    /// CHOICE: a plan of twenty steps wraps into rows of this many; with names
    /// into as many as its width needs.
    static var beadsPerRow: Int { theme.hasVerboseSteps ? .max : 10 }

    static let sheetWidth: CGFloat = 400
    static let messageWidth: CGFloat = 416
    static let messageMaxHeight: CGFloat = 320

    /// Widest thing the overlay can show, and the room around it for the glow
    /// and the shadow of the glass.
    static let contentWidth: CGFloat = 660
    static let margin: CGFloat = 40

    /// The springy curve every change uses, so the glass morphs.
    static var morph: Animation {
        .bouncy(duration: 0.55, extraBounce: theme.bounce).speed(theme.speed)
    }
    static var morphTime: Duration { .milliseconds(Int(800 / theme.speed)) }
}

// MARK: - Glass

/// AppKit dims glass in a window that is not the active one: tints go grey and
/// the light on the edges goes out. The agent's panel must never become active,
/// so the panel says it looks active (see `HUDPanel`).
///
/// CHOICE: AppKit has no way to do that. If a later macOS drops the
/// method, each drop paints its own color instead and stays readable.
enum LiveGlass {
    static let activeAppearance = NSSelectorFromString("_hasActiveAppearance")
    static let keepsTint = NSWindow.instancesRespond(to: activeAppearance)
}

/// Liquid Glass, or a solid fill under Reduce Transparency.
struct DropletGlass<DropShape: InsettableShape>: ViewModifier {
    var shape: DropShape
    var tint: Color?
    var isClear = false
    var isInteractive = false
    @Environment(\.accessibilityReduceTransparency) private var systemReduceTransparency
    @Environment(\.dropletsReduceTransparency) private var overrideReduceTransparency
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        if systemReduceTransparency || overrideReduceTransparency {
            painted(content, over: Color(nsColor: .windowBackgroundColor))
        } else if LiveGlass.keepsTint {
            content.glassEffect(glass(tint), in: shape)
        } else {
            content.background { shape.fill(tint ?? .clear) }.glassEffect(glass(nil), in: shape)
        }
    }

    private func glass(_ tint: Color?) -> Glass {
        let glass = (isClear || ThemeStore.shared.theme.glass == .clear ? Glass.clear : .regular).tint(tint)
        return isInteractive ? glass.interactive() : glass
    }

    private func painted(_ content: Content, over fill: Color) -> some View {
        content
            .background { shape.fill(tint ?? .clear) }
            .background { shape.fill(fill) }
            .overlay { shape.strokeBorder(.separator, lineWidth: Contrast.separatorLineWidth) }
    }
}

extension View {
    func dropletGlass(
        in shape: some InsettableShape, tint: Color? = nil, isClear: Bool = false, isInteractive: Bool = false
    ) -> some View {
        modifier(DropletGlass(shape: shape, tint: tint, isClear: isClear, isInteractive: isInteractive))
    }
}

// MARK: - Buttons

/// A round glass button. With a tint it becomes a colored glass drop.
struct GlassCircleButton: View {
    let systemImage: String
    var diameter: CGFloat
    var tint: Color?
    let help: String
    let action: () -> Void
    @Environment(\.glassIsLive) private var glassIsLive

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: diameter * 0.38, weight: .semibold))
                .foregroundStyle(tint == nil || !glassIsLive ? AnyShapeStyle(.primary) : AnyShapeStyle(.white))
                .frame(width: diameter, height: diameter)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .dropletGlass(in: Circle(), tint: tint, isInteractive: true)
        .help(help)
        .accessibilityLabel(help)
    }
}

/// An answer to a question, a capsule of glass.
struct GlassCapsuleButton: View {
    enum Emphasis { case quiet, secondary, primary }

    let title: String
    var emphasis: Emphasis = .secondary
    /// Said to VoiceOver instead of the title.
    var label: String?
    let action: () -> Void

    private static let height: CGFloat = 34
    @Environment(\.glassIsLive) private var glassIsLive

    var body: some View {
        Button(action: action) { words }
            .buttonStyle(.plain)
            .accessibilityLabel(label ?? title)
            .dropletGlass(in: Capsule(), tint: emphasis == .primary ? DropletColors.accent : nil, isInteractive: true)
    }

    private var words: some View {
        Text(title)
            .font(.callout.weight(emphasis == .primary ? .semibold : .medium))
            .foregroundStyle(foreground)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, Self.height * 0.5)
            .frame(height: Self.height)
            .contentShape(Capsule())
    }

    private var foreground: AnyShapeStyle {
        switch emphasis {
        case .primary: glassIsLive ? AnyShapeStyle(.white) : AnyShapeStyle(.primary)
        case .secondary: AnyShapeStyle(.primary)
        case .quiet: AnyShapeStyle(.secondary)
        }
    }
}

// MARK: - Waveform

/// Bars that move while the agent hears someone, as high as they are loud.
struct LiveWaveform: View {
    var level: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let barWidth: CGFloat = 3
    private static let maximumHeight: CGFloat = 18

    var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { context in
            let seconds = context.date.timeIntervalSinceReferenceDate
            HStack(alignment: .center, spacing: Self.barWidth * 0.8) {
                ForEach(0..<5, id: \.self) { barIndex in
                    Capsule()
                        .fill(DropletColors.accent)
                        .frame(width: Self.barWidth, height: barHeight(barIndex: barIndex, seconds: seconds))
                }
            }
            .frame(height: Self.maximumHeight)
        }
        .accessibilityHidden(true)
    }

    private func barHeight(barIndex: Int, seconds: Double) -> CGFloat {
        let moving = reduceMotion ? 0 : seconds
        let phase = Double(barIndex) * 0.9
        let wave = (sin(moving * 7 + phase) + sin(moving * 3.1 + phase * 1.7)) / 4 + 0.5
        // Speech is about 0.1 to 0.7. Never quite flat: the agent is listening.
        let loudness = 0.35 + 0.65 * min(1, max(0, level) * 1.6)
        return max(Self.barWidth, Self.maximumHeight * CGFloat((0.25 + 0.75 * wave) * loudness))
    }
}

/// The working spinner, drawn like the system's: that one takes its color from
/// the window and turned black on dark glass.
struct DropletSpinner: View {
    var diameter: CGFloat = 16
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let spokes = 8
    private static let turnTime = 0.8

    var body: some View {
        TimelineView(.periodic(from: .now, by: Self.turnTime / Double(Self.spokes))) { context in
            let turns = context.date.timeIntervalSinceReferenceDate / Self.turnTime
            // Slower, not still, under Reduce Motion: it says that work goes on.
            let position = Int((reduceMotion ? turns / 4 : turns) * Double(Self.spokes))
            ZStack {
                ForEach(0..<Self.spokes, id: \.self) { spoke in
                    let age = ((position - spoke) % Self.spokes + Self.spokes) % Self.spokes
                    Capsule()
                        .fill(.primary)
                        .frame(width: diameter * 0.12, height: diameter * 0.28)
                        .offset(y: -diameter * 0.34)
                        .rotationEffect(.degrees(Double(spoke) / Double(Self.spokes) * 360))
                        .opacity(0.75 - 0.6 * Double(age) / Double(Self.spokes - 1))
                }
            }
        }
        .frame(width: diameter, height: diameter)
        .accessibilityHidden(true)
    }
}
