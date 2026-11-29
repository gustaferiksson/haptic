import HapticCore

enum Availability: Sendable, Equatable {
    case available(String)
    case unavailable(String)
}

protocol HapticBackend: Sendable {
    var kind: DeviceKind { get }
    func availability() async -> Availability
    func play(_ haptic: Haptic) async
}

actor Player {
    private let version: String
    private let backends: [any HapticBackend]
    private var paused = false

    init(version: String, backends: [any HapticBackend]) {
        self.version = version
        self.backends = backends
    }

    func setPaused(_ paused: Bool) {
        self.paused = paused
    }

    func play(_ haptic: Haptic, on device: DeviceKind?) async -> Response {
        guard !paused else { return Response(ok: false, error: .paused) }

        var reasons: [String] = []
        for backend in backends where device == nil || backend.kind == device {
            if case .unavailable(let reason) = await backend.availability() {
                reasons.append(reason)
                continue
            }
            Task { await backend.play(haptic) }
            return Response(ok: true, played: [backend.kind])
        }
        return Response(ok: false, error: .noDevice, message: reasons.first ?? "No haptic device is available.")
    }

    func status() async -> Response {
        var devices: [DeviceStatus] = []
        for backend in backends {
            let availability = await backend.availability()
            if case .available(let detail) = availability {
                devices.append(DeviceStatus(kind: backend.kind, available: true, detail: detail))
            }
            if case .unavailable(let reason) = availability {
                devices.append(DeviceStatus(kind: backend.kind, available: false, detail: reason))
            }
        }
        let target = devices.first { $0.available }?.kind
        return Response(ok: true, status: Status(version: version, paused: paused, target: target, devices: devices))
    }
}
