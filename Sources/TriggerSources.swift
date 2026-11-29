import CoreGraphics
import EventKit
import IOKit.ps
import notify

@MainActor let eventStore = EKEventStore()

let hasBattery: Bool = {
    let info = IOPSCopyPowerSourcesInfo().takeRetainedValue()
    let sources = IOPSCopyPowerSourcesList(info).takeRetainedValue() as [CFTypeRef]
    return sources.contains { source in
        (IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any])?[kIOPSTypeKey] as? String == kIOPSInternalBatteryType
    }
}()

private let displayChanges = AsyncStream.makeStream(of: DisplayChange.self)

func watchDisplays() -> AsyncStream<DisplayChange> {
    CGDisplayRegisterReconfigurationCallback({ display, flags, _ in
        guard !flags.contains(.beginConfigurationFlag), flags.contains(.addFlag) || flags.contains(.removeFlag) else { return }
        displayChanges.continuation.yield(DisplayChange(display: display, added: flags.contains(.addFlag), builtIn: CGDisplayIsBuiltin(display) != 0))
    }, nil)
    return displayChanges.stream
}

func onlineExternalDisplays() -> Set<CGDirectDisplayID> {
    var count: UInt32 = 0
    CGGetOnlineDisplayList(0, nil, &count)
    var displays = [CGDirectDisplayID](repeating: 0, count: Int(count))
    CGGetOnlineDisplayList(count, &displays, &count)
    return Set(displays.prefix(Int(count)).filter { CGDisplayIsBuiltin($0) == 0 })
}

func powerState() -> PowerState {
    PowerState(
        onCharger: IOPSGetProvidingPowerSourceType(nil).takeUnretainedValue() as String == kIOPMACPowerKey,
        batteryWarningLevel: Int(IOPSGetBatteryWarningLevel().rawValue)
    )
}

func watchPower() -> AsyncStream<PowerState> {
    let (states, continuation) = AsyncStream.makeStream(of: PowerState.self)
    for key in [kIOPSNotifyPowerSource, kIOPSNotifyLowBattery] {
        var token: Int32 = 0
        notify_register_dispatch(key, &token, .main) { _ in continuation.yield(powerState()) }
    }
    return states
}

@MainActor
func nextEventStart(after date: Date) -> Date? {
    guard EKEventStore.authorizationStatus(for: .event) == .fullAccess else { return nil }

    let window = eventStore.predicateForEvents(withStart: date, end: date.addingTimeInterval(24 * 60 * 60), calendars: nil)
    return eventStore.events(matching: window)
        .filter { !$0.isAllDay && $0.startDate > date && $0.attendees?.first(where: \.isCurrentUser)?.participantStatus != .declined }
        .map(\.startDate)
        .min()
}
