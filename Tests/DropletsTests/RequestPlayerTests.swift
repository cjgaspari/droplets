import SwiftUI
import Testing
@testable import Droplets

/// The pretend backend: every moment can be gone to, and every answer leads on.
@Suite(.serialized) struct RequestPlayerTests {
    private func wait(_ done: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(15)
        while !done(), .now < deadline { try await Task.sleep(for: .milliseconds(30)) }
        #expect(done())
    }

    @Test(arguments: Moment.allCases) func everyMomentShowsAndStays(moment: Moment) async throws {
        let player = RequestPlayer()
        player.jump(to: moment)
        #expect(player.moment == moment)
        let shown = player.model.content
        switch moment.group {
        case .waiting: #expect(shown.steps.isEmpty && shown.prompt == nil)
        case .working: #expect(shown.trailing == .stop && !shown.steps.isEmpty)
        case .asking: #expect(shown.prompt != nil || shown.message != nil)
        case .ending: #expect(shown.trailing != .stop)
        }
        try await Task.sleep(for: .milliseconds(200))
        #expect(player.model.content == shown)
    }

    @Test func theMomentsDiffer() {
        let player = RequestPlayer()
        let shown = Moment.allCases.map { moment in
            player.jump(to: moment)
            return player.model.content
        }
        for (index, content) in shown.enumerated() { #expect(!shown.dropFirst(index + 1).contains(content)) }
    }

    @Test func aRequestRunsFromTheQuestionToUndo() async throws {
        let player = RequestPlayer()
        player.jump(to: .permission)
        player.actions.permit(.once)
        try await wait { player.moment == .confirm }
        #expect(player.desk.folderName == "Finance" && !player.desk.areReceiptsMoved)
        player.actions.confirm()
        try await wait { player.moment == .done }
        #expect(player.desk.areReceiptsMoved)
        try await wait { player.model.content.trailing == .undo(label: "Undo Move (⌘Z)") }
        player.actions.undo()
        #expect(!player.desk.areReceiptsMoved)
        try await wait { player.model.content.trailing == nil && player.model.content.steps.isEmpty }
    }

    @Test func stoppingPausingAndOnlyShowing() async throws {
        let player = RequestPlayer()
        player.jump(to: .permission)
        player.actions.permit(.showOnly)
        #expect(player.moment == .shown && player.desk.folderName == nil)
        player.jump(to: .confirm)
        player.actions.cancel()
        try await wait { player.model.content.island.glyph == .stopped }
        #expect(!player.desk.areReceiptsMoved)
        player.jump(to: .paused)
        #expect(player.model.content.showsResume)
        player.actions.resume()
        try await wait { player.moment == .confirm }
    }

    @Test func thePolicyDecidesWhatIsAsked() async throws {
        let player = RequestPlayer()
        player.policy = .neverAsk
        player.ask(Story.organizeRequest)
        try await wait { player.moment == .done }
        player.policy = .showOnly
        player.ask(Story.organizeRequest)
        try await wait { player.moment == .shown }
        #expect(player.desk.folderName == nil)
    }

    @Test func aTypedRequestGetsAStoryThatFits() {
        func last(_ request: String) -> Moment? { Story.beats(for: request).last { $0.moment != nil }?.moment }
        #expect(last(Story.organizeRequest) == .done)
        #expect(last(Story.askRequest) == .answer)
        #expect(Story.beats(for: Story.unclearRequest).contains { $0.moment == .yesNo })
        #expect(last("Book me a flight") == .declined)
    }

    /// Someone's colors must survive an update that adds a setting.
    @Test func aThemeSavedBeforeASettingExistedIsKept() throws {
        let defaults = UserDefaults(suiteName: "droplets.test.\(UUID().uuidString)")!
        defaults.set(Data(#"{"gap":9,"accent":{"red":0.1,"green":0.2,"blue":0.3}}"#.utf8), forKey: "droplets.theme")
        let theme = ThemeStore(defaults: defaults).theme
        #expect(theme.gap == 9 && theme.accent == ThemeColor(red: 0.1, green: 0.2, blue: 0.3))
        #expect(theme.hasVerboseSteps && theme.islandHeight == 46)
    }

    @Test func theThemeIsKeptAndPresetsLeaveSizesAlone() {
        let defaults = UserDefaults(suiteName: "droplets.test.\(UUID().uuidString)")!
        let store = ThemeStore(defaults: defaults)
        var told = 0
        store.changed.append { told += 1 }
        store.theme.gap = 9
        store.theme.use(.candy)
        #expect(told == 2)
        #expect(ThemeStore(defaults: defaults).theme == store.theme)
        #expect(store.theme.gap == 9 && store.theme.matches(.candy) && !store.theme.matches(.original))
        store.theme.use(.original)
        #expect(store.theme.accent == nil)
    }
}
