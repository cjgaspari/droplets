import AppKit
import Observation
import SwiftUI

// ---------------------------------------------------------------------------
// One app with two sides:
//
// - The preview window: every overlay style on a pretend desktop.
// - Live Droplets: the real overlay on the real desktop, with a pretend agent.
//
// Settings changes the Droplets in both.
// ---------------------------------------------------------------------------

@Observable
final class AppModel {
    static let shared = AppModel()

    let preview = PreviewModel()
    let live = LiveDroplets()

    var idle: IdleIsland {
        didSet {
            UserDefaults.standard.set(idle.rawValue, forKey: "droplets.idle")
            for player in players { player.idle = idle }
        }
    }
    /// Not saved: "never ask" should not come as a surprise next time.
    var policy = ActingPolicy.ask {
        didSet { for player in players { player.policy = policy } }
    }
    var cursor: CursorLook {
        didSet {
            cursor.save()
            for player in players { player.cursorChanged(cursor) }
        }
    }

    private var players: [RequestPlayer] { [preview.player, live.player] }

    init() {
        idle = UserDefaults.standard.string(forKey: "droplets.idle").flatMap(IdleIsland.init) ?? .small
        cursor = CursorLook.load()
        for player in players {
            player.idle = idle
            player.cursorChanged(cursor)
        }
    }
}

/// Closing the preview leaves the drop in the menu bar and the live overlay.
private final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Before the window is there: a state that came while SwiftUI was drawing
    /// it for the first time did not show.
    func applicationWillFinishLaunching(_ notification: Notification) {
        AppModel.shared.applyLaunchArguments()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApplication.shared.activate()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}

@main
struct DropletsApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    private let app = AppModel.shared

    init() {
        // Started with `swift run`, the process is not a bundled app: make it a
        // regular one so the window and menu show up in front.
        NSApplication.shared.setActivationPolicy(.regular)
    }

    var body: some Scene {
        Window("\(Product.name) Preview", id: "preview") {
            PreviewWindow(app: app, model: app.preview)
                .frame(minWidth: 1180, minHeight: 760)
        }
        .windowToolbarStyle(.unified(showsTitle: false))
        .defaultSize(width: 1280, height: 820)
        .restorationBehavior(.disabled)
        .defaultLaunchBehavior(CommandLine.arguments.contains { ["--live", "--over-desktop"].contains($0) } ? .suppressed : .presented)
        .commands { RequestCommands(app: app) }

        Settings { SettingsView(app: app) }

        MenuBarExtra(Product.name, systemImage: "drop.fill") { MenuBarContent(app: app) }
    }
}

extension AppModel {
    /// For pictures and scripts: `--style droplets --state confirm --step 1`,
    /// `--wallpaper night`, `--appearance dark`, `--demo`, and `--live` for the
    /// overlay on the desktop, which then takes the state and the demo.
    /// `--over-desktop` lays any `--style` over the real desktop, beside the
    /// practice window and without the preview window.
    /// `--settings` opens Settings too, and `--tour` goes through every state.
    fileprivate func applyLaunchArguments() {
        let arguments = CommandLine.arguments
        func value<Value: RawRepresentable<String>>(_ name: String) -> Value? {
            guard let index = arguments.firstIndex(of: name), index + 1 < arguments.count else { return nil }
            return Value(rawValue: arguments[index + 1])
        }
        let model = preview
        if let wallpaper: Wallpaper = value("--wallpaper") { model.wallpaper = wallpaper }
        if let appearance: AppearanceChoice = value("--appearance") { model.appearance = appearance }
        if let style: OverlayStyle = value("--style") { model.style = style }
        let step = arguments.firstIndex(of: "--step").flatMap { $0 + 1 < arguments.count ? Int(arguments[$0 + 1]) : nil }
        let isLive = arguments.contains("--live")
        if isLive {
            live.turnOn()
        }
        let player = isLive ? live.player : model.player
        if arguments.contains("--over-desktop") {
            live.showPractice(of: player)
            model.previewOverDesktop = true
        }
        if let moment: Moment = value("--state") { player.jump(to: moment) }
        if let step { player.openStep(step) }
        if arguments.contains("--demo") { player.playDemo() }
        if arguments.contains("--tour") { tour(player) }
    }
}

extension AppModel {
    /// Every state for three seconds, its name printed as it comes: for
    /// pictures of all of them.
    fileprivate func tour(_ player: RequestPlayer) {
        setvbuf(stdout, nil, _IOLBF, 0)
        Task {
            for moment in Moment.allCases {
                player.jump(to: moment)
                print(moment.rawValue)
                try? await Task.sleep(for: .seconds(3))
            }
            NSApplication.shared.terminate(nil)
        }
    }
}

/// The drop in the menu bar, for the live overlay.
private struct MenuBarContent: View {
    var app: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button(app.live.isOn ? "Hide Live Droplets" : "Show Live Droplets") { app.live.toggle() }
        Divider()
        LiveRequestButtons(app: app)
        Divider()
        Button("Open Preview") {
            openWindow(id: "preview")
            NSApplication.shared.activate()
        }
        SettingsLink { Text("Settings…") }
        Divider()
        Button("Quit \(Product.name)") { NSApplication.shared.terminate(nil) }
    }
}

private struct RequestCommands: Commands {
    var app: AppModel

    var body: some Commands {
        CommandMenu("Live") {
            Button(app.live.isOn ? "Hide Live Droplets" : "Show Live Droplets") { app.live.toggle() }
                .keyboardShortcut("l", modifiers: .command)
            Divider()
            LiveRequestButtons(app: app)
        }
    }
}

/// Everything a person can try on the live overlay. Each turns it on first.
private struct LiveRequestButtons: View {
    var app: AppModel
    private var player: RequestPlayer { app.live.player }

    var body: some View {
        Button("Type a Request (⌃Space)") { live { $0.beginTyping() } }
        Menu("Try a Request") {
            ForEach(Story.examples, id: \.self) { request in
                Button(request) { live { $0.ask(request) } }
            }
        }
        Button("Say a Request") { live { $0.ask(Story.organizeRequest, spoken: true) } }
        Button(player.isPlayingDemo ? "Stop Demo" : "Play Demo") { live { $0.toggleDemo() } }
        Menu("Go to State") {
            ForEach(Moment.Group.allCases) { group in
                Section(group.rawValue) {
                    ForEach(group.moments) { moment in Button(moment.title) { live { $0.jump(to: moment) } } }
                }
            }
        }
        Divider()
        Button("Take Over the Mouse") { player.takeOver() }.disabled(!player.isActing)
        Button("Show Practice Window") { app.live.showPractice() }.disabled(!app.live.isOn)
        Button("Reset Island Position") { player.resetPosition() }.disabled(!app.live.isOn)
    }

    private func live(_ action: (RequestPlayer) -> Void) {
        app.live.turnOn()
        action(player)
    }
}
