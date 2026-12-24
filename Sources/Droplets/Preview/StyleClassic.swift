import SwiftUI

// ---------------------------------------------------------------------------
// Style 1, Skyfall Glass: today's layout (the request card above the bar)
// rebuilt in Liquid Glass and simplified.
//
// Removed from today's UI: the action time, the static Siri-like mark, the
// Local model badge, the mic tile, the divider above the footer and the
// line-and-ring step tracker. Stop moved to the bar.
//
// Glass layers, each in its own container so it stays a layer and does not
// melt into the one below it:
//   1. the card and the bar (they morph into each other: the card grows out
//      of the bar when a request starts and sinks back into it at the end)
//   2. on the card: step pills, the prompt panel, the details of a step, Close
//      and Undo. On the bar: the mic button, the target chip, Resume and Stop
//   3. on the prompt panel: its choice buttons
// ---------------------------------------------------------------------------

struct ClassicGlassOverlay: View {
    var player: RequestPlayer
    @Namespace private var glassNamespace

    static let width: CGFloat = 580

    private var content: HUDContent { player.model.content }

    var body: some View {
        // Spacing a little under the gap: apart at rest, but the card is
        // drawn out of the bar while it appears.
        GlassEffectContainer(spacing: 12) {
            VStack(spacing: 14) {
                if content.isAboutRequest || content.message != nil {
                    ClassicCard(player: player)
                        .glassEffect(.regular, in: .rect(cornerRadius: 30))
                        .glassEffectID("card", in: glassNamespace)
                        .glassEffectTransition(.matchedGeometry)
                }
                if content.isResting {
                    HStack(spacing: 14) {
                        idleOrb
                        if let offer = content.undoOffer {
                            UndoButton(offer: offer, height: 36, action: player.actions.undo)
                                .glassEffectID("undo", in: glassNamespace)
                        }
                    }
                } else {
                    ClassicBar(player: player)
                        .glassEffect(.regular, in: .capsule)
                        .glassEffectID("bar", in: glassNamespace)
                }
            }
        }
    }

    /// The folded bar: a single glass drop. CHOICE: a waveform glyph replaces
    /// the Siri-like mark; the mark could also go entirely.
    private var idleOrb: some View {
        Button(action: player.actions.startTyping) {
            Image(systemName: content.isMicrophoneOn ? "waveform" : "mic.slash.fill")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(content.isMicrophoneOn ? .primary : .secondary)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 52, height: 52)
                .overlay(alignment: .topTrailing) { EverywhereDot(isShown: content.island.actsEverywhere).padding(9) }
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .circle)
        .glassEffectID("bar", in: glassNamespace)
        .help(content.island.help)
        .accessibilityLabel(Product.name)
    }
}

// MARK: - Card

private struct ClassicCard: View {
    var player: RequestPlayer
    // Every glass piece that comes and goes gets its own ID: without one, a
    // new piece morphed out of an unnamed neighbour and took its content.
    @Namespace private var cardNamespace

    private var content: HUDContent { player.model.content }

    var body: some View {
        GlassEffectContainer(spacing: 6) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top, spacing: 12) {
                    if let request = content.request {
                        Text("“\(request)”")
                            .font(.title3.weight(.semibold))
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    } else if let message = content.message {
                        // About the agent itself, and not about a request.
                        MessageRows(message: message).padding(.top, 4)
                    }
                    if content.canBeClosed {
                        MockCircleButton(
                            systemImage: "xmark", diameter: 26, help: String(localized: "Close"),
                            action: player.closeWhatIsOpen
                        )
                        .glassEffectID("close", in: cardNamespace)
                        .transition(.blurReplace)
                    }
                }

                if let prompt = content.prompt {
                    ClassicPromptPanel(prompt: prompt, choose: player.actions.choose)
                        .glassEffectID("prompt", in: cardNamespace)
                        .glassEffectTransition(.materialize)
                        .transition(.blurReplace)
                }
                if content.isAboutRequest, let message = content.message {
                    MessageRows(message: message).transition(.blurReplace)
                }

                if !content.steps.isEmpty {
                    ClassicStepPills(
                        steps: content.steps, openID: content.openStep?.id, focus: content.stepInFocus,
                        namespace: cardNamespace, toggle: player.actions.toggleStep)
                }
                if let step = content.openStep {
                    StepDetailsText(step: step, showsTitle: true)
                        .padding(14)
                        .glassEffect(.clear, in: .rect(cornerRadius: 20))
                        .glassEffectID("details", in: cardNamespace)
                        .glassEffectTransition(.materialize)
                        .transition(.blurReplace)
                }

                // CHOICE: Stop moved from the card's footer to the bar, next
                // to the target, so the footer only appears for Undo.
                if let offer = content.undoOffer {
                    UndoButton(offer: offer, hasKey: !content.island.isTyping, action: player.actions.undo)
                        .glassEffectID("undo", in: cardNamespace)
                        .glassEffectTransition(.materialize)
                        .transition(.blurReplace)
                }
            }
            .padding(18)
            .frame(width: ClassicGlassOverlay.width, alignment: .leading)
        }
    }
}

/// Steps as glass pills: green glass for done, accent glass for the current
/// one, clear glass for what comes next. A click shows what the step did.
private struct ClassicStepPills: View {
    var steps: [HUDStep]
    var openID: Int?
    var focus: Int?
    var namespace: Namespace.ID
    var toggle: (Int) -> Void

    /// CHOICE: five rows of a long plan and half of the next, which shows that
    /// it scrolls.
    private static let maxHeight: CGFloat = 205

    var body: some View {
        FittingScroll(maxHeight: Self.maxHeight, focus: focus) {
            GlassEffectContainer(spacing: 4) {
                BeadRows(gap: 8, width: ClassicGlassOverlay.width - 36, isCentered: false) {
                    ForEach(steps) { step in
                        pill(step).glassEffectID("pill-\(step.id)", in: namespace)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func pill(_ step: HUDStep) -> some View {
        Button { toggle(step.id) } label: {
            HStack(spacing: 6) {
                StepGlyph(standing: step.standing, diameter: 15)
                Text(step.title.shortened(to: 60))
                    .font(.caption.weight(step.standing.isWhereItIs || step.id == openID ? .semibold : .regular))
                    .foregroundStyle(step.standing == .upcoming ? .secondary : .primary)
                if let caption = step.caption {
                    Text(caption.shortened(to: 16)).font(.caption).foregroundStyle(.secondary)
                }
            }
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 10)
            .frame(height: 30)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .glassEffect(glass(for: step.standing).interactive(), in: .capsule)
        .help(step.id == openID ? String(localized: "Hide details") : String(localized: "\(step.title): show details"))
        .accessibilityValue(step.standing.words())
    }

    private func glass(for standing: HUDStep.Standing) -> Glass {
        standing.color.map { Glass.regular.tint($0.opacity(0.3)) } ?? (standing == .upcoming ? .clear : .regular)
    }
}

/// Permission or confirmation: a clear glass panel on the card, with glass
/// buttons on the panel.
private struct ClassicPromptPanel: View {
    var prompt: HUDContent.Prompt
    var choose: (HUDContent.Prompt.Answer) -> Void

    private var systemImage: String {
        switch prompt {
        case .permission: "cursorarrow.click.2"
        case .confirm: "hand.raised.fill"
        case .yesOrNo: "questionmark.bubble.fill"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: systemImage)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 22)
                PromptWords(prompt: prompt)
            }
            GlassEffectContainer(spacing: 4) {
                HStack(spacing: 8) {
                    Spacer()
                    ForEach(prompt.choices) { choice in
                        MockCapsuleButton(title: choice.title, emphasis: choice.emphasis, label: choice.label, height: 28) {
                            choose(choice.answer)
                        }
                    }
                }
            }
        }
        .padding(14)
        .glassEffect(.clear, in: .rect(cornerRadius: 20))
    }
}

// MARK: - Bar

private struct ClassicBar: View {
    var player: RequestPlayer
    @Namespace private var barNamespace

    private var content: HUDContent { player.model.content }

    var body: some View {
        GlassEffectContainer(spacing: 6) {
            HStack(spacing: 12) {
                // It takes the place of the old mark's moving ribbons.
                MicrophoneButton(player: player, diameter: 38)
                    .glassEffectID("mic", in: barNamespace)

                status

                if let target = content.target {
                    TargetChip(target: target, reveal: player.actions.revealTarget)
                        .fixedSize()
                        .glassEffectID("target", in: barNamespace)
                        .glassEffectTransition(.materialize)
                        .transition(.blurReplace)
                }
                if content.showsResume {
                    MockCircleButton(
                        systemImage: "play.fill", diameter: 38, tint: .accentColor, help: String(localized: "Resume"),
                        action: player.actions.resume
                    )
                    .glassEffectID("resume", in: barNamespace)
                    .transition(.blurReplace)
                }
                if content.isRunning {
                    MockCircleButton(
                        systemImage: "stop.fill", diameter: 38, tint: .red, help: String(localized: "Stop"),
                        action: player.actions.stop
                    )
                    .glassEffectID("stop", in: barNamespace)
                    .transition(.blurReplace)
                }
            }
            .padding(.leading, 8)
            .padding(.trailing, 10)
            .padding(.vertical, 8)
            .frame(width: ClassicGlassOverlay.width)
        }
    }

    @ViewBuilder
    private var status: some View {
        if content.island.isTyping {
            player.inlineField
        } else {
            VStack(alignment: .leading, spacing: 6) {
                StatusLine(island: content.island).font(.callout)
                if let progress = content.progress {
                    ProgressGroove(progress: progress)
                        .frame(maxWidth: 220)
                        .transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture { if content.island.startsTyping { player.actions.startTyping() } }
        }
    }
}
