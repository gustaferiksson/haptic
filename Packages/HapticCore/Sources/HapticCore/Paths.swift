import Foundation

public var supportDirectory: String {
    ProcessInfo.processInfo.environment["HAPTIC_SUPPORT_DIR"] ?? NSHomeDirectory() + "/Library/Application Support/Haptic"
}

public var controlSocketPath: String { supportDirectory + "/haptic.sock" }

public var bridgeSocketPath: String { supportDirectory + "/bridge.sock" }

public let agentLabel = "dev.gustaf.Haptic.agent"

public let startAgentArgument = "--start-agent"

public let needsApprovalExitCode: Int32 = 78
