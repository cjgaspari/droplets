import AppKit
import SwiftUI

// ---------------------------------------------------------------------------
// The agent's cursor: how it looks (Settings › Cursor), what it says, and the
// view that draws it on the click-through overlay and in Settings.
// ---------------------------------------------------------------------------

// MARK: - Look

enum CursorStyle: String, CaseIterable {
    case tag, ring, glow

    var title: String {
        switch self {
        case .tag: return String(localized: "Tag")
        case .ring: return String(localized: "Ring")
        case .glow: return String(localized: "Glow")
        }
    }

    var detail: String {
        switch self {
        case .tag: return String(localized: "Says what it’s doing")
        case .ring: return String(localized: "Circles the target")
        case .glow: return String(localized: "A soft highlight")
        }
    }
}

enum CursorTint: String, CaseIterable {
    case accent, blue, purple, pink, orange, green, graphite

    var title: String {
        switch self {
        case .accent: String(localized: "System accent")
        case .blue: String(localized: "Blue")
        case .purple: String(localized: "Purple")
        case .pink: String(localized: "Pink")
        case .orange: String(localized: "Orange")
        case .green: String(localized: "Green")
        case .graphite: String(localized: "Graphite")
        }
    }

    var nsColor: NSColor {
        switch self {
        case .accent: return .controlAccentColor
        case .blue: return .systemBlue
        case .purple: return .systemPurple
        case .pink: return .systemPink
        case .orange: return .systemOrange
        case .green: return .systemGreen
        case .graphite: return .systemGray
        }
    }

    var color: Color { Color(nsColor: nsColor) }

    /// Black or white, whichever reads better on the tint: the accent color
    /// can be yellow.
    var ink: Color { Self.prefersBlackInk(on: nsColor) ? .black : .white }

    static func prefersBlackInk(on color: NSColor) -> Bool {
        guard let rgb = color.usingColorSpace(.sRGB) else { return false }
        func linear(_ value: CGFloat) -> CGFloat {
            value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        let luminance = 0.2126 * linear(rgb.redComponent) + 0.7152 * linear(rgb.greenComponent)
            + 0.0722 * linear(rgb.blueComponent)
        // Not the exact contrast tie (0.18): white on blue is what macOS does.
        return luminance > 0.36
    }

    /// The dot beside the name in the menu, which drops SwiftUI shapes.
    var swatch: NSImage {
        let image = NSImage(size: NSSize(width: 12, height: 12), flipped: false) { rect in
            self.nsColor.setFill()
            NSBezierPath(ovalIn: rect).fill()
            return true
        }
        image.isTemplate = false
        return image
    }
}

struct CursorLook: Equatable {
    static let sizes: ClosedRange<Double> = 0.75...1.75

    var style: CursorStyle = .tag
    var tint: CursorTint = .accent
    var size: Double = 1
    /// Move from one target to the next instead of appearing there.
    var glides = true

    private static let styleKey = "droplets.cursorStyle"
    private static let tintKey = "droplets.cursorColor"
    private static let sizeKey = "droplets.cursorSize"
    private static let glidesKey = "droplets.cursorGlides"

    static func load(from defaults: UserDefaults = .standard) -> CursorLook {
        var look = CursorLook()
        look.style = defaults.string(forKey: styleKey).flatMap(CursorStyle.init) ?? look.style
        look.tint = defaults.string(forKey: tintKey).flatMap(CursorTint.init) ?? look.tint
        if let size = defaults.object(forKey: sizeKey) as? Double {
            look.size = min(max(size, sizes.lowerBound), sizes.upperBound)
        }
        look.glides = defaults.object(forKey: glidesKey) as? Bool ?? look.glides
        return look
    }

    func save(to defaults: UserDefaults = .standard) {
        defaults.set(style.rawValue, forKey: Self.styleKey)
        defaults.set(tint.rawValue, forKey: Self.tintKey)
        defaults.set(size, forKey: Self.sizeKey)
        defaults.set(glides, forKey: Self.glidesKey)
    }
}

// MARK: - Words

/// What the cursor says about an action.
struct CursorWords: Equatable {
    /// The Tag style's words.
    var tag: String
    /// The chip beside Ring and Glow; nil once the action is under way.
    var chip: String?
    /// The arrow for a scroll.
    var symbol: String?
    /// Pointing something out, not acting on it.
    var pointsOut = false

    init(tag: String, chip: String? = nil, symbol: String? = nil, pointsOut: Bool = false) {
        self.tag = tag
        self.chip = chip
        self.symbol = symbol
        self.pointsOut = pointsOut
    }

    init(action: ProposedAction, phase: ActionPhase) {
        let name = [action.label, action.visionTarget].compactMap { $0 }.first { !$0.isEmpty }
        func inPhase(_ proposed: String, _ performing: String, _ performed: String) -> String {
            switch phase {
            case .proposed: proposed
            case .performing: performing
            case .performed: performed
            }
        }
        switch action.kind {
        case .click:
            if phase == .proposed, let name {
                tag = String(localized: "Click \(name)")
            } else {
                tag = inPhase(String(localized: "Click"), String(localized: "Clicking"), String(localized: "Clicked"))
            }
        case .type:
            switch phase {
            case .proposed: tag = String(localized: "Type “\(action.text ?? "")”")
            case .performing: tag = String(localized: "Typing")
            case .performed: tag = String(localized: "Typed")
            }
        case .scroll:
            let way = switch action.direction {
            case .up: String(localized: "up")
            case .down: String(localized: "down")
            case nil: ""
            }
            tag = inPhase(
                String(localized: "Scroll \(way)"), String(localized: "Scrolling \(way)"), String(localized: "Scrolled \(way)"))
            symbol = action.direction == .up ? "arrow.up" : "arrow.down"
        case .drag:
            tag = inPhase(String(localized: "Draw"), String(localized: "Drawing"), String(localized: "Drew"))
        case .point, .highlight:
            tag = name ?? String(localized: "Look here")
            pointsOut = true
        default:
            tag = name ?? ""
        }
        // A click's chip is the bare name, as the ring always had it.
        if phase == .proposed || pointsOut { chip = action.kind == .click ? name : tag }
    }
}

// MARK: - Drawing

/// The arrow, its tip at the origin of its frame.
nonisolated struct CursorArrow: Shape {
    static let size = CGSize(width: 20, height: 27)

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: .zero)
        path.addLine(to: CGPoint(x: 0, y: 25.5))
        path.addQuadCurve(to: CGPoint(x: 2, y: 26.3), control: CGPoint(x: 0, y: 28))
        path.addLine(to: CGPoint(x: 7.6, y: 21))
        path.addLine(to: CGPoint(x: 18.5, y: 21))
        path.addQuadCurve(to: CGPoint(x: 19.4, y: 19), control: CGPoint(x: 21.4, y: 21))
        path.addLine(to: .zero)
        path.closeSubpath()
        return path.applying(CGAffineTransform(
            scaleX: rect.width / Self.size.width, y: rect.height / Self.size.height))
    }
}

/// The cursor at `point` of a canvas. One view for every action, so it can
/// glide from one target to the next.
struct AgentCursorView: View {
    let look: CursorLook
    let point: CGPoint
    let canvas: CGSize
    let words: CursorWords
    /// False for the pictures in the style list.
    var drawsText = true

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The widest words; longer ones are cut in the middle.
    static let maxTextWidth: CGFloat = 220

    /// Words go to the left of the target, or above it, near a screen edge.
    static func flips(point: CGPoint, canvas: CGSize, size: Double) -> (x: Bool, y: Bool) {
        (point.x + (maxTextWidth + 60) * size > canvas.width && point.x > canvas.width / 2,
         point.y + 60 * size > canvas.height && point.y > canvas.height / 2)
    }

    var body: some View {
        ZStack {
            mark
            if drawsText { text }
        }
        .frame(width: 0, height: 0)
        .position(point)
        .animation(look.glides && !reduceMotion ? .easeInOut(duration: 0.2) : nil, value: point)
        .allowsHitTesting(false)
    }

    // Everything below is laid out around the target, the zero-size frame.

    @ViewBuilder
    private var mark: some View {
        let size = look.size
        switch look.style {
        case .tag:
            if words.pointsOut {
                Circle()
                    .strokeBorder(look.tint.color, style: StrokeStyle(lineWidth: 2.5 * size, dash: [6 * size, 4 * size]))
                    .frame(width: 44 * size, height: 44 * size)
                    .fixedSize()
            }
            arrow(fill: look.tint.color, line: .white)
        case .ring:
            Circle()
                .strokeBorder(look.tint.color, style: StrokeStyle(
                    lineWidth: 3 * size, dash: words.pointsOut ? [6 * size, 4 * size] : []))
                .background(Circle().fill(look.tint.color.opacity(0.12)))
                .frame(width: 52 * size, height: 52 * size)
                .fixedSize()
            if let symbol = words.symbol {
                Image(systemName: symbol)
                    .font(.system(size: 20 * size, weight: .semibold))
                    .foregroundStyle(look.tint.color)
                    .fixedSize()
            } else if !words.pointsOut {
                Circle().fill(look.tint.color)
                    .frame(width: 6 * size, height: 6 * size)
                    .fixedSize()
            }
        case .glow:
            Circle()
                .fill(RadialGradient(
                    colors: [look.tint.color.opacity(0.75), look.tint.color.opacity(0)],
                    center: .center, startRadius: 0, endRadius: 36 * size))
                .frame(width: 72 * size, height: 72 * size)
                .fixedSize()
            arrow(fill: .white, line: look.tint.color)
        }
    }

    private func arrow(fill: Color, line: Color) -> some View {
        let width = CursorArrow.size.width * look.size
        let height = CursorArrow.size.height * look.size
        return CursorArrow()
            .fill(fill)
            .overlay(CursorArrow().stroke(line, style: StrokeStyle(lineWidth: 1.8 * look.size, lineJoin: .round)))
            .frame(width: width, height: height)
            .fixedSize()
            .shadow(color: .black.opacity(0.35), radius: 2.5, y: 1.5)
            .offset(x: width / 2, y: height / 2)
    }

    @ViewBuilder
    private var text: some View {
        let flip = Self.flips(point: point, canvas: canvas, size: look.size)
        let corner = Alignment(horizontal: flip.x ? .trailing : .leading, vertical: flip.y ? .bottom : .top)
        // The gap to the target: the tag tucks under the arrow, a chip
        // stands clear of the ring.
        let gap: CGSize = look.style == .tag
            ? CGSize(width: flip.x ? 8 : 17, height: flip.y ? 8 : 25)
            : CGSize(width: 32, height: -12)
        let x = (flip.x ? -gap.width : gap.width) * look.size
        let y = (flip.y && look.style == .tag ? -gap.height : gap.height) * look.size
        Group {
            if look.style == .tag {
                HStack(spacing: 4 * look.size) {
                    if let symbol = words.symbol { Image(systemName: symbol) }
                    Text(words.tag).lineLimit(1).truncationMode(.middle)
                }
                .font(.system(size: 12 * look.size, weight: .semibold))
                .foregroundStyle(look.tint.ink)
                .padding(.horizontal, 10 * look.size)
                .padding(.vertical, 4 * look.size)
                .background(Capsule().fill(look.tint.color))
                .shadow(color: .black.opacity(0.25), radius: 3, y: 1.5)
            } else if let chip = words.chip {
                LabelChipView(text: chip).lineLimit(1).truncationMode(.middle)
            }
        }
        .frame(
            width: Self.maxTextWidth * look.size, height: 80 * look.size,
            alignment: look.style == .tag ? corner : Alignment(horizontal: corner.horizontal, vertical: .top)
        )
        .fixedSize()
        // From centred on the target to hanging off it by a corner.
        .offset(
            x: (flip.x ? -1 : 1) * Self.maxTextWidth * look.size / 2 + x,
            y: (flip.y && look.style == .tag ? -1 : 1) * 40 * look.size + y
        )
    }
}

