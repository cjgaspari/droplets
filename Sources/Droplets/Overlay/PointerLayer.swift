import AppKit
import SwiftUI

// MARK: - Click ripples

/// The ripple feedback store: each performed click drops an expanding,
/// fading ring at its point on the click-through overlay. Points use the
/// same screen coordinate space as the pointer preview.
@MainActor
final class RippleStore: ObservableObject {
    struct Mark: Identifiable {
        let id = UUID()
        let point: CGPoint
    }

    @Published var marks: [Mark] = []
    @Published var expanded: Set<UUID> = []
    @Published var look = CursorLook()

    func addRipple(at point: CGPoint, reduceMotion: Bool = false) {
        let mark = Mark(point: point)
        marks.append(mark)
        if reduceMotion {
            // No expansion: a plain ring that fades out where it landed.
            withAnimation(.easeIn(duration: 0.4)) {
                _ = expanded.insert(mark.id)
            }
        } else {
            withAnimation(.easeOut(duration: 0.45)) {
                _ = expanded.insert(mark.id)
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) {
            self.marks.removeAll { $0.id == mark.id }
            self.expanded.remove(mark.id)
        }
    }
}

/// The click-through ripple overlay: expanding rings where the agent clicked.
/// Purely visual — the panel ignores mouse events, so input passes through.
struct RippleOverlayView: View {
    @ObservedObject var store: RippleStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                Color.clear
                ForEach(store.marks) { mark in
                    let grew = store.expanded.contains(mark.id)
                    Circle()
                        .strokeBorder(store.look.tint.color, lineWidth: 2.5)
                        .frame(width: 26 * store.look.size, height: 26 * store.look.size)
                        .scaleEffect(reduceMotion ? 1 : (grew ? 2.4 : 1))
                        .opacity(grew ? 0 : 0.9)
                        .position(mark.point)
                }
            }
            .accessibilityElement(children: .ignore)
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Pointer preview

/// Where the pointer is while the agent draws. Apart from the snapshot: it
/// changes 60 times a second and only moves the cursor.
@MainActor
final class PointerTrack: ObservableObject {
    @Published var point: CGPoint?
}

/// The cursor at the pen, not at the middle of the area.
private struct DrawingCursor: View {
    @ObservedObject var track: PointerTrack
    var look: CursorLook
    let start: CGPoint
    let canvas: CGSize
    let words: CursorWords

    var body: some View {
        AgentCursorView(look: look, point: track.point ?? start, canvas: canvas, words: words)
    }
}

/// Where an action is: only shown, being done, or done. The cursor's words
/// follow it, so "Clicking" never stands beside a click that waits for a yes.
enum ActionPhase: Equatable {
    case proposed, performing, performed
}

/// The click-through overlay: the agent's cursor at the action's point, and
/// nothing for an action without one. It only draws; it never clicks.
struct PointerPreviewView: View {
    var action: ProposedAction
    var phase: ActionPhase
    /// Snapshot mode: place the cursor at this canvas point instead of the
    /// action's screen point (the live panel uses the screen point).
    var canvasPoint: CGPoint?
    var look: CursorLook
    /// The cursor glides between targets of one request, not across requests.
    var requestID: String?
    var track: PointerTrack?

    init(
        action: ProposedAction, phase: ActionPhase = .proposed, look: CursorLook = CursorLook(),
        requestID: String? = nil, canvasPoint: CGPoint? = nil, track: PointerTrack? = nil
    ) {
        self.track = track
        self.action = action
        self.phase = phase
        self.look = look
        self.requestID = requestID
        self.canvasPoint = canvasPoint
    }

    /// What the overlay shows for a snapshot; nil keeps it off the screen.
    static func content(of snapshot: SessionSnapshot, now: Date = Date()) -> (action: ProposedAction, phase: ActionPhase)? {
        guard snapshot.isActive(now: now) else { return nil }
        if let action = snapshot.performing {
            switch snapshot.response {
            case nil: return (action, .performing)
            case .completed: return (action, .performed)
            case .cancelled, .failed: return nil
            }
        }
        return snapshot.proposedAction.map { ($0, .proposed) }
    }

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                Color.clear
                switch action.kind {
                case .answer, .decline, .ask:
                    // Said under the island; the overlay stays clear.
                    EmptyView()
                case .click, .type, .scroll, .drag, .point, .highlight:
                    if let target = action.point {
                        let point = canvasPoint ?? target
                        if action.kind == .highlight { highlight(at: point) }
                        let words = CursorWords(action: action, phase: phase)
                        if action.kind == .drag, phase != .proposed, let track {
                            DrawingCursor(track: track, look: stuckToPen, start: point, canvas: geo.size, words: words)
                        } else {
                            AgentCursorView(look: look, point: point, canvas: geo.size, words: words)
                                .id(requestID)
                        }
                    }
                case .open, .openURL, .key:
                    // No place on the screen: the step under the island says it.
                    EmptyView()
                }
            }
            .accessibilityElement()
            .accessibilityLabel(String(localized: "Pointer preview"))
            .accessibilityValue(pointerValue)
        }
    }

    /// Gliding would trail behind the line.
    private var stuckToPen: CursorLook {
        var look = look
        look.glides = false
        return look
    }

    private func highlight(at point: CGPoint) -> some View {
        let width = max(action.width ?? 80, 24)
        let height = max(action.height ?? 18, 12)
        return RoundedRectangle(cornerRadius: 3, style: .continuous)
            .strokeBorder(look.tint.color, lineWidth: 2)
            .background(
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(look.tint.color.opacity(0.18))
            )
            .frame(width: width, height: height)
            .position(x: point.x + width / 2, y: point.y + height / 2)
    }

    private var pointerValue: String {
        guard phase == .proposed else { return CursorWords(action: action, phase: phase).tag }
        let target = action.label ?? action.visionTarget ?? String(localized: "target")
        switch action.kind {
        case .click: return String(localized: "Proposed click on \(target), nothing is clicked")
        case .key: return String(localized: "Proposed press \(action.keys ?? ""), nothing is pressed")
        case .type: return String(localized: "Proposed type \(action.text ?? ""), nothing is typed")
        case .scroll: return String(localized: "Proposed scroll \(action.direction?.rawValue ?? ""), nothing scrolls")
        case .drag: return String(localized: "Proposed drawing, nothing is drawn")
        case .open: return String(localized: "Proposed open \(action.app ?? ""), nothing opens")
        case .openURL: return String(localized: "Proposed open \(action.label ?? action.text ?? ""), nothing opens")
        case .point: return String(localized: "Pointing at \(target), nothing is clicked")
        case .highlight:
            return String(localized: "Highlighting \(action.label ?? action.text ?? String(localized: "text")), nothing is clicked")
        case .answer: return String(localized: "Answer: \(action.text ?? "")")
        case .decline: return String(localized: "Declined: \(action.text ?? "")")
        case .ask: return action.question ?? ""
        }
    }
}

struct LabelChipView: View {
    var text: String

    var body: some View {
        Text(text)
            .font(.caption.weight(.medium))
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(PanelFill().clipShape(Capsule()))
            .overlay {
                Capsule().strokeBorder(.separator, lineWidth: Contrast.separatorLineWidth)
            }
            .shadow(color: .black.opacity(0.15), radius: 8, y: 3)
    }
}

// MARK: - Materials

/// An app/snapshot override for the system Reduce Transparency setting (the
/// system key path is read-only in the SDK, so the override rides beside it).
private struct ReduceTransparencyOverrideKey: EnvironmentKey {
    static let defaultValue = false
}

/// Tinted glass is grey in a window that is not active, and white words on it
/// are lost. The panel over the desktop always looks active.
private struct GlassIsLiveKey: EnvironmentKey {
    static let defaultValue = true
}

extension EnvironmentValues {
    var dropletsReduceTransparency: Bool {
        get { self[ReduceTransparencyOverrideKey.self] }
        set { self[ReduceTransparencyOverrideKey.self] = newValue }
    }

    var glassIsLive: Bool {
        get { self[GlassIsLiveKey.self] }
        set { self[GlassIsLiveKey.self] = newValue }
    }
}

/// System Settings › Accessibility › Display › Increase Contrast. SwiftUI
/// has no environment key for it, so the preference domain is read once per
/// process; under Increase Contrast the separators draw one point thick
/// instead of half a point.
enum Contrast {
    static let enabled: Bool = {
        guard let value = CFPreferencesCopyAppValue(
            "highContrastMode" as CFString,
            "com.apple.universalaccess" as CFString
        ) as? Int else { return false }
        return value != 0
    }()

    static var separatorLineWidth: CGFloat { enabled ? 1.0 : 0.5 }
}

/// A material fill for small shapes (the label beside the cursor).
struct PanelFill: View {
    @Environment(\.accessibilityReduceTransparency) private var systemReduceTransparency
    @Environment(\.dropletsReduceTransparency) private var overrideReduceTransparency
    @Environment(\.colorScheme) private var colorScheme

    private var reduceTransparency: Bool { systemReduceTransparency || overrideReduceTransparency }

    var body: some View {
        Rectangle()
            .fill(
                reduceTransparency ? AnyShapeStyle(Color(nsColor: .windowBackgroundColor))
                : AnyShapeStyle(.thickMaterial)
            )
    }
}
