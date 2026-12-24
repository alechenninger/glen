import CoreGraphics
import Foundation

/// A connected display can remain discoverable while Screen Sharing
/// uses only a virtual desktop. Check the screens macOS is actually driving.
struct DesktopDisplay: Equatable, Sendable {
    let id: CGDirectDisplayID
    let vendor: UInt32
    let model: UInt32
    var serial: UInt32
    var active: Bool
    var asleep: Bool

    static func currentDell() -> Self? {
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(0, nil, &count) == .success, count > 0 else { return nil }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        let capacity = count
        guard CGGetOnlineDisplayList(capacity, &ids, &count) == .success else { return nil }
        return dell(in: ids.prefix(Int(count)).map { id in
            Self(id: id, vendor: CGDisplayVendorNumber(id), model: CGDisplayModelNumber(id),
                 serial: CGDisplaySerialNumber(id), active: CGDisplayIsActive(id) != 0,
                 asleep: CGDisplayIsAsleep(id) != 0)
        })
    }

    static func dell(in screens: [Self]) -> Self? {
        let matches = screens.filter(\.isActiveDell)
        return matches.count == 1 ? matches[0] : nil
    }

    func matches(_ identity: DisplayIdentity) -> Bool {
        isActiveDell && model == identity.connection.rawValue && serial == identity.serial
    }

    func requireActive() throws {
        guard Self.currentDell() == self else { throw BridgeError("U3224KB inactive.") }
    }

    private var isActiveDell: Bool {
        active && !asleep && vendor == 0x10ac && DisplayConnection(rawValue: model) != nil
    }
}
