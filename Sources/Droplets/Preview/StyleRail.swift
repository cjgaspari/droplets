import SwiftUI

// ---------------------------------------------------------------------------
// Style 3, Rail: a column at the screen edge, out of the way of the work.
// A frosted glass plate holds clear glass tiles (glass on glass): the
// request, the target, one tile per step, the question. Under the plate, a
// dock of round glass buttons that split off each other as they appear. Idle,
// the whole rail folds into a slim glass tab.
//
// The rail is never higher than the screen: the steps give way and scroll.
// ---------------------------------------------------------------------------

struct RailOverlay: View {
    var player: RequestPlayer
    @Namespace private var glassNamespace

    static let width: CGFloat = 340

    private var content: HUDContent { player.model.content }

    var body: some View {
        GlassEffectContainer(spacing: LiquidSpacing.mergeDistance) {
            VStack(alignment: .trailing, spacing: content.isResting ? LiquidSpacing.gap : 18) {
                if content.isResting {
                    idleTab
                    if let offer = content.undoOffer {
                        MockCircleButton(
                            systemImage: "arrow.uturn.backward", diameter: 46, help: offer.label,
                            action: player.actions.undo
                        )
                        .glassEffectID("dock-undo", in: glassNamespace)
                    }
                } else {
                    plate
                        .glassEffect(.regular, in: .rect(cornerRadius: 30))
                        .glassEffectID("plate", in: glassNamespace)
                    dock
                }
            }
        }
    }

    // MARK: Plate

    private var plate: some View {
        GlassEffectContainer(spacing: 3) {
            VStack(alignment: .leading, spacing: 8) {
                headerTile

                if let target = content.target {
                    TargetChip(target: target, reveal: player.actions.revealTarget)
                        .glassEffectID("target", in: glassNamespace)
                        .transition(.blurReplace)
                }

                if !content.steps.isEmpty {
                    FittingScroll(focus: content.stepInFocus) {
                        GlassEffectContainer(spacing: 3) {
                            VStack(spacing: 8) {
                                ForEach(content.steps) { step in
                                    RailStepTile(
                                        step: step, isOpen: step.id == content.openStep?.id,
                                        progress: content.progress
                                    ) { player.actions.toggleStep(step.id) }
                                        .glassEffectID("step-\(step.id)", in: glassNamespace)
                                }
                            }
                        }
                    }
                    .layoutPriority(-1)
                }

                if let prompt = content.prompt {
                    RailPromptTile(prompt: prompt, hasKeys: !content.island.isTyping, choose: player.actions.choose)
                        .glassEffectID("prompt", in: glassNamespace)
                        .glassEffectTransition(.materialize)
                        .transition(.blurReplace)
                }

                if let message = content.message {
                    MessageRows(message: message)
                        .padding(14)
                        .glassEffect(.clear, in: .rect(cornerRadius: 20))
                        .glassEffectID("message", in: glassNamespace)
                        .glassEffectTransition(.materialize)
                        .transition(.blurReplace)
                }
            }
            .padding(10)
            .frame(width: Self.width)
        }
    }

    /// How it stands, and what was asked. The field while someone types.
    private var headerTile: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                if content.isHearing {
                    MockWaveform(isActive: true, barCount: 5, barWidth: 2.5, maximumHeight: 14)
                    Text(String(localized: "Listening"))
                } else if content.island.isTyping {
                    Image(systemName: "keyboard")
                    Text(String(localized: "Your request"))
                } else {
                    StatusLine(island: content.island)
                }
                Spacer(minLength: 0)
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(content.island.tone == .bad ? AnyShapeStyle(.red) : AnyShapeStyle(Color.accentColor))

            if content.island.isTyping {
                field
            } else if content.isHearing {
                Text(content.island.title)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else if let request = content.request {
                Text("“\(request)”")
                    .font(.title3.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .onTapGesture { if content.island.startsTyping, !content.island.isTyping { player.actions.startTyping() } }
        .glassEffect(.clear, in: .rect(cornerRadius: 22))
        .glassEffectID("header", in: glassNamespace)
    }

    private var field: some View {
        var field = player.inlineField
        field.font = .title3
        return field
    }

    // MARK: Dock

    private var dock: some View {
        HStack(spacing: LiquidSpacing.gap) {
            MicrophoneButton(player: player, diameter: 42)
                .glassEffectID("dock-mic", in: glassNamespace)
            if let offer = content.undoOffer {
                MockCircleButton(
                    systemImage: "arrow.uturn.backward", diameter: 42, help: offer.label, action: player.actions.undo
                )
                .glassEffectID("dock-undo", in: glassNamespace)
            }
            if content.showsResume {
                MockCircleButton(
                    systemImage: "play.fill", diameter: 42, tint: .accentColor, help: String(localized: "Resume"),
                    action: player.actions.resume
                )
                .glassEffectID("dock-resume", in: glassNamespace)
            }
            if content.isRunning {
                MockCircleButton(
                    systemImage: "stop.fill", diameter: 42, tint: .red, help: String(localized: "Stop"),
                    action: player.actions.stop
                )
                .glassEffectID("dock-stop", in: glassNamespace)
            }
            if content.canBeClosed {
                MockCircleButton(
                    systemImage: "xmark", diameter: 42, help: String(localized: "Close"), action: player.closeWhatIsOpen
                )
                .glassEffectID("dock-close", in: glassNamespace)
            }
        }
        // The dock moves as one while the plate grows: without this, a new
        // button waits at the end while the others are still on their way.
        .geometryGroup()
    }

    // MARK: Idle

    private var idleTab: some View {
        let isOn = content.isMicrophoneOn
        return VStack(spacing: 0) {
            Button(action: player.actions.startTyping) {
                Image(systemName: "waveform")
                    .font(.system(size: 16, weight: .semibold))
                    .frame(width: 46, height: 54)
                    .overlay(alignment: .topTrailing) { EverywhereDot(isShown: content.island.actsEverywhere).padding(9) }
                    .contentShape(Rectangle())
            }
            .help(content.island.help)
            .accessibilityLabel(Product.name)
            Button(action: player.actions.toggleMicrophone) {
                Image(systemName: isOn ? "mic.fill" : "mic.slash.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 46, height: 54)
                    .contentShape(Rectangle())
            }
            .help(isOn ? String(localized: "Mute microphone") : String(localized: "Unmute microphone"))
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .capsule)
        .glassEffectID("plate", in: glassNamespace)
    }
}

/// One step on the plate. Done steps shrink to a line, the current one shows
/// how far the request is. A click opens up what the step did.
private struct RailStepTile: View {
    var step: HUDStep
    var isOpen: Bool
    var progress: Double?
    var toggle: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 9) {
                StepGlyph(standing: step.standing, diameter: 17)
                Text(step.title)
                    .font(.callout.weight(step.standing.isWhereItIs || isOpen ? .semibold : .regular))
                    .foregroundStyle(step.standing == .upcoming ? .secondary : .primary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 0)
                if let caption = step.caption {
                    Text(caption).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            .frame(minHeight: 20)
            if step.standing == .current, let progress {
                ProgressGroove(progress: progress)
            }
            if isOpen { StepDetailsText(step: step).transition(.blurReplace) }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .contentShape(Rectangle())
        .onTapGesture(perform: toggle)
        .glassEffect(glass, in: .rect(cornerRadius: 14))
        .pointerStyle(.link)
        .help(isOpen ? String(localized: "Hide details") : String(localized: "\(step.title): show details"))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityValue(step.standing.words())
        .accessibilityAction { toggle() }
    }

    private var glass: Glass {
        step.standing.color.map { Glass.clear.tint($0.opacity(step.standing == .done ? 0.16 : 0.22)) } ?? .clear
    }
}

private struct RailPromptTile: View {
    var prompt: HUDContent.Prompt
    var hasKeys: Bool
    var choose: (HUDContent.Prompt.Answer) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            PromptWords(prompt: prompt)
            GlassEffectContainer(spacing: 4) {
                VStack(spacing: 6) {
                    ForEach(prompt.choices.reversed()) { choice in
                        MockCapsuleButton(
                            title: choice.title, emphasis: choice.emphasis, key: hasKeys ? ButtonKey(choice.emphasis) : nil,
                            label: choice.label, height: 32, fillsWidth: true
                        ) {
                            choose(choice.answer)
                        }
                    }
                }
            }
        }
        .padding(14)
        .glassEffect(.clear.tint(Color.accentColor.opacity(0.12)), in: .rect(cornerRadius: 22))
    }
}
