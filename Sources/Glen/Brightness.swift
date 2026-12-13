import Foundation

/// A single pending absolute value coalesces slider drags while DDC is busy.
/// Only a confirmed hardware reading can change the last known good level.
struct BrightnessState {
    private(set) var confirmed: Int
    private var pending: Int?
    private var inFlight: Int?

    init(initial: Int) { confirmed = initial }

    var displayed: Int { pending ?? inFlight ?? confirmed }

    mutating func request(_ level: Int) {
        guard (0...100).contains(level), level != displayed else { return }
        pending = level
    }

    mutating func nextWrite() -> Int? {
        guard inFlight == nil, let level = pending else { return nil }
        pending = nil
        guard level != confirmed else { return nil }
        inFlight = level
        return level
    }

    /// A non-nil result should be sent back to macOS as a hardware change.
    mutating func observe(_ actual: Int) -> Int? {
        let previous = displayed
        confirmed = actual
        inFlight = nil
        return pending == nil && previous != actual ? actual : nil
    }

    mutating func disconnect() {
        pending = nil
        inFlight = nil
    }
}

/// VESA Virtual Controls brightness, with separate feature and input reports.
/// One hundred HID units per Dell step leaves room for macOS float rounding.
enum BrightnessReport {
    static let id: UInt8 = 0x10
    static let descriptor = Data([
        0x05, 0x80, 0x09, 0x01, 0xa1, 0x01, // Monitor control application
        0x06, 0x82, 0x00, 0x85, id,         // VESA page, report ID
        0x15, 0, 0x26, 0x10, 0x27,          // Logical range 0...10000
        0x75, 16, 0x95, 1,                  // One 16-bit field
        0x09, 0x10, 0xb1, 2,                // Host reads or sets brightness
        0x09, 0x10, 0x81, 2, 0xc0,          // Device reports joystick changes
    ])

    static func encode(_ level: Int) -> Data {
        let raw = level * 100
        return Data([id, UInt8(truncatingIfNeeded: raw), UInt8(raw >> 8)])
    }

    static func decode(_ data: Data) throws -> Int {
        let bytes = Array(data)
        guard bytes.count == 3, bytes[0] == id else { throw BridgeError("Unexpected HID report.") }
        let raw = Int(bytes[1]) | (Int(bytes[2]) << 8)
        guard raw <= 10_000 else { throw BridgeError("HID brightness is out of range.") }
        return (raw + 50) / 100
    }
}

struct BridgeError: LocalizedError, CustomStringConvertible {
    let description: String
    init(_ description: String) { self.description = description }
    var errorDescription: String? { description }
}
