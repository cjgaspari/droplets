import AppKit
import SwiftUI
import Testing
@testable import Droplets

/// Every style shows every state, inside the smallest preview window, and its
/// buttons do their part.
@MainActor @Suite(.serialized) struct PreviewStyleTests {
    /// The stage of the smallest window, without its menu bar and margins.
    private static let room = CGSize(width: 1180, height: 760 - 52)

    private func overlay(_ style: OverlayStyle, _ player: RequestPlayer) -> AnyView {
        switch style {
        case .classic: AnyView(ClassicGlassOverlay(player: player))
        case .droplets: AnyView(InlineDroplets(player: player))
        case .rail: AnyView(RailOverlay(player: player))
        case .spotlight: AnyView(SpotlightOverlay(player: player))
        }
    }

    private func height(_ style: OverlayStyle) -> CGFloat {
        let margins: CGFloat = switch style {
        case .classic: 28
        case .droplets: 8
        case .rail: 28
        case .spotlight: 148
        }
        return Self.room.height - StageView.menuBarHeight - margins
    }

    @Test(arguments: OverlayStyle.allCases) func everyStateFitsTheStage(style: OverlayStyle) {
        for moment in Moment.allCases {
            let player = RequestPlayer()
            player.jump(to: moment)
            let host = NSHostingController(rootView: overlay(style, player))
            let size = host.sizeThatFits(in: CGSize(width: Self.room.width, height: height(style)))
            #expect(size.height <= height(style) + 0.5, "\(style) \(moment): \(size.height) of \(height(style))")
            #expect(size.width > 40 && size.height > 30, "\(style) \(moment) shows nothing")
        }
    }

    enum Outcome: Hashable { case step, microphoneOff, stopped, goesOn, idle, typing, onlyShown }

    @Test(arguments: OverlayStyle.allCases) func everyButtonDoesItsPart(style: OverlayStyle) {
        let isBare = style == .droplets
        // The Droplets have the microphone on the island only while it waits,
        // and close what is finished by themselves.
        #expect(outcomes(style, .idle).isSuperset(of: [.typing]))
        #expect(outcomes(style, .confirm) == (isBare ? [.step, .stopped, .goesOn] : [.step, .stopped, .goesOn, .microphoneOff]))
        #expect(outcomes(style, .permission).isSuperset(of: [.step, .stopped, .goesOn, .onlyShown]))
        #expect(outcomes(style, .paused).isSuperset(of: [.step, .stopped, .goesOn]))
        #expect(outcomes(style, .yesNo).isSuperset(of: [.step, .goesOn, .idle]))
        #expect(outcomes(style, .done).isSuperset(of: [.step, .idle]))
        #expect(outcomes(style, .undo).isSuperset(of: [.typing, .idle]))
        #expect(outcomes(style, .notice).contains(.idle))
    }

    /// What clicks all over a state lead to. After each that did something, the
    /// state is gone to again.
    private func outcomes(_ style: OverlayStyle, _ moment: Moment) -> Set<Outcome> {
        _ = NSApplication.shared
        let player = RequestPlayer()
        player.jump(to: moment)
        let view = NSHostingView(rootView: overlay(style, player))
        let window = OverlayPanel(content: view)
        // Ordered in far off any screen: SwiftUI hit-tests only then.
        window.setFrame(NSRect(origin: NSPoint(x: -20_000, y: -20_000), size: view.fittingSize), display: true)
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }
        RunLoop.main.run(until: Date().addingTimeInterval(0.15))
        var found: Set<Outcome> = []
        for y in stride(from: 6, to: view.frame.height, by: 16) {
            for x in stride(from: 6, to: view.frame.width, by: 18) {
                for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                    window.sendEvent(NSEvent.mouseEvent(
                        with: type, location: NSPoint(x: x, y: y), modifierFlags: [],
                        timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                        context: nil, eventNumber: 0, clickCount: 1, pressure: 1
                    )!)
                }
                guard let outcome = outcome(of: player, from: moment) else { continue }
                found.insert(outcome)
                player.jump(to: moment)
                RunLoop.main.run(until: Date().addingTimeInterval(0.01))
            }
        }
        return found
    }

    private func outcome(of player: RequestPlayer, from moment: Moment) -> Outcome? {
        if player.model.content.openStep != nil { return .step }
        switch player.moment {
        case .stopped: return .stopped
        case .shown: return .onlyShown
        case .typing: return .typing
        case .idle where moment != .idle: return .idle
        case .muted: return .microphoneOff
        default: return !player.snapshot.micEnabled ? .microphoneOff : player.isHeld ? nil : .goesOn
        }
    }
}
