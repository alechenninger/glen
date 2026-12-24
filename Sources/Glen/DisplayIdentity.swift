import Foundation

/// The same U3224KB advertises different EDID product IDs on its two Mac connections.
enum DisplayConnection: UInt32, CaseIterable {
    case displayPort = 0x42ac
    case thunderbolt = 0x42b0
}

/// Retain a complete copy of the physical EDID so cleanup can match this exact panel.
struct DisplayIdentity: Equatable {
    static let legacy: [UInt8] = [0x06, 0x10, 0x27, 0x92]
    let original: [UInt8]
    let connection: DisplayConnection
    let serial: UInt32

    init(_ bytes: [UInt8]) throws {
        guard bytes.count >= 128, bytes.count == 128 * (Int(bytes[126]) + 1),
              bytes.starts(with: [0, 255, 255, 255, 255, 255, 255, 0]),
              bytes[8..<10].elementsEqual([0x10, 0xac]),
              let connection = DisplayConnection(rawValue: UInt32(bytes[10]) | UInt32(bytes[11]) << 8),
              stride(from: 54, through: 108, by: 18).contains(where: {
                  bytes[$0..<($0+18)].starts(with: [0, 0, 0, 0xfc, 0] + "DELL U3224KB".utf8)
              }),
              stride(from: 0, to: bytes.count, by: 128).allSatisfy({
                  bytes[$0..<($0+128)].reduce(0, &+) == 0
              }) else { throw BridgeError("Expected a complete U3224KB EDID with valid checksums.") }
        original = bytes
        self.connection = connection
        serial = bytes[12..<16].reversed().reduce(0) { ($0 << 8) | UInt32($1) }
    }

    var hidSerial: String { String(format: "%08X", serial) }

    /// macOS's legacy display module matches a Thunderbolt Display to a monitor HID
    /// by product and hex serial. Preserve the monitor's name, timings and chromaticity.
    var temporary: [UInt8] {
        var bytes = original
        bytes.replaceSubrange(8..<12, with: Self.legacy)
        bytes[127] = 0 &- bytes.prefix(127).reduce(0, &+)
        return bytes
    }
}
