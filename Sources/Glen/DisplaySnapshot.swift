import CoreGraphics
import CryptoKit
import Foundation

struct DisplaySnapshot: Equatable, CustomStringConvertible {
    let pixelsWide: Int
    let pixelsHigh: Int
    let width: Int
    let height: Int
    let milliHz: Int
    let hdr: Bool
    let profile: Data

    static func capture(_ id: CGDirectDisplayID) throws -> Self {
        guard let mode = CGDisplayCopyDisplayMode(id),
              let icc = CGDisplayCopyColorSpace(id).copyICCData() else { throw BridgeError("Could not verify the display mode and ICC profile.") }
        return try Self(pixelsWide: mode.pixelWidth, pixelsHigh: mode.pixelHeight,
                        width: mode.width, height: mode.height, milliHz: Int((mode.refreshRate * 1000).rounded()),
                        hdr: Native.api.get().hdr(id), profile: icc as Data)
    }

    var description: String {
        let digest = SHA256.hash(data: profile).prefix(6).map { String(format: "%02x", $0) }.joined()
        return "\(pixelsWide)×\(pixelsHigh) at \(Double(milliHz)/1000) Hz, logical \(width)×\(height), HDR \(hdr ? "on" : "off"), ICC \(digest)"
    }
}

struct Native {
    static let api = Result { try Native() }
    let canChange: @convention(c) (CGDirectDisplayID) -> Bool
    let get: @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    let set: @convention(c) (CGDirectDisplayID, Float) -> Int32
    let hdr: @convention(c) (CGDirectDisplayID) -> Bool

    init() throws {
        let display = try Framework("PrivateFrameworks/DisplayServices")
        canChange = try display.symbol("DisplayServicesCanChangeBrightness")
        get = try display.symbol("DisplayServicesGetBrightness")
        set = try display.symbol("DisplayServicesSetBrightness")
        hdr = try Framework("Frameworks/CoreDisplay").symbol("CoreDisplay_Display_IsHDRModeEnabled")
    }

    static func display(_ identity: DisplayIdentity, temporary: Bool = false) throws -> CGDirectDisplayID {
        var count: UInt32 = 0
        var displays = [CGDirectDisplayID](repeating: 0, count: 2)
        guard CGGetOnlineDisplayList(2, &displays, &count) == .success, count == 1,
              CGDisplayVendorNumber(displays[0]) == (temporary ? 0x0610 : 0x10ac),
              CGDisplayModelNumber(displays[0]) == (temporary ? 0x9227 : identity.connection.rawValue),
              CGDisplaySerialNumber(displays[0]) == identity.serial,
              CGDisplayIsAsleep(displays[0]) == 0 else {
            throw BridgeError("Expected this U3224KB as the only awake display.")
        }
        return displays[0]
    }

    func brightness(_ id: CGDirectDisplayID) throws -> Int {
        var value: Float = 0
        guard canChange(id), get(id, &value) == 0, (0...1).contains(value)
        else { throw BridgeError("The system brightness slider is unavailable.") }
        return Int((value * 100).rounded())
    }
}
