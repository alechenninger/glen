import Foundation
import Testing
@testable import Glen

@Test func dellUSBSelectors() {
    #expect(CameraControl.zoom.address == 0x010b)
    #expect(CameraControl.focus.address == 0x0106)
    #expect(CameraControl.autofocus.address == 0x0108)
    #expect(CameraControl.antiFlicker.address == 0x0305)
    #expect(CameraControl.autoWhiteBalance.address == 0x030b)
    #expect(CameraControl.temperature.address == 0x030a)
    #expect(CameraControl.zoom.width == 2)
    #expect(CameraControl.antiFlicker.width == 1)
}

@Test func respectCameraLimitsAndAutomaticModes() throws {
    let camera = MemoryCamera()
    let settings = try CameraSettings.read(camera)
    #expect(settings[.zoom]?.current == 100)
    #expect(settings[.focus]?.writable == false)
    #expect(settings[.temperature]?.writable == false)
    for (control, value) in [(CameraControl.focus, 200), (.temperature, 3200), (.zoom, 501),
                             (.zoom, 99), (.antiFlicker, 3), (.autofocus, 2)] {
        #expect(throws: BridgeError.self) { try settings.apply(control, value: value, to: camera) }
    }
    #expect(camera.writes.isEmpty)
    // A calling app may change automatic mode between opening the panel and a write.
    let manual = try settings.apply(.autoWhiteBalance, value: 0, to: camera)
    #expect(manual[.temperature]?.writable == true)
    #expect(throws: BridgeError.self) { try manual.apply(.temperature, value: 4123, to: camera) }
    camera.values[.autoWhiteBalance] = 1
    #expect(throws: BridgeError.self) { try manual.apply(.temperature, value: 4100, to: camera) }
    #expect(camera.writes == [.autoWhiteBalance])
}

@Test func cameraWriteMustBeConfirmed() throws {
    let camera = MemoryCamera()
    let settings = try CameraSettings.read(camera)
    let updated = try settings.apply(.zoom, value: 125, to: camera)
    #expect(updated[.zoom]?.current == 125)
    #expect(camera.writes == [.zoom])
    camera.ignoreChanges = true
    #expect(throws: BridgeError.self) { try updated.apply(.antiFlicker, value: 1, to: camera) }
    camera.session = 2
    #expect(throws: BridgeError.self) { try updated.apply(.zoom, value: 100, to: camera) }
    #expect(camera.writes == [.zoom, .antiFlicker])
}

@Test func manualControlsFollowCameraModesAndReadBack() throws {
    let camera = MemoryCamera()
    var settings = try CameraSettings.read(camera)
    for (key, value) in [(CameraControl.zoom, 100), (.autofocus, 0), (.focus, 736),
                         (.autoWhiteBalance, 0), (.temperature, 4200), (.antiFlicker, 1)] {
        settings = try settings.apply(key, value: value, to: camera)
        #expect(settings[key]?.current == value)
    }
    #expect(camera.writes == [.autofocus, .focus, .autoWhiteBalance, .temperature, .antiFlicker])
}

@Test func missingCameraControlsNeverBecomeZero() throws {
    let camera = MemoryCamera()
    camera.values[.focus] = nil
    camera.values[.temperature] = nil
    let settings = try CameraSettings.read(camera)
    #expect(settings[.zoom]?.current == 100)
    #expect(settings[.focus] == nil)
    #expect(settings[.temperature] == nil)
    camera.values.removeAll()
    #expect(throws: BridgeError.self) { try CameraSettings.read(camera) }
    #expect(camera.writes.isEmpty)
}

@Test func usbWatchDistinguishesReconnectsFromRepeatedSamples() {
    var watch = USBHistory()
    let time = Date(timeIntervalSince1970: 0)
    for id: UInt64? in [nil, 42, 42, nil, nil, 54, 54, 61] {
        watch.observe(id, at: time)
    }
    #expect(watch.reconnects == 2)
    #expect(watch.lastReconnect == time)
    #expect(watch.connected)
    watch.observe(nil, at: time)
    #expect(!watch.connected)
    #expect(watch.reconnects == 2)
}

@MainActor @Test func failedAutomaticReadCanBeRetried() async {
    let camera = MemoryWebcam()
    let model = WebcamModel(webcam: camera)
    await camera.setConnected(false)
    model.refresh()
    await model.readTask?.value
    #expect(model.issue != nil)
    #expect(model.settings == nil)
    #expect(!model.busy)
    await camera.setConnected(true)
    model.refresh()
    await model.readTask?.value
    #expect(model.issue == nil)
    #expect(model.settings != nil)
    #expect(await camera.reads == 2)
}

actor MemoryWebcam: WebcamControls {
    private(set) var reads = 0
    private let camera = MemoryCamera()
    private var connected = true

    var writes: Int { camera.writes.count }

    func read() throws -> CameraSettings {
        reads += 1
        guard connected else { throw BridgeError("Disconnected") }
        return try CameraSettings.read(camera)
    }

    func change(_ control: CameraControl, value: Int, from settings: CameraSettings) throws -> CameraSettings {
        try settings.apply(control, value: value, to: camera)
    }

    func setZoom(_ zoom: Int) { camera.values[.zoom] = zoom }
    func setConnected(_ connected: Bool) { self.connected = connected }
}

private final class MemoryCamera: CameraConnection {
    var session: UInt64 = 1
    let linkSpeed: UInt64 = 5_000_000_000
    var values: [CameraControl: Int] = [.zoom: 100, .focus: 1, .autofocus: 1,
                                      .temperature: 5000, .autoWhiteBalance: 1, .antiFlicker: 2]
    var writes: [CameraControl] = []
    var ignoreChanges = false

    func read(_ control: CameraControl, _ request: CameraQuery) throws -> Int {
        guard let value = values[control] else { throw BridgeError("Unsupported control") }
        switch request {
        case .current: return value
        case .info:
            if control == .focus && values[.autofocus] == 1 { return 15 }
            if control == .temperature && values[.autoWhiteBalance] == 1 { return 15 }
            return 3
        case .minimum: return control == .zoom ? 100 : control == .focus ? 1 : 2800
        case .maximum: return control == .zoom ? 500 : control == .focus ? 1023 : 7500
        case .step: return control == .temperature ? 10 : 1
        }
    }

    func write(_ control: CameraControl, _ value: Int) {
        writes.append(control)
        if !ignoreChanges { values[control] = value }
    }
}
