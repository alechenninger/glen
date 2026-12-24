import Foundation
import IOKit

/// Passive observations on this Mac. The U3224KB's audio and camera identify
/// its separate USB 2 and USB 3 hubs, even when other Realtek hubs are present.
struct SharedUSB: OptionSet, CustomStringConvertible {
    let rawValue: UInt8
    static let audio = Self(rawValue: 1)
    static let webcam = Self(rawValue: 2)
    static let keyboard = Self(rawValue: 4)
    static let openDisk = Self(rawValue: 8)

    init(rawValue: UInt8) { self.rawValue = rawValue }

    init(on hubs: [Self]) {
        self = []
        for hub in hubs where !hub.isDisjoint(with: [.audio, .webcam]) {
            formUnion(hub)
        }
    }

    var description: String {
        var devices = [String]()
        if contains(.keyboard) { devices.append("keyboard") }
        if contains(.audio) { devices.append("audio") }
        if contains(.webcam) { devices.append("webcam") }
        if contains(.openDisk) { devices.append("open storage") }
        return "Local Dell USB · " + (devices.isEmpty ? "not detected" : devices.joined(separator: ", "))
    }

    static func current() throws -> Self {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOUSBHostDevice"), &iterator) == 0
        else { throw BridgeError("Couldn’t check the USB hubs.") }
        defer { IOObjectRelease(iterator) }
        var hubs = [Self]()
        while case let device = IOIteratorNext(iterator), device != 0 {
            defer { IOObjectRelease(device) }
            guard property(device, "idVendor") == 0x0bda,
                  let product = property(device, "idProduct"), product == 0x5483 || product == 0x0483
            else { continue }
            hubs.append(try devices(under: device))
        }
        return Self(on: hubs)
    }

    private static func devices(under hub: io_registry_entry_t) throws -> Self {
        var iterator: io_iterator_t = 0
        guard IORegistryEntryCreateIterator(hub, kIOServicePlane, IOOptionBits(kIORegistryIterateRecursively),
                                            &iterator) == KERN_SUCCESS else {
            throw BridgeError("Couldn’t inspect the USB hub. Check its connection.")
        }
        defer { IOObjectRelease(iterator) }
        var found: Self = []
        while case let entry = IOIteratorNext(iterator), entry != 0 {
            defer { IOObjectRelease(entry) }
            if IOObjectConformsTo(entry, "IOUSBHostDevice") != 0, property(entry, "idVendor") == 0x413c {
                switch property(entry, "idProduct") {
                case 0xc03b: found.insert(.audio)
                case 0xc03d: found.insert(.webcam)
                default: break
                }
            } else if IOObjectConformsTo(entry, "IOUSBHostInterface") != 0,
                      property(entry, "bInterfaceClass") == 3, property(entry, "bInterfaceProtocol") == 1 {
                // A USB keyboard interface. Never open it or observe its input.
                found.insert(.keyboard)
            } else if IOObjectConformsTo(entry, "IOMedia") != 0, property(entry, "Open") == 1 {
                found.insert(.openDisk)
            }
        }
        guard IOIteratorIsValid(iterator) != 0 else { throw BridgeError("USB devices changed. Try again.") }
        return found
    }

    private static func property(_ entry: io_registry_entry_t, _ key: String) -> Int? {
        let value = IORegistryEntryCreateCFProperty(entry, key as CFString, nil, 0)?.takeRetainedValue()
        return (value as? NSNumber)?.intValue
    }
}
