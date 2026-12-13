import DellUSB
import Foundation

protocol WebcamControls: Actor {
    func read() throws -> CameraSettings
    func change(_ control: CameraControl, value: Int, from settings: CameraSettings) throws -> CameraSettings
}

/// Open the control endpoint only for the duration of a settings read or edit.
/// Returned snapshots are tied to one enumeration of the camera on the USB bus.
actor Webcam: WebcamControls {
    func read() throws -> CameraSettings {
        try Task.checkCancellation()
        return try CameraSettings.read(USBConnection())
    }

    func change(_ control: CameraControl, value: Int, from settings: CameraSettings) throws -> CameraSettings {
        try settings.apply(control, value: value, to: USBConnection())
    }
}

struct CameraSettings {
    let session: UInt64
    let linkSpeed: UInt64
    private let settings: [CameraControl: Setting]

    struct Setting {
        let current: Int
        let range: ClosedRange<Int>
        let step: Int
        let writable: Bool
    }

    subscript(_ control: CameraControl) -> Setting? { settings[control] }

    static func read(_ camera: any CameraConnection) throws -> Self {
        var settings = [CameraControl: Setting]()
        for control in CameraControl.allCases {
            try Task.checkCancellation()
            // A camera in automatic mode can stop answering manual-control requests.
            // Keep the other settings available when an individual read fails.
            settings[control] = try? setting(control, on: camera)
        }
        try Task.checkCancellation()
        guard !settings.isEmpty else { throw BridgeError("The webcam did not return any settings.") }
        return Self(session: camera.session, linkSpeed: camera.linkSpeed, settings: settings)
    }

    func apply(_ control: CameraControl, value: Int, to camera: any CameraConnection) throws -> Self {
        guard session == camera.session else { throw BridgeError("The webcam reconnected. Refresh its settings.") }
        // Recheck GET_INFO and the range immediately before the transfer. Another
        // app can change automatic mode without re-enumerating the device.
        let current = try Self.setting(control, on: camera)
        guard settings[control]?.writable == true, current.writable,
              current.range.contains(value), (value - current.range.lowerBound) % current.step == 0 else {
            throw BridgeError("That setting is unavailable. Refresh the webcam controls.")
        }
        if current.current != value { try camera.write(control, value) }
        let refreshed = try Self.read(camera)
        guard refreshed[control]?.current == value else {
            throw BridgeError("The webcam didn’t confirm the change.")
        }
        return refreshed
    }

    private static func setting(_ control: CameraControl, on camera: any CameraConnection) throws -> Setting {
        let flags = try camera.read(control, .info)
        guard flags & 1 != 0 else { throw BridgeError("The camera cannot read this setting.") }
        let value = try camera.read(control, .current)
        let range: ClosedRange<Int>
        let step: Int
        switch control {
        case .zoom, .focus, .temperature:
            let minimum = try camera.read(control, .minimum)
            let maximum = try camera.read(control, .maximum)
            step = try camera.read(control, .step)
            guard minimum < maximum, step > 0, maximum <= Int(UInt16.max) else {
                throw BridgeError("Unexpected camera range.")
            }
            range = minimum...maximum
        case .autofocus, .autoWhiteBalance:
            range = 0...1
            step = 1
        case .antiFlicker:
            range = 1...2
            step = 1
        }
        guard range.contains(value) else { throw BridgeError("Unexpected camera value.") }
        // UVC GET_INFO bit 1 allows SET_CUR. Bit 2 disables adjustment in auto mode.
        return Setting(current: value, range: range, step: step, writable: flags & 6 == 2)
    }
}

/// High byte is the entity ID, low byte is the USB Video Class control selector.
enum CameraControl: UInt16, CaseIterable {
    case zoom = 0x010b
    case autofocus = 0x0108
    case focus = 0x0106
    case autoWhiteBalance = 0x030b
    case temperature = 0x030a
    case antiFlicker = 0x0305

    var address: UInt16 { rawValue }
    var width: UInt8 {
        switch self {
        case .zoom, .focus, .temperature: 2
        default: 1
        }
    }
}

enum CameraQuery: UInt8 {
    case current = 0x81, minimum = 0x82, maximum = 0x83, step = 0x84, info = 0x86
}

protocol CameraConnection {
    var session: UInt64 { get }
    var linkSpeed: UInt64 { get }
    func read(_ control: CameraControl, _ request: CameraQuery) throws -> Int
    func write(_ control: CameraControl, _ value: Int) throws
}

private final class USBConnection: CameraConnection {
    let session: UInt64
    let linkSpeed: UInt64
    private let handle: OpaquePointer

    init() throws {
        var id: UInt64 = 0
        var speed: UInt64 = 0
        guard let camera = DellCameraConnect(&id, &speed) else {
            throw BridgeError("Can’t reach a single U3224KB webcam. Check the USB connection and the monitor’s camera setting.")
        }
        handle = camera
        session = id
        linkSpeed = speed
    }

    deinit { DellCameraRelease(handle) }

    func read(_ control: CameraControl, _ request: CameraQuery) throws -> Int {
        // A synchronous transfer can finish after the submenu closes. Stop
        // before issuing the next query for this control's range or value.
        try Task.checkCancellation()
        var data: UInt16 = 0
        let width = request == .info ? 1 : control.width
        try check(DellCameraRequest(handle, control.address, request.rawValue, width, &data))
        return Int(UInt16(littleEndian: data))
    }

    func write(_ control: CameraControl, _ value: Int) throws {
        var data = UInt16(value).littleEndian
        try check(DellCameraRequest(handle, control.address, 1, control.width, &data))
    }

    private func check(_ status: Int32) throws {
        guard status == 0 else {
            throw BridgeError(String(format: "Webcam control failed (0x%08x).", status))
        }
    }
}
