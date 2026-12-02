import Foundation
import IOKit

/// Reads the IORegistry to show whether the merged power properties reached the dock's hubs,
/// and whether any device still reports that it was refused power.
struct USBDeviceInfo: Identifiable {
    let id: UInt64
    let name: String
    let vendorID: Int
    let productID: Int
    let wakeLimit: Int?        // kUSBWakePortCurrentLimit (set on hubs by the driver)
    let failedRequest: Int?    // kUSBFailedRequestedPower (set on devices that did not get enough power)

    var vidPid: String { String(format: "%04x:%04x", vendorID, productID) }
}

enum DockStatus {
    static let hubProductIDs: Set<Int> = [0x2822, 0x2817]
    static let viaVendorID = 0x2109

    static func scan() -> (hubs: [USBDeviceInfo], starved: [USBDeviceInfo]) {
        var hubs: [USBDeviceInfo] = []
        var starved: [USBDeviceInfo] = []

        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOUSBHostDevice"),
                                           &iterator) == KERN_SUCCESS else { return ([], []) }
        defer { IOObjectRelease(iterator) }

        while case let service = IOIteratorNext(iterator), service != 0 {
            defer { IOObjectRelease(service) }
            let info = describe(service)
            if info.vendorID == viaVendorID && hubProductIDs.contains(info.productID) {
                hubs.append(info)
            }
            if info.failedRequest != nil {
                starved.append(info)
            }
        }
        return (hubs, starved)
    }

    private static func describe(_ service: io_service_t) -> USBDeviceInfo {
        var entryID: UInt64 = 0
        IORegistryEntryGetRegistryEntryID(service, &entryID)

        var nameBuffer = [CChar](repeating: 0, count: 128)
        IORegistryEntryGetName(service, &nameBuffer)

        return USBDeviceInfo(id: entryID,
                             name: String(cString: nameBuffer),
                             vendorID: intProperty(service, "idVendor") ?? 0,
                             productID: intProperty(service, "idProduct") ?? 0,
                             wakeLimit: intProperty(service, "kUSBWakePortCurrentLimit"),
                             failedRequest: intProperty(service, "kUSBFailedRequestedPower"))
    }

    private static func intProperty(_ service: io_service_t, _ key: String) -> Int? {
        guard let value = IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue() else { return nil }
        return (value as? NSNumber)?.intValue
    }
}
