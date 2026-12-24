import Foundation

/// Features verified on the U3224KB. Input codes are not percentages and
/// must never be treated as backlight levels.
enum DDC: UInt8, Codable {
    case brightness = 0x10
    case contrast = 0x12
    case input = 0x60
    case firmware = 0xc9

    var get: [UInt8] { packet([0x82, 0x01, rawValue]) }

    func set(_ level: Int) throws -> [UInt8] {
        guard self == .brightness || self == .contrast, (0...100).contains(level) else {
            throw BridgeError("Unsupported display adjustment.")
        }
        return packet([0x84, 0x03, rawValue, 0, UInt8(level)])
    }

    /// Write the single advertised selector, never the entire two-byte readback.
    static func select(_ destination: DisplayConnection) -> [UInt8] {
        input.packet([0x84, 0x03, input.rawValue, 0, destination.selector])
    }

    func decode(_ bytes: [UInt8]) throws -> Int {
        // The U3224KB returns an 11-byte frame. The bus may pad it to 12 bytes.
        guard (11...12).contains(bytes.count),
              bytes.starts(with: [0x6e, 0x88, 2, 0, rawValue, self == .firmware ? 1 : 0]),
              bytes.prefix(11).reduce(0x50, ^) == 0 else {
            throw BridgeError("No valid \(self) reply. Check the connection and DDC/CI.")
        }
        let value = Int(bytes[8]) << 8 | Int(bytes[9])
        if self == .brightness || self == .contrast {
            guard bytes[6] == 0, bytes[7] == 100, value <= 100 else {
                throw BridgeError("Unexpected \(self) range.")
            }
        }
        return value
    }

    private func packet(_ bytes: [UInt8]) -> [UInt8] {
        bytes + [bytes.reduce(0x6e ^ 0x51, ^)]
    }
}

struct VideoInput: Equatable, CustomStringConvertible {
    let code: Int

    init(_ code: Int) { self.code = code }

    // With both Macs connected, the high byte identifies the link that
    // asked and the low byte identifies the picture. Both links can stay
    // active. Only label complete replies observed on the U3224KB.
    var source: DisplayConnection? {
        switch code {
        case 0x1010, 0x1910: .displayPort
        case 0x1019, 0x1919: .thunderbolt
        default: nil
        }
    }

    var menuTitle: String { source?.name ?? description }
    var name: String { source?.name ?? rawCode }
    var rawCode: String { String(format: "0x%04X", code) }
    var description: String { "\(source?.name ?? "Unknown") · \(rawCode)" }

    func matches(_ connection: DisplayConnection?) -> Bool {
        guard let connection else { return false }
        return source != nil && code >> 8 == connection.selector
    }
}
