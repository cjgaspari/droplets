import AppKit
import SwiftUI
import UniformTypeIdentifiers

// ---------------------------------------------------------------------------
// Pieces Skyfall Glass, Rail and Spotlight share: icons, the live waveform,
// what a status, a step, a question and a message look like, and glass buttons.
// All of it is read from `HUDContent`, like the Droplets. Buttons draw their own glass
// with `.interactive()` so they shimmer on press, instead of the system
// `.glass` style whose size follows the control size.
// ---------------------------------------------------------------------------

enum MockIcons {
    static let finder = NSWorkspace.shared.icon(forFile: "/System/Library/CoreServices/Finder.app")
    static let pdfDocument = NSWorkspace.shared.icon(for: .pdf)
    static let folder = NSWorkspace.shared.icon(for: .folder)
    /// A small picture of the practice window, for the step details.
    static let windowThumbnail: NSImage? = {
        let renderer = ImageRenderer(content: WindowThumbnail(width: 92, height: 60))
        renderer.scale = 2
        return renderer.nsImage
    }()
}

// MARK: - Liquid spacing

/// How neighbouring drops of glass sit and merge. The merge distance is just
/// over the gap: under it, a new drop fades in instead of splitting off its
/// neighbour; far over it (22 for a gap of 10), pointed necks stay between
/// drops at rest.
enum LiquidSpacing {
    static let gap: CGFloat = 6
    static let mergeDistance: CGFloat = 7
}

// MARK: - Waveform

/// Bars that move with a simulated microphone level while listening, and lie
/// flat otherwise. CHOICE: the level is simulated with sine waves; the real
/// app would feed SessionSnapshot.inputLevel.
struct MockWaveform: View {
    var isActive: Bool
    var barCount = 5
    var barWidth: CGFloat = 3
    var maximumHeight: CGFloat = 16
    var tint: Color = .accentColor

    var body: some View {
        TimelineView(.animation(paused: !isActive)) { context in
            let seconds = context.date.timeIntervalSinceReferenceDate
            HStack(alignment: .center, spacing: barWidth * 0.8) {
                ForEach(0..<barCount, id: \.self) { barIndex in
                    Capsule()
                        .fill(tint)
                        .frame(width: barWidth, height: barHeight(barIndex: barIndex, seconds: seconds))
                }
            }
            .frame(height: maximumHeight)
        }
        .accessibilityHidden(true)
    }

    private func barHeight(barIndex: Int, seconds: Double) -> CGFloat {
        guard isActive else { return barWidth }
        let phase = Double(barIndex) * 0.9
        let level = (sin(seconds * 7.0 + phase) + sin(seconds * 3.1 + phase * 1.7)) / 4 + 0.5
        return max(barWidth, maximumHeight * CGFloat(0.25 + 0.75 * level))
    }
}

// MARK: - Target window thumbnail

/// A tiny drawing of the Finder window, standing in for the ScreenCaptureKit
/// thumbnail the real target chip shows.
struct WindowThumbnail: View {
    var width: CGFloat = 46
    var height: CGFloat = 30

    var body: some View {
        let cornerRadius = height * 0.2
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(.white.opacity(0.92))
            HStack(spacing: 2) {
                ForEach([Color.red, .yellow, .green], id: \.self) { dotColor in
                    Circle().fill(dotColor.opacity(0.85)).frame(width: 3, height: 3)
                }
            }
            .padding(3)
            let columns = Array(repeating: GridItem(.fixed(width * 0.14), spacing: 2), count: 4)
            LazyVGrid(columns: columns, spacing: 2) {
                ForEach(0..<8, id: \.self) { tileIndex in
                    RoundedRectangle(cornerRadius: 1)
                        .fill(tileIndex % 3 == 0 ? Color.blue.opacity(0.55) : Color.gray.opacity(0.35))
                        .frame(height: height * 0.18)
                }
            }
            .padding(.horizontal, 4)
            .padding(.top, height * 0.32)
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .accessibilityHidden(true)
    }
}

// MARK: - What is going on

extension HUDContent {
    /// Nothing to say: a style folds up to its smallest shape.
    var isResting: Bool { !isAboutRequest && message == nil && island.isCompact && !island.isNotice }
    var isRunning: Bool { trailing == .stop }
    var isHearing: Bool { island.glyph == .hearing }
    /// While a request runs there is Stop, and no ✕.
    var canBeClosed: Bool { island.isTyping || (isAboutRequest ? !isRunning : message != nil) }
    var progress: Double? { island.percent.map { Double($0) / 100 } }

    /// The step to look at: the open one, or the one the request is at.
    var stepInFocus: Int? {
        openStep?.id ?? (steps.first { $0.standing != .done && $0.standing != .upcoming } ?? steps.last)?.id
    }
}

/// The standing of the request as a small picture. Waiting and hearing have
/// none: the microphone button shows those.
struct StatusGlyph: View {
    var glyph: HUDContent.Island.Glyph

    var body: some View {
        switch glyph {
        case .microphone, .hearing: EmptyView()
        case .working: DropletSpinner(diameter: 14)
        case .asking: symbol("hand.raised.fill", .accentColor)
        case .question: symbol("questionmark.circle.fill", .accentColor)
        case .paused: symbol("pause.circle.fill", .accentColor)
        case .done: symbol("checkmark.circle.fill", .green)
        case .shown: symbol("eye.fill", .secondary)
        case .declined: symbol("hand.raised.slash.fill", .secondary)
        case .stopped: symbol("stop.circle.fill", .secondary)
        case .failed: symbol("exclamationmark.triangle.fill", .red)
        }
    }

    private func symbol(_ name: String, _ color: Color) -> some View {
        Image(systemName: name).foregroundStyle(color).accessibilityHidden(true)
    }
}

/// Glyph, a few words and the percentage.
struct StatusLine: View {
    var island: HUDContent.Island

    var body: some View {
        HStack(spacing: 7) {
            EverywhereDot(isShown: island.actsEverywhere)
            StatusGlyph(glyph: island.glyph)
            Text(island.title)
                .lineLimit(1)
                // Of what someone is saying, the end is news.
                .truncationMode(island.glyph == .hearing ? .head : .tail)
                .contentTransition(island.glyph == .hearing ? .identity : .opacity)
            if let percent = island.percent {
                Text("\(percent)%")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .contentTransition(.numericText())
                    .fixedSize()
            }
        }
        .help(island.help)
        .accessibilityElement(children: .combine)
    }
}

/// Allowed to act in all apps.
struct EverywhereDot: View {
    var isShown: Bool

    var body: some View {
        if isShown {
            Circle().fill(.red).frame(width: 7, height: 7)
                .help(String(localized: "Allowed in all apps"))
                .accessibilityLabel(String(localized: "Allowed in all apps"))
        }
    }
}

// MARK: - Steps

struct StepGlyph: View {
    var standing: HUDStep.Standing
    var diameter: CGFloat = 16

    var body: some View {
        switch standing {
        case .done: badge("checkmark", .green)
        case .waiting: badge("hand.raised.fill", .accentColor)
        case .asking: badge("questionmark", .accentColor)
        case .failed: badge("exclamationmark", .red)
        case .stopped: badge("stop.fill", .gray)
        case .shown: badge("eye.fill", .gray)
        case .current: DropletSpinner(diameter: diameter).frame(width: diameter, height: diameter)
        case .upcoming:
            Circle()
                .strokeBorder(Color.secondary.opacity(0.6), lineWidth: 1.5)
                .frame(width: diameter, height: diameter)
        }
    }

    private func badge(_ systemImage: String, _ color: Color) -> some View {
        Image(systemName: systemImage)
            .font(.system(size: diameter * 0.55, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: diameter, height: diameter)
            .background(Circle().fill(color.gradient))
    }
}

extension HUDStep.Standing {
    /// The one the request is at, or ended at.
    var isWhereItIs: Bool { self != .done && self != .upcoming }

    /// The color of its glass.
    var color: Color? {
        switch self {
        case .done: .green
        case .current, .waiting, .asking: .accentColor
        case .failed: .red
        case .upcoming, .stopped, .shown: nil
        }
    }
}

/// What a step did, is doing or will do.
struct StepDetailsText: View {
    var step: HUDStep
    var showsTitle = false

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    if showsTitle { Text(step.title).fontWeight(.semibold) }
                    Text(step.standing.words()).foregroundStyle(.secondary)
                }
                Text(step.details.summary).fixedSize(horizontal: false, vertical: true)
            }
            .font(.callout)
            StepFacts(details: step.details)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
    }
}

// MARK: - Room

/// As high as its content, up to `maxHeight` and the room there is. What does
/// not fit scrolls, with `focus` in sight.
struct FittingScroll<Content: View>: View {
    var maxHeight: CGFloat = .infinity
    var focus: Int?
    @ViewBuilder var content: Content

    var body: some View {
        ContentHeight(limit: maxHeight) {
            ScrollViewReader { reader in
                ScrollView { content }
                    .scrollBounceBehavior(.basedOnSize)
                    // It flashed beside the steps whenever their number changed.
                    .scrollIndicators(focus == nil ? .automatic : .never)
                    .onChange(of: focus, initial: true) { _, focus in
                        guard let focus else { return }
                        withAnimation(DropletMetrics.morph) { reader.scrollTo(focus, anchor: .center) }
                    }
            }
        }
    }
}

private nonisolated struct ContentHeight: Layout {
    var limit: CGFloat
    /// About two rows, so that something of it is always seen.
    private static let least: CGFloat = 90

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let ideal = subviews[0].sizeThatFits(ProposedViewSize(width: proposal.width, height: nil))
        let room = max(Self.least, min(limit, proposal.height ?? .infinity))
        return CGSize(width: proposal.width ?? ideal.width, height: min(ideal.height, room))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews[0].place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}

// MARK: - Progress

/// A thin groove with a lit accent fill.
struct ProgressGroove: View {
    var progress: Double
    var height: CGFloat = 4

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.1))
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: [Color.accentColor.opacity(0.75), Color.accentColor],
                            startPoint: .leading, endPoint: .trailing
                        )
                    )
                    .frame(width: geometry.size.width * max(0, min(1, progress)))
                    .shadow(color: Color.accentColor.opacity(0.55), radius: 4)
            }
        }
        .frame(height: height)
        .accessibilityElement()
        .accessibilityLabel("Progress")
        .accessibilityValue("\(Int(progress * 100)) percent")
    }
}

// MARK: - Glass buttons

/// A round glass button. With a tint it becomes a colored glass drop.
struct MockCircleButton: View {
    let systemImage: String
    var diameter: CGFloat = 32
    var tint: Color?
    var glassVariant: Glass = .regular
    let help: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: diameter * 0.38, weight: .semibold))
                .foregroundStyle(tint == nil ? AnyShapeStyle(.primary) : AnyShapeStyle(.white))
                .frame(width: diameter, height: diameter)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .glassEffect(glass, in: .circle)
        .help(help)
        .accessibilityLabel(help)
    }

    private var glass: Glass {
        if let tint { return Glass.regular.tint(tint).interactive() }
        return glassVariant.interactive()
    }
}

/// A key that does what a button does.
enum ButtonKey {
    case enter, commandEnter, escape, undo

    var words: String {
        switch self {
        case .enter: "⏎"
        case .commandEnter: "⌘⏎"
        case .escape: "esc"
        case .undo: "⌘Z"
        }
    }

    var shortcut: KeyboardShortcut {
        switch self {
        case .enter: KeyboardShortcut(.return, modifiers: [])
        case .commandEnter: KeyboardShortcut(.return, modifiers: .command)
        case .escape: KeyboardShortcut(.escape, modifiers: [])
        case .undo: KeyboardShortcut("z", modifiers: .command)
        }
    }

    init(_ emphasis: GlassCapsuleButton.Emphasis) {
        self = switch emphasis {
        case .primary: .enter
        case .secondary: .commandEnter
        case .quiet: .escape
        }
    }
}

/// A capsule glass button for words.
struct MockCapsuleButton: View {
    let title: String
    var systemImage: String?
    var emphasis: GlassCapsuleButton.Emphasis = .secondary
    var tint: Color = .accentColor
    /// Works too, and is written beside the title.
    var key: ButtonKey?
    /// Said to VoiceOver instead of the title.
    var label: String?
    var height: CGFloat = 30
    /// Stretch to the width offered, for stacked buttons.
    var fillsWidth = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let systemImage {
                    Image(systemName: systemImage).font(.system(size: 11, weight: .semibold))
                }
                Text(title).font(.callout.weight(emphasis == .primary ? .semibold : .medium))
                if let key {
                    Text(key.words)
                        .font(.caption2.weight(.medium))
                        .opacity(0.6)
                }
            }
            .foregroundStyle(foreground)
            .padding(.horizontal, height * 0.5)
            .frame(maxWidth: fillsWidth ? .infinity : nil)
            .frame(height: height)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .keyboardShortcut(key?.shortcut)
        .accessibilityLabel(label ?? title)
        .glassEffect(glass, in: .capsule)
    }

    private var foreground: AnyShapeStyle {
        switch emphasis {
        case .primary: AnyShapeStyle(.white)
        case .secondary: AnyShapeStyle(.primary)
        case .quiet: AnyShapeStyle(.secondary)
        }
    }

    private var glass: Glass {
        switch emphasis {
        case .primary: Glass.regular.tint(tint).interactive()
        case .secondary: Glass.regular.interactive()
        // Clear glass made the words unreadable over busy windows.
        case .quiet: Glass.regular.interactive()
        }
    }
}

/// The microphone, which also shows that someone is heard.
struct MicrophoneButton: View {
    var player: RequestPlayer
    var diameter: CGFloat
    private var content: HUDContent { player.model.content }

    var body: some View {
        let isOn = content.isMicrophoneOn
        let help = isOn ? String(localized: "Mute microphone") : String(localized: "Unmute microphone")
        Button(action: player.actions.toggleMicrophone) {
            ZStack {
                if content.isHearing {
                    MockWaveform(isActive: true, barCount: 4, barWidth: 2.5, maximumHeight: diameter * 0.4, tint: .white)
                } else {
                    Image(systemName: isOn ? "mic.fill" : "mic.slash.fill")
                        .font(.system(size: diameter * 0.37, weight: .semibold))
                        .foregroundStyle(isOn ? AnyShapeStyle(.white) : AnyShapeStyle(.secondary))
                }
            }
            .frame(width: diameter, height: diameter)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .glassEffect(isOn ? Glass.regular.tint(.accentColor).interactive() : Glass.regular.interactive(), in: .circle)
        .help(help)
        .accessibilityLabel(help)
    }
}

/// The offer to take the last action back.
struct UndoButton: View {
    var offer: UndoOffer
    var height: CGFloat = 28
    /// The field needs ⌘Z for itself while someone types.
    var hasKey = true
    var action: () -> Void

    var body: some View {
        MockCapsuleButton(
            title: offer.label, systemImage: "arrow.uturn.backward", key: hasKey ? .undo : nil, height: height,
            action: action)
    }
}

// MARK: - Target chip

/// The window the agent works in: thumbnail, app icon, place, and the ↗ that
/// brings it forward. Its own glass sits on whatever glass holds it.
struct TargetChip: View {
    var target: HUDContent.Target
    var showsThumbnail = true
    var reveal: () -> Void

    var body: some View {
        Button(action: reveal) {
            HStack(spacing: 8) {
                if showsThumbnail {
                    WindowThumbnail(width: 38, height: 25)
                }
                if let icon = target.icon {
                    Image(nsImage: icon).resizable().frame(width: 20, height: 20)
                }
                Text(target.location ?? target.appName)
                    .font(.callout.weight(.medium))
                    .lineLimit(1)
                Image(systemName: "arrow.up.forward")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(.leading, showsThumbnail ? 6 : 10)
            .padding(.trailing, 12)
            .padding(.vertical, 5)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .glassEffect(.clear.interactive(), in: .capsule)
        .help("Show \(target.appName)")
        .accessibilityLabel("Working in \(target.appName), \(target.location ?? "")")
    }
}

// MARK: - Words

/// What a question says; its answers are up to the style.
struct PromptWords: View {
    var prompt: HUDContent.Prompt

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(prompt.title).font(.callout.weight(.semibold))
            if let detail = prompt.detail { Text(detail).font(.caption).foregroundStyle(.secondary) }
            if let footnote = prompt.footnote { Text(footnote).font(.caption).foregroundStyle(.tertiary) }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// The answer, or what went wrong. A long one scrolls.
struct MessageRows: View {
    var message: HUDContent.Message

    var body: some View {
        FittingScroll(maxHeight: DropletMetrics.messageMaxHeight) {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(message.rows) { row in
                    HStack(alignment: .firstTextBaseline, spacing: 9) {
                        Image(systemName: row.systemImage)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(row.isError ? AnyShapeStyle(.red) : row.isGood ? AnyShapeStyle(.green) : AnyShapeStyle(.secondary))
                            .accessibilityHidden(true)
                        Text(row.text)
                            .font(.callout)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
