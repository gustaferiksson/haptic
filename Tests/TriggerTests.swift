import AppKit
import Testing

@MainActor
struct TriggerTests {
    let center = NotificationCenter()
    let mouse = FakeBackend(.available("MX Master 4"))
    let player: Player
    let output: TriggerOutput

    init() {
        player = Player(version: "test", mouse: mouse, trackpad: FakeBackend(.unavailable("No trackpad")), devices: {
            Devices(mouseConnected: true, trackpads: [], lidClosed: true)
        })
        output = TriggerOutput(center: center, player: player, settle: .milliseconds(300)) { _ in true }
    }

    @Test func externalDisplaysNotifyAndBumpButTheBuiltInDoesNot() async throws {
        let (changes, source) = AsyncStream.makeStream(of: DisplayChange.self)
        let trigger = DisplayTrigger(changes: changes, externals: [], output: output)

        source.yield(DisplayChange(display: 1, added: true, builtIn: true))
        source.yield(DisplayChange(display: 2, added: true, builtIn: false))
        try await Task.sleep(for: .milliseconds(200))
        source.yield(DisplayChange(display: 1, added: false, builtIn: true))
        source.yield(DisplayChange(display: 2, added: false, builtIn: false))
        try await Task.sleep(for: .milliseconds(200))

        #expect(await mouse.played == [.notify, .bump])
        withExtendedLifetime(trigger) {}
    }

    @Test func aDockAddingTwoDisplaysNotifiesOnce() async throws {
        let (changes, source) = AsyncStream.makeStream(of: DisplayChange.self)
        let trigger = DisplayTrigger(changes: changes, externals: [], output: output)

        source.yield(DisplayChange(display: 2, added: true, builtIn: false))
        source.yield(DisplayChange(display: 3, added: true, builtIn: false))
        try await Task.sleep(for: .milliseconds(300))

        #expect(await mouse.played == [.notify])
        withExtendedLifetime(trigger) {}
    }

    @Test func displaysDroppingAroundSleepAreQuiet() async throws {
        let (changes, source) = AsyncStream.makeStream(of: DisplayChange.self)
        let trigger = DisplayTrigger(changes: changes, externals: [5], output: output)

        center.post(name: NSWorkspace.screensDidSleepNotification, object: nil)
        source.yield(DisplayChange(display: 5, added: false, builtIn: false))
        try await Task.sleep(for: .milliseconds(50))
        center.post(name: NSWorkspace.screensDidWakeNotification, object: nil)
        source.yield(DisplayChange(display: 5, added: true, builtIn: false))
        try await Task.sleep(for: .milliseconds(400))
        source.yield(DisplayChange(display: 5, added: false, builtIn: false))
        try await Task.sleep(for: .milliseconds(200))

        #expect(await mouse.played == [.bump])
        withExtendedLifetime(trigger) {}
    }

    @Test func chargerTapsOnConnectAndBumpsOnDisconnect() async throws {
        let (states, source) = AsyncStream.makeStream(of: PowerState.self)
        let trigger = PowerTrigger(states: states, initial: PowerState(onCharger: false, batteryWarningLevel: 1), output: output)

        source.yield(PowerState(onCharger: true, batteryWarningLevel: 1))
        source.yield(PowerState(onCharger: true, batteryWarningLevel: 1))
        try await Task.sleep(for: .milliseconds(200))
        source.yield(PowerState(onCharger: false, batteryWarningLevel: 1))
        try await Task.sleep(for: .milliseconds(200))

        #expect(await mouse.played == [.tap, .bump])
        withExtendedLifetime(trigger) {}
    }

    @Test func lowBatteryWarnsOnceOnEnteringTheWarningLevel() async throws {
        let (states, source) = AsyncStream.makeStream(of: PowerState.self)
        let trigger = PowerTrigger(states: states, initial: PowerState(onCharger: false, batteryWarningLevel: 1), output: output)

        source.yield(PowerState(onCharger: false, batteryWarningLevel: 2))
        source.yield(PowerState(onCharger: false, batteryWarningLevel: 2))
        try await Task.sleep(for: .milliseconds(200))

        #expect(await mouse.played == [.warning])
        withExtendedLifetime(trigger) {}
    }

    @Test func calendarPlaysAttentionWhenAnEventStarts() async throws {
        let start = Date.now.addingTimeInterval(0.3)
        let trigger = CalendarTrigger(nextStart: { $0 < start ? start : nil }, replanOn: [], output: output)

        try await Task.sleep(for: .milliseconds(150))
        let early = await mouse.played
        try await Task.sleep(for: .milliseconds(400))

        #expect(early.isEmpty)
        #expect(await mouse.played == [.attention])
        withExtendedLifetime(trigger) {}
    }

    @Test func calendarReplansWhenEventsChange() async throws {
        let events = Events()
        let trigger = CalendarTrigger(nextStart: { date in events.starts.first { $0 > date } }, replanOn: [(center, .EKEventStoreChangedForTests)], output: output)

        events.starts = [Date.now.addingTimeInterval(0.2)]
        center.post(name: .EKEventStoreChangedForTests, object: nil)
        try await Task.sleep(for: .milliseconds(400))

        #expect(await mouse.played == [.attention])
        withExtendedLifetime(trigger) {}
    }

    @Test func calendarTurnedOffPlansNothing() async throws {
        let off = TriggerOutput(center: center, player: player) { $0 != .calendar }
        let start = Date.now.addingTimeInterval(0.1)
        let trigger = CalendarTrigger(nextStart: { $0 < start ? start : nil }, replanOn: [], output: off)

        try await Task.sleep(for: .milliseconds(300))

        #expect(await mouse.played.isEmpty)
        withExtendedLifetime(trigger) {}
    }

    @Test func ejectingADiskBumpsButSystemVolumesDoNot() async throws {
        let trigger = DiskTrigger(center: center, output: output)

        for path in ["/System/Volumes/Data", "/Volumes/.timemachine/snapshot", "/Volumes/Backup"] {
            center.post(name: NSWorkspace.didUnmountNotification, object: nil, userInfo: [NSWorkspace.volumeURLUserInfoKey: URL(filePath: path)])
        }
        try await Task.sleep(for: .milliseconds(200))

        #expect(await mouse.played == [.bump])
        withExtendedLifetime(trigger) {}
    }
}

@MainActor
private final class Events {
    var starts: [Date] = []
}

private extension Notification.Name {
    static let EKEventStoreChangedForTests = Notification.Name("EKEventStoreChangedForTests")
}
