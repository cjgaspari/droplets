import SwiftUI

// ---------------------------------------------------------------------------
// Style 4, Spotlight: type or speak into a centered glass capsule, like
// Spotlight. The steps list under it like search results, the current one
// lit by a tinted glass highlight on the glass panel. Answers to a question
// float below as separate glass keys with their shortcuts.
// ---------------------------------------------------------------------------

struct SpotlightOverlay: View {
    var player: RequestPlayer
    @Namespace private var glassNamespace

    static let width: CGFloat = 640

    private var content: HUDContent { player.model.content }

    var body: some View {
        GlassEffectContainer(spacing: 12) {
            VStack(spacing: 14) {
                commandCapsule
                    .glassEffect(.regular, in: .capsule)
                    .glassEffectID("field", in: glassNamespace)

                if content.isAboutRequest || content.message != nil {
                    resultsPanel
                        .glassEffect(.regular, in: .rect(cornerRadius: 28))
                        .glassEffectID("results", in: glassNamespace)
                        .glassEffectTransition(.matchedGeometry)
                } else if let offer = content.undoOffer {
                    UndoButton(offer: offer, height: 38, hasKey: !content.island.isTyping, action: player.actions.undo)
                        .glassEffectID("undo-key", in: glassNamespace)
                        .transition(.blurReplace)
                }

                if let prompt = content.prompt {
                    HStack(spacing: 10) {
                        ForEach(prompt.choices) { choice in
                            MockCapsuleButton(
                                title: choice.title, emphasis: choice.emphasis,
                                key: content.island.isTyping ? nil : ButtonKey(choice.emphasis), label: choice.label,
                                height: 38
                            ) {
                                player.actions.choose(choice.answer)
                            }
                            .glassEffectID("choice-\(choice.id)", in: glassNamespace)
                        }
                    }
                    .transition(.blurReplace)
                }
            }
        }
    }

    // MARK: Command capsule

    private var commandCapsule: some View {
        GlassEffectContainer(spacing: 4) {
            HStack(spacing: 12) {
                MicrophoneButton(player: player, diameter: 40)

                if content.island.isTyping {
                    field
                } else {
                    HStack(spacing: 8) {
                        // With a request, the line above the steps has it.
                        if !content.isAboutRequest {
                            EverywhereDot(isShown: content.island.actsEverywhere)
                            StatusGlyph(glyph: content.island.glyph)
                        }
                        Text(fieldText)
                            .font(.title3.weight(content.isAboutRequest ? .medium : .regular))
                            .foregroundStyle(content.isAboutRequest ? .primary : .secondary)
                            .lineLimit(1)
                            .truncationMode(content.isHearing ? .head : .middle)
                            .contentTransition(content.isHearing ? .identity : .opacity)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .onTapGesture { if content.island.startsTyping { player.actions.startTyping() } }
                    .help(content.island.help)
                }

                if let target = content.target {
                    TargetChip(target: target, showsThumbnail: false, reveal: player.actions.revealTarget)
                        .fixedSize()
                        .transition(.blurReplace)
                }
                if content.showsResume {
                    MockCircleButton(
                        systemImage: "play.fill", diameter: 34, tint: .accentColor, help: String(localized: "Resume"),
                        action: player.actions.resume
                    )
                    .transition(.blurReplace)
                }
                if content.isRunning {
                    MockCircleButton(
                        systemImage: "stop.fill", diameter: 34, tint: .red, help: String(localized: "Stop"),
                        action: player.actions.stop
                    )
                    .transition(.blurReplace)
                } else if content.canBeClosed {
                    MockCircleButton(
                        systemImage: "xmark", diameter: 34, help: String(localized: "Close"),
                        action: player.closeWhatIsOpen
                    )
                    .transition(.blurReplace)
                }
            }
            .padding(.leading, 9)
            .padding(.trailing, 12)
            .frame(width: Self.width, height: 58)
        }
    }

    private var field: some View {
        var field = player.inlineField
        field.font = .title3
        return field
    }

    private var fieldText: String {
        if let request = content.request { return request }
        return content.isResting ? String(localized: "Ask \(Product.name) to do something…") : content.island.title
    }

    // MARK: Results

    private var resultsPanel: some View {
        GlassEffectContainer(spacing: 2) {
            VStack(alignment: .leading, spacing: 4) {
                if content.isAboutRequest, !content.island.isTyping {
                    HStack(spacing: 12) {
                        StatusLine(island: content.island)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(content.island.tone == .bad ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary))
                        Spacer(minLength: 0)
                        if let progress = content.progress { ProgressGroove(progress: progress).frame(width: 120) }
                    }
                    .padding(.horizontal, 12)
                    .frame(height: 24)
                }

                if !content.steps.isEmpty {
                    FittingScroll(maxHeight: Self.stepsMaxHeight, focus: content.stepInFocus) {
                        GlassEffectContainer(spacing: 2) {
                            VStack(spacing: 4) {
                                ForEach(content.steps) { step in
                                    SpotlightStepRow(step: step, isOpen: step.id == content.openStep?.id) {
                                        player.actions.toggleStep(step.id)
                                    }
                                    .glassEffectID("row-\(step.id)", in: glassNamespace)
                                }
                            }
                        }
                    }
                    .layoutPriority(-1)
                }

                if let message = content.message {
                    MessageRows(message: message)
                        .padding(12)
                        .glassEffect(.clear, in: .rect(cornerRadius: 16))
                        .glassEffectID("message", in: glassNamespace)
                        .glassEffectTransition(.materialize)
                        .padding(.top, content.isAboutRequest ? 4 : 0)
                        .transition(.blurReplace)
                }

                if let prompt = content.prompt {
                    PromptWords(prompt: prompt)
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .glassEffect(.clear.tint(Color.accentColor.opacity(0.14)), in: .rect(cornerRadius: 16))
                        .glassEffectID("prompt", in: glassNamespace)
                        .glassEffectTransition(.materialize)
                        .padding(.top, 4)
                        .transition(.blurReplace)
                }

                if let offer = content.undoOffer {
                    HStack {
                        Spacer()
                        UndoButton(
                            offer: offer, height: 26, hasKey: !content.island.isTyping, action: player.actions.undo
                        )
                        .glassEffectID("undo", in: glassNamespace)
                        .glassEffectTransition(.materialize)
                    }
                    .padding(.top, 4)
                    .transition(.blurReplace)
                }
            }
            .padding(12)
            .frame(width: Self.width)
        }
    }

    /// CHOICE: eight rows, about what Spotlight shows, and half of the next,
    /// which shows that it scrolls.
    private static let stepsMaxHeight: CGFloat = 338
}

/// A step as a result row. The current row carries a tinted glass highlight,
/// like the selected result in Spotlight. A click opens what the step did.
private struct SpotlightStepRow: View {
    var step: HUDStep
    var isOpen: Bool
    var toggle: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                StepGlyph(standing: step.standing, diameter: 18)
                Text(step.title)
                    .font(.callout.weight(step.standing.isWhereItIs || isOpen ? .semibold : .regular))
                    .foregroundStyle(step.standing == .upcoming ? .secondary : .primary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 0)
                Text(step.caption ?? "").font(.caption).foregroundStyle(.secondary)
                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.tertiary)
                    .rotationEffect(.degrees(isOpen ? 90 : 0))
            }
            .frame(height: 20)
            if isOpen { StepDetailsText(step: step).padding(.leading, 30).transition(.blurReplace) }
        }
        .padding(.horizontal, 12)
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
        if step.standing.isWhereItIs {
            return step.standing.color.map { Glass.regular.tint($0.opacity(0.3)) } ?? .regular
        }
        return isOpen ? .clear : .identity
    }
}
