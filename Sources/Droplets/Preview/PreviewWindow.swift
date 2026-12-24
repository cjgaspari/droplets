import SwiftUI

// ---------------------------------------------------------------------------
// The preview window: a pretend desktop with the overlay on it, and a toolbar
// to pick the style, the moment of the request, the wallpaper and appearance.
//
// Keys: ⌘1 to ⌘4 style, ⌘[ and ⌘] state, ⌘P demo, ⌘L live Droplets.
// ---------------------------------------------------------------------------

struct PreviewWindow: View {
    var app: AppModel
    @Bindable var model: PreviewModel
    @Environment(\.openSettings) private var openSettings

    private var player: RequestPlayer { model.player }

    var body: some View {
        StageView(model: model)
            .keepsGlassLive()
            .preferredColorScheme(model.appearance.colorScheme)
            .onAppear { if CommandLine.arguments.contains("--settings") { openSettings() } }
            .toolbar {
                ToolbarItem(placement: .navigation) {
                    Picker("Style", selection: $model.style) {
                        ForEach(OverlayStyle.allCases) { style in
                            Text(style.title).tag(style)
                        }
                    }
                    .pickerStyle(.segmented)
                    .help("Overlay style (⌘1–⌘4)")
                }

                ToolbarItemGroup(placement: .principal) {
                    Button(action: { player.jump(to: player.moment.next(-1)) }) {
                        Label("Previous State", systemImage: "chevron.left")
                    }
                    .keyboardShortcut("[", modifiers: .command)
                    .help("Previous state (⌘[)")

                    statePicker
                        .frame(width: 170)
                        .help("Moment of the request")

                    Button(action: { player.jump(to: player.moment.next(1)) }) {
                        Label("Next State", systemImage: "chevron.right")
                    }
                    .keyboardShortcut("]", modifiers: .command)
                    .help("Next state (⌘])")

                    Button(action: player.toggleDemo) {
                        Label(player.isPlayingDemo ? "Stop Demo" : "Play Demo", systemImage: player.isPlayingDemo ? "stop.fill" : "play.fill")
                    }
                    .keyboardShortcut("p", modifiers: .command)
                    .help("Play a whole request (⌘P)")
                }

                ToolbarItemGroup(placement: .primaryAction) {
                    Toggle(isOn: Binding(get: { app.live.isOn }, set: { _ in app.live.toggle() })) {
                        Label("Live on Desktop", systemImage: "drop.fill")
                    }
                    .help("Run Droplets on your real desktop (⌘L)")

                    Menu {
                        Picker("Wallpaper", selection: $model.wallpaper) {
                            ForEach(Wallpaper.allCases) { Text($0.title).tag($0) }
                        }
                        Picker("Appearance", selection: $model.appearance) {
                            ForEach(AppearanceChoice.allCases) { Text($0.title).tag($0) }
                        }
                        Divider()
                        Toggle("Lay This Preview Over the Desktop", isOn: $model.previewOverDesktop)
                    } label: {
                        Label("View Options", systemImage: "photo")
                    }
                    .help("Wallpaper, appearance, and the preview over the real desktop")

                    SettingsLink { Label("Settings", systemImage: "slider.horizontal.3") }
                        .help("Colors, tints, sizes and motion of the Droplets (⌘,)")
                }
            }
            .background {
                // Hidden buttons for the ⌘1–⌘4 style shortcuts.
                ForEach(OverlayStyle.allCases) { style in
                    Button(style.title) { model.style = style }
                        .keyboardShortcut(style.shortcutKey, modifiers: .command)
                        .hidden()
                }
            }
    }

    private var statePicker: some View {
        Picker("State", selection: Binding(get: { player.moment }, set: { player.jump(to: $0) })) {
            ForEach(Moment.Group.allCases) { group in
                Section(group.rawValue) { ForEach(group.moments) { Text($0.title).tag($0) } }
            }
        }
    }
}
