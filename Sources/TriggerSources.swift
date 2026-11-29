import AudioToolbox
import CoreAudio
import CoreGraphics
import CoreMediaIO
import EventKit
import IOKit.ps
import notify
import os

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

func volumeState() -> VolumeState {
    let device = audioProperty(kAudioHardwarePropertyDefaultOutputDevice, scope: kAudioObjectPropertyScopeGlobal, of: AudioObjectID(kAudioObjectSystemObject)) ?? AudioObjectID(kAudioObjectUnknown)
    return VolumeState(
        device: device,
        volume: audioProperty(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, scope: kAudioDevicePropertyScopeOutput, of: device) ?? 0,
        muted: audioProperty(kAudioDevicePropertyMute, scope: kAudioDevicePropertyScopeOutput, of: device) as UInt32? == 1
    )
}

func watchVolume() -> AsyncStream<VolumeState> {
    let (states, continuation) = AsyncStream.makeStream(of: VolumeState.self)
    followDefaultAudioDevice(kAudioHardwarePropertyDefaultOutputDevice, properties: [kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioDevicePropertyMute], scope: kAudioDevicePropertyScopeOutput) {
        continuation.yield(volumeState())
    }
    return states
}

// A headset is one device for input and output, and running is device wide, so playback would read as the microphone.
func captureInUse() -> Bool {
    let input = audioProperty(kAudioHardwarePropertyDefaultInputDevice, scope: kAudioObjectPropertyScopeGlobal, of: AudioObjectID(kAudioObjectSystemObject)) ?? AudioObjectID(kAudioObjectUnknown)
    let microphone = input != audioProperty(kAudioHardwarePropertyDefaultOutputDevice, scope: kAudioObjectPropertyScopeGlobal, of: AudioObjectID(kAudioObjectSystemObject)) ?? AudioObjectID(kAudioObjectUnknown)
        && audioProperty(kAudioDevicePropertyDeviceIsRunningSomewhere, scope: kAudioObjectPropertyScopeGlobal, of: input) as UInt32? == 1
    return microphone || cameras().contains { cameraIsRunning($0) }
}

func watchCapture() -> AsyncStream<Bool> {
    let (states, continuation) = AsyncStream.makeStream(of: Bool.self)
    followDefaultAudioDevice(kAudioHardwarePropertyDefaultInputDevice, properties: [kAudioDevicePropertyDeviceIsRunningSomewhere], scope: kAudioObjectPropertyScopeGlobal) {
        continuation.yield(captureInUse())
    }
    followCameras { continuation.yield(captureInUse()) }
    return states
}

@MainActor
func screenshotQuery() -> NSMetadataQuery {
    let query = NSMetadataQuery()
    query.predicate = NSPredicate(format: "kMDItemIsScreenCapture == 1 AND kMDItemFSCreationDate >= %@", Date.now as NSDate)
    query.searchScopes = [NSMetadataQueryUserHomeScope]
    query.start()
    return query
}

private func audioProperty<Value>(_ selector: AudioObjectPropertySelector, scope: AudioObjectPropertyScope, of object: AudioObjectID) -> Value? {
    var address = AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    var size = UInt32(MemoryLayout<Value>.size)
    let value = UnsafeMutablePointer<Value>.allocate(capacity: 1)
    defer { value.deallocate() }
    guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, value) == noErr else { return nil }
    return value.pointee
}

private func followDefaultAudioDevice(_ role: AudioObjectPropertySelector, properties: [AudioObjectPropertySelector], scope: AudioObjectPropertyScope, changed: @escaping @Sendable () -> Void) {
    let listened = OSAllocatedUnfairLock(initialState: Set<AudioObjectID>())
    @Sendable func update() {
        let device = audioProperty(role, scope: kAudioObjectPropertyScopeGlobal, of: AudioObjectID(kAudioObjectSystemObject)) ?? AudioObjectID(kAudioObjectUnknown)
        if listened.withLock({ $0.insert(device).inserted }) {
            for selector in properties {
                var address = AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
                AudioObjectAddPropertyListenerBlock(device, &address, .main) { _, _ in update() }
            }
        }
        changed()
    }
    var address = AudioObjectPropertyAddress(mSelector: role, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main) { _, _ in update() }
    update()
}

private let cameraList = CMIOObjectPropertyAddress(mSelector: CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices), mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal), mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain))

private let cameraRunning = CMIOObjectPropertyAddress(mSelector: CMIOObjectPropertySelector(kCMIODevicePropertyDeviceIsRunningSomewhere), mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal), mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain))

private func cameras() -> [CMIOObjectID] {
    var address = cameraList
    var size: UInt32 = 0
    guard CMIOObjectGetPropertyDataSize(CMIOObjectID(kCMIOObjectSystemObject), &address, 0, nil, &size) == noErr else { return [] }
    var devices = [CMIOObjectID](repeating: 0, count: Int(size) / MemoryLayout<CMIOObjectID>.size)
    guard CMIOObjectGetPropertyData(CMIOObjectID(kCMIOObjectSystemObject), &address, 0, nil, size, &size, &devices) == noErr else { return [] }
    return devices
}

private func cameraIsRunning(_ camera: CMIOObjectID) -> Bool {
    var address = cameraRunning
    var running: UInt32 = 0
    var size = UInt32(MemoryLayout<UInt32>.size)
    return CMIOObjectGetPropertyData(camera, &address, 0, nil, size, &size, &running) == noErr && running == 1
}

private func followCameras(changed: @escaping @Sendable () -> Void) {
    let listened = OSAllocatedUnfairLock(initialState: Set<CMIOObjectID>())
    @Sendable func update() {
        for camera in cameras() where listened.withLock({ $0.insert(camera).inserted }) {
            var address = cameraRunning
            CMIOObjectAddPropertyListenerBlock(camera, &address, .main) { _, _ in update() }
        }
        changed()
    }
    var address = cameraList
    CMIOObjectAddPropertyListenerBlock(CMIOObjectID(kCMIOObjectSystemObject), &address, .main) { _, _ in update() }
    update()
}
