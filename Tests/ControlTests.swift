import Foundation
import HapticCore
import Testing

final class ControlTests {
    let directory: String
    let mouse: FakeBackend
    let trackpad: FakeBackend
    let player: Player
    let server: ControlServer

    init(mouse mouseState: Availability = .available("MX Master 4"), trackpad trackpadState: Availability = .unavailable("Lid closed")) throws {
        directory = try makeSupportDirectory()
        mouse = FakeBackend(.mouse, mouseState)
        trackpad = FakeBackend(.trackpad, trackpadState)
        player = Player(version: "test", backends: [mouse, trackpad])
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

    @Test func fallsBackToTheTrackpadWhenTheMouseIsUnavailable() async throws {
        let test = try ControlTests(mouse: .unavailable("Bridge down"), trackpad: .available("Built-in Trackpad"))

        let result = try await runCLI(["play", "success"], supportDirectory: test.directory)

        #expect(result.code == 0)
        await waitUntil { await test.trackpad.played == [.success] }
        #expect(await test.trackpad.played == [.success])
    }

    @Test func explicitDeviceNeverFallsBack() async throws {
        let result = try await runCLI(["play", "click", "--device", "trackpad"], supportDirectory: directory)

        #expect(result.code == 1)
        #expect(result.err == "Lid closed\n")
        try await Task.sleep(for: .milliseconds(200))
        #expect(await mouse.played.isEmpty)
    }

    @Test func noDeviceExitsOneWithTheReason() async throws {
        let test = try ControlTests(mouse: .unavailable("The Logi Options+ bridge isn't running."))

        let result = try await runCLI(["play", "notify"], supportDirectory: test.directory)

        #expect(result.code == 1)
        #expect(result.err == "The Logi Options+ bridge isn't running.\n")
    }

    @Test func quietHidesFailuresAndExitsZero() async throws {
        let test = try ControlTests(mouse: .unavailable("Bridge down"))

        let result = try await runCLI(["play", "notify", "--quiet"], supportDirectory: test.directory)

        #expect(result.code == 0)
        #expect(result.out.isEmpty)
        #expect(result.err.isEmpty)
    }

    @Test func pausedPlaysNothingAndExitsZero() async throws {
        await player.setPaused(true)

        let result = try await runCLI(["play", "attention"], supportDirectory: directory)

        #expect(result.code == 0)
        #expect(result.err == "Haptic is paused.\n")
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
            DeviceStatus(kind: .trackpad, available: false, detail: "Lid closed"),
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
