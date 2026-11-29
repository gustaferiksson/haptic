import Foundation
import HapticCore
import os

actor TrackpadBackend: HapticBackend {
    private typealias Create = @convention(c) (UInt64) -> Unmanaged<CFTypeRef>?
    private typealias Open = @convention(c) (CFTypeRef) -> Int32
    private typealias Close = @convention(c) (CFTypeRef) -> Int32
    private typealias Actuate = @convention(c) (CFTypeRef, Int32, UInt32, Float32, Float32) -> Int32

    private struct API {
        let create: Create
        let open: Open
        let close: Close
        let actuate: Actuate
    }

    private let api: API?
    private var actuators: [UInt64: CFTypeRef] = [:]
    private let log = Logger(subsystem: "dev.gustaf.Haptic", category: "trackpad")

    init() {
        guard let library = dlopen("/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport", RTLD_LAZY),
              let create = dlsym(library, "MTActuatorCreateFromDeviceID"),
              let open = dlsym(library, "MTActuatorOpen"),
              let close = dlsym(library, "MTActuatorClose"),
              let actuate = dlsym(library, "MTActuatorActuate") else {
            api = nil
            return
        }
        api = API(
            create: unsafeBitCast(create, to: Create.self),
            open: unsafeBitCast(open, to: Open.self),
            close: unsafeBitCast(close, to: Close.self),
            actuate: unsafeBitCast(actuate, to: Actuate.self)
        )
    }

    func availability() -> Availability {
        api == nil ? .unavailable("Trackpad haptics aren't available on this version of macOS.") : .available("MultitouchSupport")
    }

    nonisolated func duration(of haptic: Haptic) -> Duration {
        .milliseconds(haptic.trackpadPulses.reduce(90) { $0 + $1.gap })
    }

    func play(_ haptic: Haptic, on trackpads: [UInt64]) async {
        for pulse in haptic.trackpadPulses {
            try? await Task.sleep(for: .milliseconds(pulse.gap))
            for trackpad in trackpads {
                actuate(pulse.id, on: trackpad)
            }
        }
    }

    private func actuate(_ pulse: Int32, on trackpad: UInt64) {
        guard let api else { return }
        if let actuator = actuators[trackpad], api.actuate(actuator, pulse, 0, 0, 0) == KERN_SUCCESS { return }

        if let stale = actuators.removeValue(forKey: trackpad) { _ = api.close(stale) }
        guard let actuator = api.create(trackpad)?.takeRetainedValue() else {
            log.error("MTActuatorCreateFromDeviceID failed for \(trackpad)")
            return
        }
        let opened = api.open(actuator)
        guard opened == KERN_SUCCESS else {
            log.error("MTActuatorOpen returned \(opened) for \(trackpad)")
            return
        }
        actuators[trackpad] = actuator

        let result = api.actuate(actuator, pulse, 0, 0, 0)
        if result != KERN_SUCCESS {
            log.error("MTActuatorActuate returned \(result) for pulse \(pulse) on \(trackpad)")
        }
    }
}
