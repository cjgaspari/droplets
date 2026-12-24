import AppKit
import Observation
import SwiftUI

// ---------------------------------------------------------------------------
// DropletsView — the overlay: a glass island under the menu bar. As a request
// runs, parts split off it as separate drops (the target app on the left, Stop
// on the right, a bead for each step below), and they merge back when it ends.
// Drops are joined by liquid only while they move; at rest they are apart.
//
// Each layer has a glass container of its own, or everything would flow into
// everything. Whatever comes and goes has a glass ID, or it fades instead of
// splitting off.
// ---------------------------------------------------------------------------

/// What the live overlay draws. The level is apart from the content: it changes
/// many times a second and only moves the waveform.
@MainActor @Observable
final class DropletsModel {
    fileprivate(set) var content: HUDContent
    /// Stop went without Undo taking its place. Taken away at once, its red
    /// would run through the whole island, as if something had failed: it turns
    /// clear first, and then merges back.
    private(set) var isStopLeaving = false
    @ObservationIgnored private var stopTask: Task<Void, Never>?
    var inputLevel: Double = 0
    /// Solid drops, also without the system setting.
    var reducesTransparency: Bool { ThemeStore.shared.theme.reducesTransparency }

    init(content: HUDContent) { self.content = content }

    /// Every change of the content is a morph.
    func show(_ content: HUDContent, animated: Bool = true) {
        guard content != self.content else { return }
        let still = !animated || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let losesStop = !still && self.content.trailing == .stop && content.trailing == nil
        withAnimation(still ? nil : DropletMetrics.morph) {
            self.content = content
            isStopLeaving = losesStop || (isStopLeaving && content.trailing == nil)
        }
        guard losesStop else { return }
        stopTask?.cancel()
        stopTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(Int(300 / ThemeStore.shared.theme.speed)))
            guard !Task.isCancelled, let self else { return }
            withAnimation(DropletMetrics.morph) { self.isStopLeaving = false }
        }
    }
}

/// What the overlay can ask for.
struct DropletsActions {
    /// The request field, in a window that may take the keyboard. The panel over
    /// the desktop may not: there a panel of its own lies over the island.
    var inlineField: InlineRequestField?
    var startTyping: () -> Void = {}
    var toggleMicrophone: () -> Void = {}
    var resetPosition: () -> Void = {}
    var revealTarget: () -> Void = {}
    var stop: () -> Void = {}
    var undo: () -> Void = {}
    var resume: () -> Void = {}
    /// Opens the details of a step, or closes them when they are open.
    var toggleStep: (Int) -> Void = { _ in }
    var confirm: () -> Void = {}
    var cancel: () -> Void = {}
    var permit: (PermissionAnswer) -> Void = { _ in }
    var answer: (Bool) -> Void = { _ in }
    var close: () -> Void = {}
}

struct DropletsView: View {
    var model: DropletsModel
    var actions = DropletsActions()
    @Namespace private var glassNamespace

    private var content: HUDContent { model.content }

    var body: some View {
        VStack(spacing: 12) {
            islandRow
            if !content.steps.isEmpty {
                stepRows.transition(.blurReplace.combined(with: .offset(y: -12)))
            }
            if let prompt = content.prompt {
                DropletPromptSheet(prompt: prompt, actions: actions)
                    .transition(.blurReplace.combined(with: .offset(y: -16)))
            }
            if let message = content.message {
                DropletMessage(message: message, close: actions.close)
                    .dropletGlass(in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .glassEffectID("message", in: glassNamespace)
                    .glassEffectTransition(.materialize)
                    .transition(.blurReplace.combined(with: .offset(y: -16)))
            }
        }
        .environment(\.dropletsReduceTransparency, model.reducesTransparency)
    }

    // MARK: Island

    /// Layer 1: the island and the drops that split off it.
    private var islandRow: some View {
        GlassEffectContainer(spacing: DropletMetrics.mergeDistance) {
            HStack(spacing: DropletMetrics.gap) {
                if let target = content.target {
                    targetDrop(target)
                }
                DropletIsland(island: content.island, model: model, actions: actions)
                    .glassEffectID("island", in: glassNamespace)
                if content.showsResume {
                    GlassCircleButton(
                        systemImage: "play.fill", diameter: DropletMetrics.dropSize, tint: DropletColors.accent,
                        help: String(localized: "Resume"), action: actions.resume
                    )
                    .glassEffectID("resume", in: glassNamespace)
                }
                // Undo takes Stop's place, morphing out of it.
                if content.trailing != nil || model.isStopLeaving {
                    DropletTrailing(
                        trailing: content.trailing, diameter: content.island.height, actions: actions)
                        .glassEffectID("stop", in: glassNamespace)
                }
            }
        }
    }

    private func targetDrop(_ target: HUDContent.Target) -> some View {
        let place = [target.appName, target.location ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")
        return Button(action: actions.revealTarget) {
            Group {
                if let icon = target.icon {
                    Image(nsImage: icon).resizable().frame(width: 26, height: 26)
                } else {
                    Image(systemName: "macwindow").font(.system(size: 17, weight: .medium))
                }
            }
            .frame(width: DropletMetrics.dropSize, height: DropletMetrics.dropSize)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .dropletGlass(in: Circle(), isInteractive: true)
        .glassEffectID("target", in: glassNamespace)
        .help(String(localized: "Working in \(place). Click to show it."))
        .accessibilityLabel(String(localized: "Reveal \(target.appName)"))
        .accessibilityValue(target.location ?? "")
    }

    // MARK: Steps

    /// Layer 2: beads, one per step. A clicked one opens its details in a
    /// sheet right under the row.
    private var stepRows: some View {
        GlassEffectContainer(spacing: DropletMetrics.mergeDistance) {
            VStack(spacing: DropletMetrics.gap) {
                BeadRows(
                    gap: DropletMetrics.gap, width: DropletMetrics.contentWidth, longestRow: DropletMetrics.beadsPerRow
                ) {
                    ForEach(content.steps) { step in
                        DropletBead(step: step, isSelected: step.id == content.openStep?.id) {
                            actions.toggleStep(step.id)
                        }
                        .glassEffectID("bead-\(step.id)", in: glassNamespace)
                    }
                }
                if let step = content.openStep {
                    DropletStepSheet(step: step) { actions.toggleStep(step.id) }
                        .dropletGlass(in: RoundedRectangle(cornerRadius: ThemeStore.shared.theme.sheetCorners, style: .continuous))
                        .glassEffectID("details", in: glassNamespace)
                }
            }
        }
    }
}

/// Beads side by side, in as few rows as they need. The rows are about
/// equally wide, so that the last bead does not stand alone in one.
nonisolated struct BeadRows: Layout {
    var gap: CGFloat
    var width: CGFloat
    var longestRow: Int = .max
    var isCentered = true

    /// The first `limit` that breaks into no more rows than the full width.
    static func rows(_ widths: [CGFloat], gap: CGFloat, width: CGFloat, longestRow: Int) -> [Range<Int>] {
        func broken(at limit: CGFloat) -> [Range<Int>] {
            var rows: [Range<Int>] = []
            var start = 0
            var used: CGFloat = 0
            for (index, bead) in widths.enumerated() {
                if index > start, used + gap + bead > limit || index - start >= longestRow {
                    rows.append(start..<index)
                    (start, used) = (index, bead)
                } else {
                    used += (index > start ? gap : 0) + bead
                }
            }
            return start < widths.count ? rows + [start..<widths.count] : rows
        }
        let fewest = broken(at: width)
        // Rows of a set length are full ones.
        guard fewest.count > 1, longestRow == .max else { return fewest }
        var (tooNarrow, enough) = (widths.max() ?? 0, width)
        if broken(at: tooNarrow).count == fewest.count { return broken(at: tooNarrow) }
        while enough - tooNarrow > 1 {
            let middle = (tooNarrow + enough) / 2
            if broken(at: middle).count == fewest.count { enough = middle } else { tooNarrow = middle }
        }
        return broken(at: enough)
    }

    private func arranged(_ subviews: Subviews) -> (sizes: [CGSize], rows: [Range<Int>]) {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        return (sizes, Self.rows(sizes.map(\.width), gap: gap, width: width, longestRow: longestRow))
    }

    private func width(of row: Range<Int>, _ sizes: [CGSize]) -> CGFloat {
        sizes[row].reduce(CGFloat(row.count - 1) * gap) { $0 + $1.width }
    }

    private func height(of row: Range<Int>, _ sizes: [CGSize]) -> CGFloat { sizes[row].map(\.height).max() ?? 0 }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let (sizes, rows) = arranged(subviews)
        return CGSize(
            width: rows.map { width(of: $0, sizes) }.max() ?? 0,
            height: rows.reduce(CGFloat(max(0, rows.count - 1)) * gap) { $0 + height(of: $1, sizes) })
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let (sizes, rows) = arranged(subviews)
        var y = bounds.minY
        for row in rows {
            var x = isCentered ? bounds.midX - width(of: row, sizes) / 2 : bounds.minX
            let height = height(of: row, sizes)
            for index in row {
                subviews[index].place(at: CGPoint(x: x, y: y + height / 2), anchor: .leading, proposal: .unspecified)
                x += sizes[index].width + gap
            }
            y += height + gap
        }
    }
}

// MARK: - Stop and Undo

/// Stop, and Undo in its place. With neither, clear glass that is about to
/// merge back into the island.
private struct DropletTrailing: View {
    var trailing: HUDContent.Trailing?
    /// As high as the island beside it.
    var diameter: CGFloat
    var actions: DropletsActions

    var body: some View {
        switch trailing {
        case .stop:
            GlassCircleButton(
                systemImage: "stop.fill", diameter: diameter, tint: DropletColors.stop,
                help: String(localized: "Stop"), action: actions.stop
            )
            .accessibilityHint(String(localized: "Cancels the active request. Does not mute the microphone."))
        case .undo(let label):
            GlassCircleButton(
                systemImage: "arrow.uturn.backward", diameter: diameter,
                help: label, action: actions.undo
            )
        case nil:
            Color.clear
                .frame(width: DropletMetrics.dropSize, height: DropletMetrics.dropSize)
                .dropletGlass(in: Circle())
                .accessibilityHidden(true)
        }
    }
}

// MARK: - Island

extension HUDContent.Island {
    fileprivate var height: CGFloat { isCompact ? DropletMetrics.compactHeight : DropletMetrics.dropSize }
}

private struct DropletIsland: View {
    var island: HUDContent.Island
    var model: DropletsModel
    var actions: DropletsActions

    var body: some View {
        HStack(spacing: DropletMetrics.islandSpacing) {
            if island.actsEverywhere {
                Circle()
                    .fill(.red)
                    .frame(width: 7, height: 7)
                    // In the padding, so the field stays where it is.
                    .padding(.trailing, -7 - DropletMetrics.islandSpacing)
                    .offset(x: -11)
                    .help(String(localized: "Allowed in all apps"))
                    .accessibilityLabel(String(localized: "Allowed in all apps"))
            }
            glyph
            if island.isTyping {
                Group {
                    if let field = actions.inlineField { field } else { Color.clear }
                }
                .frame(width: DropletMetrics.typingFieldWidth, height: actions.inlineField == nil ? 1 : 20)
            } else {
                Text(island.title)
                    .font(island.isCompact ? .callout : .callout.weight(.medium))
                    .foregroundStyle(island.isCompact ? .secondary : .primary)
                    .lineLimit(1)
                    // Of what someone is saying, the end is news.
                    .truncationMode(island.glyph == .hearing ? .head : .tail)
                    // Words come faster than they could fade into each other.
                    .contentTransition(island.glyph == .hearing ? .identity : .opacity)
                    .modifier(WidthLimit(width: DropletMetrics.islandTitleMaxWidth))
            }
            if let percent = island.percent {
                Text("\(percent)%")
                    .font(.caption.monospacedDigit().weight(.semibold))
                    .foregroundStyle(.secondary)
                    .contentTransition(.numericText())
                    .fixedSize()
            }
        }
        .padding(.horizontal, island.isCompact ? 14 : DropletMetrics.islandPadding)
        .frame(height: island.height)
        .frame(minWidth: island.isCompact ? 0 : island.isTyping ? DropletMetrics.typingWidth : DropletMetrics.islandMinWidth)
        .contentShape(Capsule())
        // New words come in inside the capsule, and wait there for it to grow.
        .geometryGroup()
        .clipShape(Capsule())
        .dropletGlass(in: Capsule(), tint: tint, isInteractive: true)
        .onTapGesture(count: island.startsTyping ? 1 : 2) {
            island.startsTyping ? actions.startTyping() : actions.resetPosition()
        }
        .help(island.help)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(String(localized: "\(Product.name)"))
        .accessibilityValue(island.isTyping ? "" : island.title)
        .accessibilityAction { if island.startsTyping { actions.startTyping() } }
    }

    @ViewBuilder
    private var glyph: some View {
        switch island.glyph {
        case .microphone(let isOn):
            Button(action: actions.toggleMicrophone) {
                Image(systemName: isOn ? "waveform" : "mic.slash.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: DropletMetrics.glyphWidth, height: 24)
                    .contentShape(Rectangle())
                    .contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(.plain)
            .help(isOn ? String(localized: "Mute microphone") : String(localized: "Unmute microphone"))
            .accessibilityLabel(isOn ? String(localized: "Mute microphone") : String(localized: "Unmute microphone"))
        case .hearing: LiveWaveform(level: model.inputLevel)
        case .working: DropletSpinner()
        case .asking: symbol("hand.raised.fill", DropletColors.accent)
        case .question: symbol("questionmark.circle.fill", DropletColors.accent)
        case .paused: symbol("pause.fill", DropletColors.accent)
        case .done: symbol("checkmark.circle.fill", DropletColors.done)
        case .shown: symbol("eye.fill", .secondary)
        case .declined: symbol("hand.raised.slash.fill", .secondary)
        case .stopped: symbol("stop.circle.fill", .secondary)
        case .failed: symbol("exclamationmark.triangle.fill", DropletColors.problem)
        }
    }

    private func symbol(_ name: String, _ color: Color) -> some View {
        Image(systemName: name).foregroundStyle(color).accessibilityHidden(true)
    }

    private var tint: Color? {
        switch island.tone {
        case .plain: nil
        case .asking: DropletColors.tint(DropletColors.accent, 0.18)
        case .good: DropletColors.tint(DropletColors.done, 0.22)
        case .bad: DropletColors.tint(DropletColors.problem, 0.2)
        }
    }
}

/// As wide as its content, up to `width`: a plain `maxWidth` would take all of
/// it.
private struct WidthLimit: ViewModifier {
    var width: CGFloat

    func body(content: Content) -> some View { Limit(width: width) { content } }

    private struct Limit: Layout {
        var width: CGFloat

        func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
            subviews.first?.sizeThatFits(ProposedViewSize(width: width, height: proposal.height)) ?? .zero
        }

        func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
            subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
        }
    }
}

// MARK: - Beads

/// One step with its name. Without verbose steps, only the current one and one
/// whose details are open have a name, and the others are small drops. A click
/// opens and closes the details.
private struct DropletBead: View {
    var step: HUDStep
    var isSelected: Bool
    var onSelect: () -> Void
    @Environment(\.glassIsLive) private var glassIsLive

    /// The one the request is at, or ended at.
    private var isWhereItIs: Bool {
        switch step.standing {
        case .current, .waiting, .asking, .failed, .stopped, .shown: true
        case .done, .upcoming: false
        }
    }

    private var isExpanded: Bool { ThemeStore.shared.theme.hasVerboseSteps || isWhereItIs || isSelected }

    var body: some View {
        Button(action: onSelect) {
            HStack(spacing: 6) {
                // All as wide as the spinner, so that no bead changes its row
                // when it is done.
                glyph.frame(width: isExpanded ? 13 : nil)
                if isExpanded {
                    Text(step.title.shortened(to: DropletMetrics.longestBeadTitle)).font(.caption.weight(.semibold))
                    if let caption = step.caption {
                        Text(caption.shortened(to: 16)).font(.caption).opacity(0.7)
                    }
                }
            }
            .lineLimit(1)
            .fixedSize()
            .foregroundStyle(step.standing == .done && glassIsLive ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
            .padding(.horizontal, isExpanded ? 12 : 0)
            .frame(minWidth: DropletMetrics.beadHeight, minHeight: DropletMetrics.beadHeight)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .dropletGlass(in: Capsule(), tint: tint, isInteractive: true)
        .pointerStyle(.link)
        .help(isSelected ? String(localized: "Hide details") : String(localized: "\(step.title): show details"))
        .accessibilityLabel(step.title)
        .accessibilityValue(step.standing.words())
        .accessibilityHint(String(localized: "Shows what this step did"))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    @ViewBuilder
    private var glyph: some View {
        switch step.standing {
        case .done: Image(systemName: "checkmark").font(.system(size: 11, weight: .bold))
        case .failed: Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 11)).foregroundStyle(DropletColors.problem)
        case .current, .waiting: DropletSpinner(diameter: 13)
        case .asking: Image(systemName: "questionmark").font(.system(size: 11, weight: .bold))
        case .stopped: Image(systemName: "stop.fill").font(.system(size: 9)).foregroundStyle(.secondary)
        case .shown: Image(systemName: "eye.fill").font(.system(size: 10)).foregroundStyle(.secondary)
        case .upcoming: Circle().fill(.secondary).frame(width: 5, height: 5)
        }
    }

    private var tint: Color? {
        switch step.standing {
        case .done: DropletColors.tint(DropletColors.done, 0.75)
        case .failed: DropletColors.tint(DropletColors.problem, 0.2)
        case .current, .waiting, .asking: DropletColors.tint(DropletColors.accent, 0.25)
        case .upcoming, .stopped, .shown: nil
        }
    }
}

/// What a step did, on a frosted sheet; the app and window as clear tiles.
private struct DropletStepSheet: View {
    var step: HUDStep
    var close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(step.title).font(.headline).lineLimit(2)
                        Text(step.standing.words()).font(.callout).foregroundStyle(.secondary).fixedSize()
                    }
                    Text(step.details.summary)
                        .font(.callout)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                GlassCircleButton(systemImage: "xmark", diameter: 24, help: String(localized: "Hide details"), action: close)
            }

            StepFacts(details: step.details)
        }
        .padding(16)
        .frame(width: DropletMetrics.sheetWidth, alignment: .leading)
        .accessibilityElement(children: .contain)
    }
}

/// What there is to say about a step beyond its summary, one under the other in
/// the stack it is put into.
struct StepFacts: View {
    var details: StepDetails

    var body: some View {
        if !details.facts.isEmpty {
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 12, verticalSpacing: 6) {
                ForEach(details.facts) { fact in
                    GridRow {
                        Text(fact.label).foregroundStyle(.secondary).fixedSize()
                        Text(fact.value).lineLimit(6).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .font(.callout)
        }

        if !details.items.isEmpty {
            GlassEffectContainer(spacing: 2) {
                HStack(spacing: 8) { ForEach(details.items, content: tile) }
            }
        }

        if let footnote = details.footnote {
            Text(footnote).font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func tile(_ item: StepDetails.Item) -> some View {
        HStack(spacing: 8) {
            if let image = item.image {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(maxWidth: 34, maxHeight: 22)
                    .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
            } else {
                Image(systemName: item.systemImage).foregroundStyle(.secondary)
            }
            Text(item.name).font(.callout).lineLimit(1).truncationMode(.middle)
        }
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, minHeight: 34, alignment: .leading)
        .dropletGlass(in: RoundedRectangle(cornerRadius: 12, style: .continuous), isClear: true)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Questions and messages

/// Layer 3: a question, with each answer as its own drop beneath it.
private struct DropletPromptSheet: View {
    var prompt: HUDContent.Prompt
    var actions: DropletsActions

    var body: some View {
        GlassEffectContainer(spacing: DropletMetrics.mergeDistance) {
            VStack(spacing: DropletMetrics.gap) {
                VStack(spacing: 4) {
                    Text(prompt.title).font(.headline)
                    if let detail = prompt.detail {
                        Text(detail).font(.callout).foregroundStyle(.secondary).lineLimit(3)
                    }
                    if let footnote = prompt.footnote {
                        Text(footnote).font(.caption).foregroundStyle(.tertiary).padding(.top, 2)
                    }
                }
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 22)
                .padding(.vertical, 16)
                .frame(width: DropletMetrics.sheetWidth)
                .dropletGlass(in: RoundedRectangle(cornerRadius: ThemeStore.shared.theme.sheetCorners, style: .continuous))

                HStack(spacing: DropletMetrics.gap) {
                    ForEach(prompt.choices) { choice in
                        GlassCapsuleButton(title: choice.title, emphasis: choice.emphasis, label: choice.label) {
                            actions.choose(choice.answer)
                        }
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
    }
}

/// The answer, or what went wrong.
private struct DropletMessage: View {
    var message: HUDContent.Message
    var close: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            ViewThatFits(in: .vertical) {
                rows
                ScrollView { rows }
            }
            .frame(maxHeight: DropletMetrics.messageMaxHeight)
            .fixedSize(horizontal: false, vertical: true)
            if message.canBeClosed {
                GlassCircleButton(systemImage: "xmark", diameter: 24, help: String(localized: "Close"), action: close)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .frame(width: DropletMetrics.messageWidth)
    }

    private var rows: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(message.rows) { row in
                HStack(alignment: .firstTextBaseline, spacing: 9) {
                    Image(systemName: row.systemImage)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(row.isError ? DropletColors.problem : row.isGood ? DropletColors.done : .secondary)
                        .accessibilityHidden(true)
                    Text(row.text)
                        .font(.callout)
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension String {
    /// Cut in the middle, where a name says the least.
    func shortened(to length: Int) -> String {
        guard count > length else { return self }
        let kept = length - 1
        return prefix(kept - kept / 2) + "…" + suffix(kept / 2)
    }
}

/// The request field drawn inside the island, for a window that has the
/// keyboard anyway.
struct InlineRequestField: View {
    @Binding var text: String
    var submit: () -> Void
    var cancel: () -> Void
    var font = Font.callout
    @FocusState private var isFocused: Bool

    var body: some View {
        TextField("Type a request…", text: $text)
            .textFieldStyle(.plain)
            .font(font)
            .focused($isFocused)
            .onSubmit(submit)
            .onExitCommand(perform: cancel)
            .onAppear { isFocused = true }
    }
}
