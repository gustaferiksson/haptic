import AppKit
import Testing

@MainActor
struct SpaceTriggerTests {
    let center = NotificationCenter()
    let mouse = FakeBackend(.available("MX Master 4"))
    let player: Player

    init() {
        player = Player(version: "test", mouse: mouse, trackpad: FakeBackend(.unavailable("No trackpad")), devices: {
            Devices(mouseConnected: true, trackpads: [], lidClosed: true)
        })
    }

    @Test func switchingSpacesTaps() async throws {
        let trigger = SpaceTrigger(center: center, player: player, settle: .zero) { true }

        center.post(name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        try await Task.sleep(for: .milliseconds(200))

        #expect(await mouse.played == [.tap])
        withExtendedLifetime(trigger) {}
    }

    @Test func displaysChangingTogetherTapOnce() async throws {
        let trigger = SpaceTrigger(center: center, player: player, settle: .zero) { true }

        for _ in 0..<3 {
            center.post(name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        }
        try await Task.sleep(for: .milliseconds(300))

        #expect(await mouse.played == [.tap])
        withExtendedLifetime(trigger) {}
    }

    @Test func quickSwitchesEachTap() async throws {
        let trigger = SpaceTrigger(center: center, player: player, settle: .zero) { true }

        for _ in 0..<3 {
            center.post(name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
            try await Task.sleep(for: .milliseconds(120))
        }
        try await Task.sleep(for: .milliseconds(100))

        #expect(await mouse.played == [.tap, .tap, .tap])
        withExtendedLifetime(trigger) {}
    }

    @Test func launchAndWakeAreQuiet() async throws {
        let trigger = SpaceTrigger(center: center, player: player, settle: .milliseconds(300)) { true }

        center.post(name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        try await Task.sleep(for: .milliseconds(400))
        center.post(name: NSWorkspace.didWakeNotification, object: nil)
        center.post(name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        try await Task.sleep(for: .milliseconds(400))
        center.post(name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        try await Task.sleep(for: .milliseconds(200))

        #expect(await mouse.played == [.tap])
        withExtendedLifetime(trigger) {}
    }

    @Test func pauseAndTheToggleSilenceIt() async throws {
        let off = SpaceTrigger(center: center, player: player, settle: .zero) { false }
        center.post(name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        try await Task.sleep(for: .milliseconds(200))
        withExtendedLifetime(off) {}

        await player.setPaused(true)
        let other = NotificationCenter()
        let paused = SpaceTrigger(center: other, player: player, settle: .zero) { true }
        other.post(name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        try await Task.sleep(for: .milliseconds(200))

        #expect(await mouse.played.isEmpty)
        withExtendedLifetime(paused) {}
    }
}
