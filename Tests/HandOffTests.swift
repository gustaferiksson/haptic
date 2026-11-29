import Foundation
import HapticCore
import Testing

struct HandOffTests {
    @Test func approvalNeededFailsFastWithoutOpeningAnything() async throws {
        let contents = URL(filePath: try makeSupportDirectory()).appending(path: "Haptic.app/Contents")
        let cli = contents.appending(path: "Helpers/haptic")
        let app = contents.appending(path: "MacOS/Haptic")
        let launches = contents.appending(path: "launches")
        try FileManager.default.createDirectory(at: cli.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: app.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: cliURL, to: cli)
        try "#!/bin/sh\necho \"$@\" >> '\(launches.path)'\nexit \(needsApprovalExitCode)\n".write(to: app, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: app.path)
        let directory = try makeSupportDirectory()
        let started = ContinuousClock.now

        let loud = try await runCLI(["play", "attention"], supportDirectory: directory, executable: cli)
        let quiet = try await runCLI(["play", "attention", "--quiet"], supportDirectory: directory, executable: cli)

        #expect(loud.code == 1)
        #expect(loud.err == "Haptic isn't allowed to run in the background. Open Haptic to allow it in System Settings.\n")
        #expect(quiet.code == 0)
        #expect(quiet.out.isEmpty)
        #expect(quiet.err.isEmpty)
        #expect(try String(contentsOf: launches, encoding: .utf8) == "\(startAgentArgument)\n\(startAgentArgument)\n")
        #expect(ContinuousClock.now - started < .seconds(2))
    }
}
