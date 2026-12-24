import AppKit
import SwiftUI

// ---------------------------------------------------------------------------
// The mock desktop the overlay floats over: a wallpaper, a menu bar and a
// Finder window, so the glass has color and edges to bend. The Finder window
// follows the request (the receipts light up, the Finance folder appears).
// ---------------------------------------------------------------------------

struct StageView: View {
    var model: PreviewModel

    static let menuBarHeight: CGFloat = 26

    var body: some View {
        ZStack(alignment: .topLeading) {
            WallpaperView(wallpaper: model.wallpaper)
            MockMenuBar()
            PracticeFinder(desk: model.player.desk)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(.black.opacity(0.12), lineWidth: 0.5)
                }
                .shadow(color: .black.opacity(0.28), radius: 30, y: 16)
                .accessibilityHidden(true)
                .position(x: 420, y: 300)
            OverlayHost(model: model, topInset: Self.menuBarHeight)
            StyleCaption(style: model.style)
                .padding(.leading, 18)
                .padding(.bottom, 18)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
        }
        .clipped()
    }
}

/// Places the chosen style where it lives on screen.
struct OverlayHost: View {
    var model: PreviewModel
    /// Space taken at the top (the mock menu bar on the stage, nothing on
    /// the real desktop, whose visible frame already leaves it out).
    var topInset: CGFloat

    var body: some View {
        ZStack {
            switch model.style {
            case .classic:
                ClassicGlassOverlay(player: model.player)
                    // A finished request stays while it is read.
                    .onHover { model.player.isHovered = $0 }
                    .padding(.bottom, 28)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            case .droplets:
                InlineDroplets(player: model.player)
                    .padding(.top, topInset + 8)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            case .rail:
                RailOverlay(player: model.player)
                    // A finished request stays while it is read.
                    .onHover { model.player.isHovered = $0 }
                    .padding(.top, topInset + 14)
                    .padding([.trailing, .bottom], 14)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
            case .spotlight:
                SpotlightOverlay(player: model.player)
                    // A finished request stays while it is read.
                    .onHover { model.player.isHovered = $0 }
                    .padding(.top, topInset + 120)
                    .padding(.bottom, 28)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
        }
        .animation(DropletMetrics.morph, value: model.style)
    }
}

/// Names the style on the stage, in a small glass label of its own.
private struct StyleCaption: View {
    var style: OverlayStyle

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(style.title).font(.headline)
            Text(style.summary)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(width: 260, alignment: .leading)
        .padding(12)
        .glassEffect(.regular, in: .rect(cornerRadius: 16))
    }
}

// MARK: - Wallpaper

struct WallpaperView: View {
    var wallpaper: Wallpaper

    var body: some View {
        MeshGradient(width: 3, height: 3, points: Self.points, colors: colors)
            .overlay(alignment: .topTrailing) {
                // A few soft blobs, so refraction has something to bend.
                ZStack {
                    Circle().fill(accentBlob.opacity(0.55)).frame(width: 340).offset(x: -120, y: 380)
                    Circle().fill(secondBlob.opacity(0.5)).frame(width: 260).offset(x: -520, y: 140)
                }
                .blur(radius: 60)
            }
            .ignoresSafeArea()
    }

    private static let points: [SIMD2<Float>] = [
        [0, 0], [0.5, 0], [1, 0],
        [0, 0.5], [0.45, 0.55], [1, 0.5],
        [0, 1], [0.5, 1], [1, 1],
    ]

    private var colors: [Color] {
        switch wallpaper {
        case .meadow:
            [
                Color(red: 0.70, green: 0.74, blue: 0.82), Color(red: 0.72, green: 0.76, blue: 0.84),
                Color(red: 0.68, green: 0.72, blue: 0.80),
                Color(red: 0.66, green: 0.72, blue: 0.70), Color(red: 0.70, green: 0.76, blue: 0.72),
                Color(red: 0.60, green: 0.68, blue: 0.62),
                Color(red: 0.42, green: 0.52, blue: 0.36), Color(red: 0.48, green: 0.58, blue: 0.40),
                Color(red: 0.38, green: 0.48, blue: 0.32),
            ]
        case .tahoe:
            [
                Color(red: 0.55, green: 0.75, blue: 0.98), Color(red: 0.30, green: 0.55, blue: 0.95),
                Color(red: 0.20, green: 0.35, blue: 0.85),
                Color(red: 0.40, green: 0.70, blue: 0.95), Color(red: 0.15, green: 0.45, blue: 0.90),
                Color(red: 0.35, green: 0.25, blue: 0.80),
                Color(red: 0.10, green: 0.30, blue: 0.70), Color(red: 0.25, green: 0.20, blue: 0.65),
                Color(red: 0.05, green: 0.15, blue: 0.45),
            ]
        case .sunset:
            [
                Color(red: 1.00, green: 0.78, blue: 0.48), Color(red: 1.00, green: 0.62, blue: 0.45),
                Color(red: 0.95, green: 0.45, blue: 0.50),
                Color(red: 0.98, green: 0.50, blue: 0.42), Color(red: 0.88, green: 0.35, blue: 0.55),
                Color(red: 0.62, green: 0.30, blue: 0.65),
                Color(red: 0.55, green: 0.25, blue: 0.60), Color(red: 0.38, green: 0.20, blue: 0.55),
                Color(red: 0.20, green: 0.12, blue: 0.40),
            ]
        case .night:
            [
                Color(red: 0.05, green: 0.07, blue: 0.16), Color(red: 0.08, green: 0.10, blue: 0.24),
                Color(red: 0.10, green: 0.08, blue: 0.22),
                Color(red: 0.06, green: 0.18, blue: 0.26), Color(red: 0.08, green: 0.30, blue: 0.34),
                Color(red: 0.16, green: 0.10, blue: 0.30),
                Color(red: 0.03, green: 0.05, blue: 0.10), Color(red: 0.05, green: 0.10, blue: 0.16),
                Color(red: 0.06, green: 0.05, blue: 0.12),
            ]
        }
    }

    private var accentBlob: Color {
        switch wallpaper {
        case .meadow: Color(red: 0.95, green: 0.85, blue: 0.55)
        case .tahoe: Color(red: 0.55, green: 0.95, blue: 1.0)
        case .sunset: Color(red: 1.0, green: 0.85, blue: 0.4)
        case .night: Color(red: 0.2, green: 0.9, blue: 0.7)
        }
    }

    private var secondBlob: Color {
        switch wallpaper {
        case .meadow: Color(red: 0.55, green: 0.70, blue: 0.95)
        case .tahoe: Color(red: 0.9, green: 0.5, blue: 1.0)
        case .sunset: Color(red: 0.6, green: 0.3, blue: 1.0)
        case .night: Color(red: 0.5, green: 0.3, blue: 1.0)
        }
    }
}

// MARK: - Menu bar

private struct MockMenuBar: View {
    var body: some View {
        HStack(spacing: 18) {
            Image(systemName: "apple.logo").font(.system(size: 13, weight: .semibold))
            Text("Finder").fontWeight(.bold)
            ForEach(["File", "Edit", "View", "Go", "Window", "Help"], id: \.self) { menuTitle in
                Text(menuTitle)
            }
            Spacer()
            Image(systemName: "wifi")
            Image(systemName: "battery.75percent")
            Text("Wed Dec 23  9:41 AM")
        }
        .font(.system(size: 13))
        .foregroundStyle(.white)
        .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
        .padding(.horizontal, 14)
        .frame(height: StageView.menuBarHeight)
        .frame(maxWidth: .infinity)
        .background(.black.opacity(0.08))
        .accessibilityHidden(true)
    }
}
