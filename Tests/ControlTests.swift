import Foundation
import HapticCore
import Testing

let builtIn = Trackpad(id: 1, builtIn: true)
let magic = Trackpad(id: 2, builtIn: false)

final class ControlTests {
    let directory: String
    let mouse: FakeBackend
    let trackpad: FakeBackend
    let player: Player
    let server: ControlServer

    init(
        devices: Devices = Devices(mouseConnected: true, trackpads: [builtIn], lidClosed: true),
        mouse mouseState: Availability = .available("MX Master 4"),
        duration: Duration = .milliseconds(100),
        off: Set<DeviceKind> = []
    ) throws {
        directory = try makeSupportDirectory()
        mouse = FakeBackend(mouseState, duration: duration)
        trackpad = FakeBackend(.available("MultitouchSupport"), duration: duration)
        player = Player(version: "test", mouse: mouse, trackpad: trackpad, devices: { devices }, isOn: { !off.contains($0) })
        server = ControlServer(listener: try listenUnixSocket(path: directory + "/haptic.sock"), player: player)
    }

    deinit {
        server.stop()
    }

    @Test func playsOnTheMouseByDefault() async throws {
        let result = try await runCLI(["play", "attention"], supportDirectory: directory)

        #expect(result.code == 0)
        await waitUntil { await mouse.played == [.attention] }
        #expect(await mouse.played == [.attention])
        #expect(await trackpad.played.isEmpty)
    }

    @Test func fallsBackToTheTrackpadWithoutAMouse() async throws {
        let test = try ControlTests(devices: Devices(mouseConnected: false, trackpads: [builtIn], lidClosed: false))

        let result = try await runCLI(["play", "success"], supportDirectory: test.directory)

        #expect(result.code == 0)
        await waitUntil { await test.trackpad.played == [.success] }
        #expect(await test.trackpad.trackpads == [[builtIn.id]])
        #expect(await test.mouse.played.isEmpty)
    }

    @Test func lidClosedPlaysOnlyOnTheMagicTrackpad() async throws {
        let test = try ControlTests(devices: Devices(mouseConnected: false, trackpads: [builtIn, magic], lidClosed: true))

        let result = try await runCLI(["play", "notify"], supportDirectory: test.directory)

        #expect(result.code == 0)
        await waitUntil { await test.trackpad.played == [.notify] }
        #expect(await test.trackpad.trackpads == [[magic.id]])
    }

    @Test func lidOpenPlaysOnEveryTrackpad() async throws {
        let test = try ControlTests(devices: Devices(mouseConnected: false, trackpads: [builtIn, magic], lidClosed: false))

        let result = try await runCLI(["play", "notify"], supportDirectory: test.directory)

        #expect(result.code == 0)
        await waitUntil { await test.trackpad.played == [.notify] }
        #expect(await test.trackpad.trackpads == [[builtIn.id, magic.id]])
    }

    @Test func explicitTrackpadWinsOverTheMouse() async throws {
        let test = try ControlTests(devices: Devices(mouseConnected: true, trackpads: [builtIn], lidClosed: false))

        let result = try await runCLI(["play", "click", "--device", "trackpad"], supportDirectory: test.directory)

        #expect(result.code == 0)
        await waitUntil { await test.trackpad.played == [.click] }
        #expect(await test.trackpad.played == [.click])
        #expect(await test.mouse.played.isEmpty)
    }

    @Test func explicitDeviceNeverFallsBack() async throws {
        let result = try await runCLI(["play", "click", "--device", "trackpad"], supportDirectory: directory)

        #expect(result.code == 1)
        #expect(result.err == "The built-in trackpad is unavailable while the lid is closed.\n")
        try await Task.sleep(for: .milliseconds(200))
        #expect(await mouse.played.isEmpty)
    }

    @Test func explicitMouseNeedsTheMouseConnected() async throws {
        let test = try ControlTests(devices: Devices(mouseConnected: false, trackpads: [builtIn], lidClosed: false))

        let result = try await runCLI(["play", "click", "--device", "mouse"], supportDirectory: test.directory)

        #expect(result.code == 1)
        #expect(result.err == "MX Master 4 isn't connected.\n")
        try await Task.sleep(for: .milliseconds(200))
        #expect(await test.trackpad.played.isEmpty)
    }

    @Test func noDeviceExitsOneWithTheReason() async throws {
        let test = try ControlTests(mouse: .unavailable("The Logi Options+ bridge isn't running."))

        let result = try await runCLI(["play", "notify"], supportDirectory: test.directory)

        #expect(result.code == 1)
        #expect(result.err == "The Logi Options+ bridge isn't running.\n")
    }

    @Test func aDeviceTurnedOffIsSkippedAndRefusedByName() async throws {
        let test = try ControlTests(devices: Devices(mouseConnected: true, trackpads: [builtIn], lidClosed: false), off: [.mouse])

        let named = try await runCLI(["play", "click", "--device", "mouse"], supportDirectory: test.directory)
        let automatic = try await runCLI(["play", "success"], supportDirectory: test.directory)

        #expect(named.code == 1)
        #expect(named.err == "The mouse is turned off in Haptic Settings.\n")
        #expect(automatic.code == 0)
        await waitUntil { await test.trackpad.played == [.success] }
        #expect(await test.trackpad.played == [.success])
        #expect(await test.mouse.played.isEmpty)
    }

    @Test func burstPlaysTheFirstAndTheLatest() async throws {
        let test = try ControlTests(duration: .seconds(1))
        let names = Haptic.allCases.filter { $0 != .celebrate }
        let directory = test.directory

        let burst = try await withThrowingTaskGroup(of: Int32.self) { group in
            for index in 0..<19 {
                group.addTask { try await runCLI(["play", names[index % names.count].rawValue], supportDirectory: directory).code }
            }
            return try await group.reduce(into: []) { $0.append($1) }
        }
        let latest = try await runCLI(["play", "celebrate"], supportDirectory: test.directory)
        try await Task.sleep(for: .milliseconds(1500))

        #expect(burst == Array(repeating: 0, count: 19))
        #expect(latest.code == 0)
        #expect(await test.mouse.played.count == 2)
        #expect(await test.mouse.played.last == .celebrate)
    }

    @Test func sameHapticWithinHalfASecondPlaysOnce() async throws {
        _ = try await runCLI(["play", "click"], supportDirectory: directory)
        _ = try await runCLI(["play", "click"], supportDirectory: directory)
        try await Task.sleep(for: .milliseconds(300))

        #expect(await mouse.played == [.click])
    }

    @Test func quietHidesFailuresAndExitsZero() async throws {
        let test = try ControlTests(mouse: .unavailable("Bridge down"))

        let result = try await runCLI(["play", "notify", "--quiet"], supportDirectory: test.directory)

        #expect(result.code == 0)
        #expect(result.out.isEmpty)
        #expect(result.err.isEmpty)
    }

    @Test func resumingTapsOnceAndPausingIsSilent() async throws {
        await player.setPaused(true)
        await player.setPaused(false)
        await player.setPaused(false)
        try await Task.sleep(for: .milliseconds(200))

        #expect(await mouse.played == [.tap])
    }

    @Test func pausedPlaysNothingAndExitsZero() async throws {
        await player.setPaused(true)

        let result = try await runCLI(["play", "attention"], supportDirectory: directory)

        #expect(result.code == 0)
        #expect(result.err == "Haptic is turned off.\n")
        try await Task.sleep(for: .milliseconds(200))
        #expect(await mouse.played.isEmpty)
    }

    @Test func unknownNameIsAUsageErrorCheckedInTheCLI() async throws {
        let result = try await runCLI(["play", "buzz"], supportDirectory: directory)

        #expect(result.code == 64)
        #expect(result.err.contains("unknown haptic 'buzz'"))
        try await Task.sleep(for: .milliseconds(200))
        #expect(await mouse.played.isEmpty)
    }

    @Test func statusReportsTargetAndDevices() async throws {
        let result = try await runCLI(["status", "--json"], supportDirectory: directory)

        #expect(result.code == 0)
        let status = try JSONDecoder().decode(Status.self, from: Data(result.out.utf8))
        #expect(status == Status(version: "test", paused: false, target: .mouse, devices: [
            DeviceStatus(kind: .mouse, available: true, detail: "MX Master 4"),
            DeviceStatus(kind: .trackpad, available: false, detail: "The built-in trackpad is unavailable while the lid is closed."),
        ]))
    }

    @Test func unreachableAppExitsOne() async throws {
        let empty = try makeSupportDirectory()

        let result = try await runCLI(["play", "tap"], supportDirectory: empty)

        #expect(result.code == 1)
        #expect(result.err == "Haptic isn't running. Open Haptic once to set it up.\n")
    }

    @Test func listPrintsEveryName() async throws {
        let result = try await runCLI(["list"], supportDirectory: directory)

        #expect(result.code == 0)
        #expect(result.out.split(separator: "\n").map { String($0.split(separator: " ")[0]) } == Haptic.allCases.map(\.rawValue))
    }
}
