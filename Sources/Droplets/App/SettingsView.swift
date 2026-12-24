import SwiftUI

/// Settings for the Droplets, in the preview window and on the desktop alike.
struct SettingsView: View {
    var app: AppModel

    var body: some View {
        TabView {
            Tab("Colors", systemImage: "paintpalette") { ColorSettings() }
            Tab("Shape", systemImage: "capsule") { ShapeSettings(app: app) }
            Tab("Motion", systemImage: "waveform.path") { MotionSettings() }
            Tab("Behavior", systemImage: "hand.raised") { BehaviorSettings(app: app) }
            Tab("Cursor", systemImage: "cursorarrow") { CursorSettings(app: app) }
        }
        .frame(width: 520, height: 460)
    }
}

private struct ColorSettings: View {
    @Bindable private var store = ThemeStore.shared

    var body: some View {
        Form {
            Section("Preset") {
                HStack(spacing: 10) {
                    ForEach(DropletTheme.Preset.allCases) { preset in
                        PresetButton(preset: preset, isChosen: store.theme.matches(preset)) {
                            withAnimation { store.theme.use(preset) }
                        }
                    }
                }
            }
            Section("Colors") {
                ColorRow(title: "Asking and primary buttons", color: $store.theme.accent, system: .accentColor)
                ColorRow(title: "Done", color: $store.theme.done, system: .green)
                ColorRow(title: "Problems", color: $store.theme.problem, system: .red)
                ColorRow(title: "Stop button", color: $store.theme.stop, system: .red)
            }
            Section("Glass") {
                Picker("Glass", selection: $store.theme.glass) {
                    ForEach(DropletTheme.GlassKind.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                SliderRow(title: "Tint strength", value: $store.theme.tintStrength, range: 0...2, step: 0.1) {
                    "\(Int(($0 * 100).rounded()))%"
                }
                Toggle("Solid instead of glass", isOn: $store.theme.reducesTransparency)
            }
        }
        .formStyle(.grouped)
    }
}

private struct PresetButton: View {
    var preset: DropletTheme.Preset
    var isChosen: Bool
    var choose: () -> Void

    var body: some View {
        let colors = preset.colors
        Button(action: choose) {
            VStack(spacing: 6) {
                HStack(spacing: 3) {
                    ForEach(
                        Array([
                            colors.accent?.color ?? .accentColor, colors.done?.color ?? .green, colors.stop?.color ?? .red,
                        ].enumerated()), id: \.offset
                    ) { _, color in Circle().fill(color).frame(width: 16, height: 16) }
                }
                Text(preset.title).font(.callout)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 10).fill(.quaternary.opacity(isChosen ? 1 : 0.4)))
            .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(isChosen ? Color.accentColor : .clear, lineWidth: 2) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

private struct ColorRow: View {
    var title: LocalizedStringKey
    @Binding var color: ThemeColor?
    var system: Color

    var body: some View {
        HStack {
            Text(title)
            Spacer()
            if color != nil { Button("Reset") { color = nil }.controlSize(.small) }
            ColorPicker(
                title,
                selection: Binding(get: { color?.color ?? system }, set: { color = ThemeColor($0) }),
                supportsOpacity: false
            )
            .labelsHidden()
        }
    }
}

private struct SliderRow: View {
    var title: LocalizedStringKey
    @Binding var value: Double
    var range: ClosedRange<Double>
    var step: Double
    var words: (Double) -> String

    var body: some View {
        LabeledContent(title) {
            HStack {
                Slider(value: $value, in: range, step: step) { Text(title) }.labelsHidden().frame(width: 200)
                Text(words(value)).monospacedDigit().foregroundStyle(.secondary).frame(width: 52, alignment: .trailing)
            }
        }
    }
}

private struct ShapeSettings: View {
    @Bindable var app: AppModel
    @Bindable private var store = ThemeStore.shared

    var body: some View {
        let points: (Double) -> String = { "\(Int($0)) pt" }
        Form {
            Section("Island") {
                Picker("While nothing goes on", selection: $app.idle) {
                    ForEach(IdleIsland.allCases) { Text($0.title).tag($0) }
                }
                SliderRow(title: "Height", value: $store.theme.islandHeight, range: 40...60, step: 1, words: points)
                SliderRow(title: "Width", value: $store.theme.islandWidth, range: 220...420, step: 10, words: points)
            }
            Section {
                Toggle("Verbose steps", isOn: $store.theme.hasVerboseSteps)
            } header: {
                Text("Steps")
            } footer: {
                Text("Every step under the island shows its name. Turned off, finished and upcoming steps are only icons.")
            }
            Section("Drops") {
                SliderRow(title: "Gap between drops", value: $store.theme.gap, range: 2...16, step: 1, words: points)
                SliderRow(title: "Step size", value: $store.theme.beadHeight, range: 24...36, step: 1, words: points)
                SliderRow(title: "Sheet corners", value: $store.theme.sheetCorners, range: 8...34, step: 1, words: points)
            }
            Section {
                Button("Reset Shape") {
                    let original = DropletTheme()
                    var theme = store.theme
                    (theme.islandHeight, theme.islandWidth) = (original.islandHeight, original.islandWidth)
                    (theme.gap, theme.beadHeight, theme.sheetCorners) = (original.gap, original.beadHeight, original.sheetCorners)
                    theme.hasVerboseSteps = original.hasVerboseSteps
                    store.theme = theme
                }
            }
        }
        .formStyle(.grouped)
    }
}

private struct MotionSettings: View {
    @Bindable private var store = ThemeStore.shared

    var body: some View {
        Form {
            Section {
                SliderRow(title: "Speed", value: $store.theme.speed, range: 0.1...1.5, step: 0.1) {
                    "\(Int(($0 * 100).rounded()))%"
                }
                SliderRow(title: "Bounce", value: $store.theme.bounce, range: 0...0.4, step: 0.02) {
                    "\(Int(($0 * 100).rounded()))%"
                }
            } footer: {
                Text("Slow it down to watch drops split and merge. Play the demo from the preview window or the menu bar.")
            }
            Section {
                Button("Reset Motion") { (store.theme.speed, store.theme.bounce) = (1, DropletTheme().bounce) }
            }
        }
        .formStyle(.grouped)
    }
}

private struct BehaviorSettings: View {
    @Bindable var app: AppModel

    var body: some View {
        Form {
            Section {
                Picker("When it finds an action", selection: $app.policy) {
                    ForEach(ActingPolicy.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.radioGroup)
            } footer: {
                Text("Nothing real is ever clicked. This changes which questions the overlay asks.")
            }
            Section("On the Desktop") {
                Toggle("Show live Droplets", isOn: Binding(get: { app.live.isOn }, set: { _ in app.live.toggle() }))
                Button("Move the Island Back Under the Menu Bar") { app.live.player.resetPosition() }
                    .disabled(!app.live.isOn)
            }
        }
        .formStyle(.grouped)
    }
}

private struct CursorSettings: View {
    @Bindable var app: AppModel

    var body: some View {
        Form {
            Section {
                GeometryReader { geometry in
                    AgentCursorView(
                        look: app.cursor, point: CGPoint(x: geometry.size.width / 2 - 20, y: 40), canvas: geometry.size,
                        words: CursorWords(tag: "Clicking", chip: "New Folder"))
                }
                .frame(height: 100)
                .accessibilityHidden(true)
            }
            Section {
                Picker("Style", selection: $app.cursor.style) {
                    ForEach(CursorStyle.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                Picker("Color", selection: $app.cursor.tint) {
                    ForEach(CursorTint.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                SliderRow(title: "Size", value: $app.cursor.size, range: CursorLook.sizes, step: 0.05) {
                    "\(Int(($0 * 100).rounded()))%"
                }
                Toggle("Glide from one target to the next", isOn: $app.cursor.glides)
            }
        }
        .formStyle(.grouped)
    }
}
