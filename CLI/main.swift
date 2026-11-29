import Foundation
import HapticCore

let arguments = Array(CommandLine.arguments.dropFirst())
let quiet = arguments.contains("--quiet")
let usage = """
    usage: haptic play <name> [--device mouse|trackpad] [--quiet]
           haptic list
           haptic status [--json]
    """

func finish(_ code: Int32, _ message: String) -> Never {
    if !quiet { FileHandle.standardError.write(Data((message + "\n").utf8)) }
    exit(quiet ? 0 : code)
}

let unreachable = "Haptic isn't running. Open Haptic once to set it up."

func send(_ request: Request) -> Response? {
    if let response = try? sendControlRequest(request) { return response }
    guard ProcessInfo.processInfo.environment["HAPTIC_SUPPORT_DIR"] == nil else { return nil }
    guard runTool("/bin/launchctl", ["kickstart", agentService]) || openAppBundle() else { return nil }

    for _ in 0..<100 {
        if let fd = try? connectUnixSocket(path: controlSocketPath, timeout: 1) {
            close(fd)
            break
        }
        usleep(50_000)
    }
    return try? sendControlRequest(request)
}

func openAppBundle() -> Bool {
    guard let app = Bundle.main.executableURL?.resolvingSymlinksInPath().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent(),
          app.pathExtension == "app" else { return false }
    return runTool("/usr/bin/open", ["-g", app.path])
}

func play(_ options: [String]) -> Never {
    guard let name = options.first else { finish(64, usage) }
    guard let haptic = Haptic(rawValue: name) else { finish(64, "haptic: unknown haptic '\(name)'. Run 'haptic list' for the names.") }

    let flags = Array(options.dropFirst())
    guard flags.isEmpty || (flags.count == 2 && flags[0] == "--device") else { finish(64, usage) }
    let device = flags.last.flatMap(DeviceKind.init(rawValue:))
    guard flags.isEmpty || device != nil else { finish(64, "haptic: unknown device '\(flags[1])'. Use mouse or trackpad.") }

    guard let response = send(Request(cmd: .play, haptic: haptic, device: device)) else { finish(1, unreachable) }
    if response.ok { exit(0) }
    if response.error == .paused { finish(0, "Haptic is paused.") }
    finish(1, response.message ?? "Haptic couldn't play that.")
}

guard let command = arguments.first else { finish(64, usage) }
let options = Array(arguments.dropFirst()).filter { $0 != "--quiet" }

if command == "play" { play(options) }

if command == "list" {
    for haptic in Haptic.allCases {
        print(haptic.rawValue.padding(toLength: 12, withPad: " ", startingAt: 0) + haptic.meaning)
    }
    exit(0)
}

if command == "status" {
    guard let response = send(Request(cmd: .status)) else { finish(1, unreachable) }
    guard let status = response.status else { finish(1, "Haptic didn't report a status.") }
    if !options.contains("--json") {
        print("Haptic \(status.version)\(status.paused ? " (paused)" : "")")
        print("Plays on: \(status.target?.rawValue ?? "nothing")")
        for device in status.devices {
            print("\(device.kind.rawValue): \(device.detail)")
        }
        exit(0)
    }
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    print(String(decoding: try encoder.encode(status), as: UTF8.self))
    exit(0)
}

finish(64, usage)
