public struct Request: Codable, Sendable {
    public enum Command: String, Codable, Sendable {
        case play, status
    }

    public var v = 1
    public var cmd: Command
    public var haptic: Haptic?
    public var device: DeviceKind?

    public init(cmd: Command, haptic: Haptic? = nil, device: DeviceKind? = nil) {
        self.cmd = cmd
        self.haptic = haptic
        self.device = device
    }
}

public struct Response: Codable, Sendable, Equatable {
    public enum Failure: String, Codable, Sendable {
        case noDevice = "no_device"
        case paused
        case badRequest = "bad_request"
    }

    public var ok: Bool
    public var played: [DeviceKind]?
    public var error: Failure?
    public var message: String?
    public var status: Status?

    public static func played(_ kinds: [DeviceKind]) -> Response {
        Response(ok: true, played: kinds)
    }

    public static func failed(_ error: Failure, _ message: String? = nil) -> Response {
        Response(ok: false, error: error, message: message)
    }

    public static func status(_ status: Status) -> Response {
        Response(ok: true, status: status)
    }
}

public struct Status: Codable, Sendable, Equatable {
    public var version: String
    public var paused: Bool
    public var target: DeviceKind?
    public var devices: [DeviceStatus]

    public init(version: String, paused: Bool, target: DeviceKind?, devices: [DeviceStatus]) {
        self.version = version
        self.paused = paused
        self.target = target
        self.devices = devices
    }
}

public struct DeviceStatus: Codable, Sendable, Equatable {
    public var kind: DeviceKind
    public var available: Bool
    public var detail: String

    public init(kind: DeviceKind, available: Bool, detail: String) {
        self.kind = kind
        self.available = available
        self.detail = detail
    }
}
