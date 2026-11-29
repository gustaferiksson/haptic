import Foundation
import IOKit

typealias Create = @convention(c) (UInt64) -> Unmanaged<CFTypeRef>?
typealias Open = @convention(c) (CFTypeRef) -> Int32
typealias Actuate = @convention(c) (CFTypeRef, Int32, UInt32, Float32, Float32) -> Int32

let steps = CommandLine.arguments.dropFirst().map { Int32($0) }
guard !steps.isEmpty, steps.count % 2 == 1, !steps.contains(nil) else {
    print("usage: actuate <id> [<gap ms> <id> ...]")
    exit(64)
}

guard let library = dlopen("/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport", RTLD_LAZY),
      let create = dlsym(library, "MTActuatorCreateFromDeviceID").map({ unsafeBitCast($0, to: Create.self) }),
      let open = dlsym(library, "MTActuatorOpen").map({ unsafeBitCast($0, to: Open.self) }),
      let actuate = dlsym(library, "MTActuatorActuate").map({ unsafeBitCast($0, to: Actuate.self) }) else {
    print("MultitouchSupport's MTActuator symbols are missing")
    exit(1)
}

var iterator: io_iterator_t = 0
IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("AppleMultitouchDevice"), &iterator)
var actuators: [CFTypeRef] = []
while case let service = IOIteratorNext(iterator), service != 0 {
    let actuating = IORegistryEntryCreateCFProperty(service, "ActuationSupported" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? Bool == true
    let id = IORegistryEntryCreateCFProperty(service, "Multitouch ID" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? NSNumber
    IOObjectRelease(service)
    guard actuating, let id, let actuator = create(id.uint64Value)?.takeRetainedValue() else { continue }

    let opened = open(actuator)
    guard opened == KERN_SUCCESS else {
        print("MTActuatorOpen returned \(opened) for trackpad \(id)")
        exit(1)
    }
    actuators.append(actuator)
}
guard !actuators.isEmpty else {
    print("no trackpad with ActuationSupported")
    exit(1)
}

var failed = false
for (index, step) in steps.compactMap({ $0 }).enumerated() {
    if index % 2 == 1 {
        usleep(UInt32(step) * 1000)
        continue
    }
    for actuator in actuators {
        let result = actuate(actuator, step, 0, 0, 0)
        if result != KERN_SUCCESS {
            print("MTActuatorActuate returned \(result) for id \(step)")
            failed = true
        }
    }
}
exit(failed ? 1 : 0)
