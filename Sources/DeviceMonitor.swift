import Foundation
import IOKit
import Synchronization

final class DeviceMonitor: Sendable {
    private static let mouseProductIDs = [0xC548, 0xB042, 0xB048]

    private let rootDomain = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
    private let current = Mutex(Devices(mouseConnected: false, trackpads: [], lidClosed: false))
    private let changed: AsyncStream<Void>.Continuation
    let changes: AsyncStream<Void>

    var devices: Devices { current.withLock { $0 } }

    init() {
        (changes, changed) = AsyncStream.makeStream(bufferingPolicy: .bufferingNewest(1))
        let port = IONotificationPortCreate(kIOMainPortDefault)
        IONotificationPortSetDispatchQueue(port, DispatchQueue(label: "dev.gustaf.Haptic.devices"))
        let context = Unmanaged.passUnretained(self).toOpaque()

        let matched: IOServiceMatchingCallback = { context, iterator in
            while case let service = IOIteratorNext(iterator), service != 0 { IOObjectRelease(service) }
            Unmanaged<DeviceMonitor>.fromOpaque(context!).takeUnretainedValue().refresh()
        }
        for type in [kIOFirstMatchNotification, kIOTerminatedNotification] {
            for matching in [Self.logitechMatching(), IOServiceMatching("AppleMultitouchDevice")] {
                var iterator: io_iterator_t = 0
                IOServiceAddMatchingNotification(port, type, matching, matched, context, &iterator)
                while case let service = IOIteratorNext(iterator), service != 0 { IOObjectRelease(service) }
            }
        }

        var notification: io_object_t = 0
        IOServiceAddInterestNotification(port, rootDomain, kIOGeneralInterest, { context, _, _, _ in
            Unmanaged<DeviceMonitor>.fromOpaque(context!).takeUnretainedValue().refresh()
        }, context, &notification)

        refresh()
    }

    private func refresh() {
        let mouseConnected = Self.properties(matching: Self.logitechMatching()).contains {
            Self.mouseProductIDs.contains($0["ProductID"] as? Int ?? 0)
        }
        let trackpads = Self.properties(matching: IOServiceMatching("AppleMultitouchDevice"))
            .filter { $0["ActuationSupported"] as? Bool == true }
            .compactMap { properties in
                (properties["Multitouch ID"] as? NSNumber).map { Trackpad(id: $0.uint64Value, builtIn: properties["MT Built-In"] as? Bool == true) }
            }
        let lidClosed = IORegistryEntryCreateCFProperty(rootDomain, "AppleClamshellState" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? Bool == true

        current.withLock { $0 = Devices(mouseConnected: mouseConnected, trackpads: trackpads, lidClosed: lidClosed) }
        changed.yield()
    }

    private static func logitechMatching() -> CFMutableDictionary {
        let matching = IOServiceMatching("IOHIDDevice") as NSMutableDictionary
        matching[kIOPropertyMatchKey] = ["VendorID": 0x046D]
        return matching
    }

    private static func properties(matching: CFDictionary) -> [NSDictionary] {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else { return [] }
        defer { IOObjectRelease(iterator) }

        var all: [NSDictionary] = []
        while case let service = IOIteratorNext(iterator), service != 0 {
            var properties: Unmanaged<CFMutableDictionary>?
            if IORegistryEntryCreateCFProperties(service, &properties, kCFAllocatorDefault, 0) == KERN_SUCCESS, let properties {
                all.append(properties.takeRetainedValue())
            }
            IOObjectRelease(service)
        }
        return all
    }
}
