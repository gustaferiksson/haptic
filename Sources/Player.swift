import HapticCore

enum Availability: Sendable, Equatable {
    case available(String)
    case unavailable(String)
}

struct Trackpad: Sendable, Equatable {
    let id: UInt64
    let builtIn: Bool
}

struct Devices: Sendable, Equatable {
    var mouseConnected: Bool
    var trackpads: [Trackpad]
    var lidClosed: Bool
}

protocol HapticBackend: Sendable {
    func availability() async -> Availability
    func duration(of haptic: Haptic) -> Duration
    func play(_ haptic: Haptic, on trackpads: [UInt64]) async
}

actor Player {
    private struct Lane {
        var pending: (haptic: Haptic, trackpads: [UInt64])?
        var last: (haptic: Haptic, at: ContinuousClock.Instant)?
        var readyAt = ContinuousClock.now
        var scheduled = false
    }

    private let version: String
    private let mouse: any HapticBackend
    private let trackpad: any HapticBackend
    private let devices: @Sendable () -> Devices
    private let isOn: @Sendable (DeviceKind) -> Bool
    private var paused: Bool
    private var lanes: [DeviceKind: Lane] = [:]

    init(version: String, paused: Bool = false, mouse: any HapticBackend, trackpad: any HapticBackend, devices: @escaping @Sendable () -> Devices, isOn: @escaping @Sendable (DeviceKind) -> Bool = { _ in true }) {
        self.version = version
        self.paused = paused
        self.mouse = mouse
        self.trackpad = trackpad
        self.devices = devices
        self.isOn = isOn
    }

    func setPaused(_ paused: Bool) async {
        let resumed = self.paused && !paused
        self.paused = paused
        guard resumed else { return }

        _ = await playIgnoringPause(.tap, on: nil)
    }

    func play(_ haptic: Haptic, on device: DeviceKind?) async -> Response {
        guard !paused else { return Response(ok: false, error: .paused) }
        return await playIgnoringPause(haptic, on: device)
    }

    func playIgnoringPause(_ haptic: Haptic, on device: DeviceKind?) async -> Response {
        let devices = devices()
        var reasons: [String] = []
        for kind in DeviceKind.allCases where device == nil || device == kind {
            let (availability, trackpads) = await availability(of: kind, in: devices)
            if case .unavailable(let reason) = availability {
                reasons.append(reason)
                continue
            }
            enqueue(haptic, on: kind, trackpads: trackpads)
            return Response(ok: true, played: [kind])
        }
        return Response(ok: false, error: .noDevice, message: reasons.first ?? "No haptic device is available.")
    }

    func status() async -> Response {
        let devices = devices()
        var statuses: [DeviceStatus] = []
        for kind in DeviceKind.allCases {
            let (availability, _) = await availability(of: kind, in: devices)
            if case .available(let detail) = availability {
                statuses.append(DeviceStatus(kind: kind, available: true, detail: detail))
            }
            if case .unavailable(let reason) = availability {
                statuses.append(DeviceStatus(kind: kind, available: false, detail: reason))
            }
        }
        let target = statuses.first { $0.available }?.kind
        return Response(ok: true, status: Status(version: version, paused: paused, target: target, devices: statuses))
    }

    private func availability(of kind: DeviceKind, in devices: Devices) async -> (Availability, [UInt64]) {
        guard isOn(kind) else { return (.unavailable("The \(kind.rawValue) is turned off in Haptic Settings."), []) }
        if kind == .mouse {
            guard devices.mouseConnected else { return (.unavailable("MX Master 4 isn't connected."), []) }
            return (await mouse.availability(), [])
        }

        let api = await trackpad.availability()
        guard case .available = api else { return (api, []) }
        guard !devices.trackpads.isEmpty else { return (.unavailable("No Force Touch trackpad."), []) }
        let usable = devices.trackpads.filter { !$0.builtIn || !devices.lidClosed }
        guard !usable.isEmpty else { return (.unavailable("The built-in trackpad is unavailable while the lid is closed."), []) }

        let names = usable.map { $0.builtIn ? "Built-in Trackpad" : "Magic Trackpad" }
        return (.available(names.joined(separator: " and ")), usable.map(\.id))
    }

    private func enqueue(_ haptic: Haptic, on kind: DeviceKind, trackpads: [UInt64]) {
        let lane = lanes[kind] ?? Lane()
        if lane.pending?.haptic == haptic { return }
        if let last = lane.last, last.haptic == haptic, haptic != .tap, ContinuousClock.now - last.at < .milliseconds(500) { return }

        lanes[kind, default: Lane()].pending = (haptic, trackpads)
        if lane.scheduled { return }
        if ContinuousClock.now >= lane.readyAt { return playPending(on: kind) }

        lanes[kind]?.scheduled = true
        Task {
            try? await Task.sleep(until: lane.readyAt)
            self.playPending(on: kind)
        }
    }

    private func playPending(on kind: DeviceKind) {
        guard let next = lanes[kind]?.pending else { return }

        let backend = kind == .mouse ? mouse : trackpad
        let now = ContinuousClock.now
        lanes[kind] = Lane(pending: nil, last: (next.haptic, now), readyAt: now + backend.duration(of: next.haptic), scheduled: false)
        Task { await backend.play(next.haptic, on: next.trackpads) }
    }
}
