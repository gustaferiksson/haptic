import Foundation
import HapticCore
import Testing

struct BridgeTests {
    let path: String

    init() throws {
        path = try makeSupportDirectory() + "/bridge.sock"
    }

    @Test func greetsThenSendsTheWaveform() async throws {
        let bridge = try FakeBridge(path: path, version: "0.1.0")
        defer { bridge.stop() }
        let mouse = MouseBackend(socketPath: path)

        let availability = await mouse.availability()
        await mouse.play(.attention, on: [])

        #expect(availability == .available("MX Master 4 via HapticBridge 0.1.0"))
        #expect(bridge.lines == ["hello", "knock"])
    }

    @Test func reportsTheVersionTheBridgeAnswers() async throws {
        let bridge = try FakeBridge(path: path, version: "0.0.9")
        defer { bridge.stop() }

        #expect(await MouseBackend(socketPath: path).availability() == .available("MX Master 4 via HapticBridge 0.0.9"))
    }

    @Test func unavailableWithoutABridge() async {
        #expect(await MouseBackend(socketPath: path).availability() == .unavailable("The Logi Options+ bridge isn't running."))
    }

    @Test func reconnectsAfterTheBridgeRestarts() async throws {
        let first = try FakeBridge(path: path)
        let mouse = MouseBackend(socketPath: path)
        _ = await mouse.availability()
        await mouse.play(.success, on: [])
        first.stop()

        let second = try FakeBridge(path: path)
        defer { second.stop() }
        let availability = await mouse.availability()
        await mouse.play(.failure, on: [])

        #expect(first.lines == ["hello", "completed"])
        #expect(availability == .available("MX Master 4 via HapticBridge 0.1.0"))
        #expect(second.lines == ["hello", "angry_alert"])
    }

    @Test func cliReachesTheBridgeThroughTheApp() async throws {
        let directory = try makeSupportDirectory()
        let bridge = try FakeBridge(path: directory + "/bridge.sock")
        defer { bridge.stop() }
        let player = Player(
            version: "test",
            mouse: MouseBackend(socketPath: directory + "/bridge.sock"),
            trackpad: FakeBackend(.unavailable("No trackpad")),
            devices: { Devices(mouseConnected: true, trackpads: [], lidClosed: false) }
        )
        let server = ControlServer(listener: try listenUnixSocket(path: directory + "/haptic.sock"), player: player)
        defer { server.stop() }

        let result = try await runCLI(["play", "attention"], supportDirectory: directory)

        #expect(result.code == 0)
        await waitUntil { bridge.lines.count == 2 }
        #expect(bridge.lines == ["hello", "knock"])
    }
}
