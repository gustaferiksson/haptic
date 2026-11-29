import Foundation
import HapticCore

final class BundleToken {}

let cliURL = Bundle(for: BundleToken.self).bundleURL.deletingLastPathComponent().appending(path: "haptic")

func makeSupportDirectory() throws -> String {
    let path = FileManager.default.temporaryDirectory.appending(path: "h-\(UUID().uuidString.prefix(8))").path
    try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
    return path
}

struct CLIResult {
    let code: Int32
    let out: String
    let err: String
}

func runCLI(_ arguments: [String], supportDirectory: String, executable: URL = cliURL) async throws -> CLIResult {
    let process = Process()
    process.executableURL = executable
    process.arguments = arguments
    process.environment = ["HAPTIC_SUPPORT_DIR": supportDirectory]
    let out = Pipe()
    let err = Pipe()
    process.standardOutput = out
    process.standardError = err

    return try await withCheckedThrowingContinuation { continuation in
        process.terminationHandler = { finished in
            continuation.resume(returning: CLIResult(
                code: finished.terminationStatus,
                out: String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self),
                err: String(decoding: err.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            ))
        }
        do {
            try process.run()
        } catch {
            continuation.resume(throwing: error)
        }
    }
}

func waitUntil(_ condition: () async -> Bool) async {
    for _ in 0..<200 {
        if await condition() { return }
        try? await Task.sleep(for: .milliseconds(10))
    }
}

actor FakeBackend: HapticBackend {
    private let state: Availability
    private nonisolated let length: Duration
    private(set) var played: [Haptic] = []
    private(set) var trackpads: [[UInt64]] = []

    init(_ state: Availability, duration: Duration = .milliseconds(100)) {
        self.state = state
        length = duration
    }

    func availability() -> Availability {
        state
    }

    nonisolated func duration(of haptic: Haptic) -> Duration {
        length
    }

    func play(_ haptic: Haptic, on trackpads: [UInt64]) {
        played.append(haptic)
        self.trackpads.append(trackpads)
    }
}

final class FakeBridge: @unchecked Sendable {
    private let lock = NSLock()
    private let source: any DispatchSourceRead
    private var received: [String] = []
    private var clients: [Int32] = []

    var lines: [String] { lock.withLock { received } }

    init(path: String, version: String = "0.1.0") throws {
        let listener = try listenUnixSocket(path: path)
        source = DispatchSource.makeReadSource(fileDescriptor: listener, queue: .global())
        source.setCancelHandler { close(listener) }
        source.setEventHandler { [unowned self] in acceptClient(on: listener, version: version) }
        source.resume()
    }

    func stop() {
        source.cancel()
        lock.withLock { clients.forEach { shutdown($0, SHUT_RDWR) } }
    }

    private func acceptClient(on listener: Int32, version: String) {
        let client = accept(listener, nil, nil)
        guard client >= 0 else { return }
        lock.withLock { clients.append(client) }
        Thread.detachNewThread { self.serve(client, version: version) }
    }

    private func serve(_ client: Int32, version: String) {
        defer { close(client) }
        while let line = readSocketLine(client) {
            lock.withLock { received.append(line) }
            writeSocketLine(client, line == "hello" ? "ok HapticBridge \(version)" : "ok")
        }
    }
}
