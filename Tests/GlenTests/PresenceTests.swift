import AppKit
import Combine
import IOKit.hid
import Testing
@testable import Glen

@MainActor
struct PresenceTests {
    private let devices = MemoryPresenceSensors()
    private let defaults = UserDefaults(suiteName: "GlenTests.\(UUID())")!

    @Test func requireTheDellUSBIdentityAndHumanPresenceUsage() {
        // Property types mirror IOHIDDeviceGetProperty on the U3224KB.
        let sensor: [String: AnyHashable] = [
            "VendorID": NSNumber(value: 0x413c), "ProductID": NSNumber(value: 0xd004),
            "Transport": "USB" as NSString, "PrimaryUsagePage": NSNumber(value: 0xff83),
            "PrimaryUsage": NSNumber(value: 0x80),
        ]
        #expect(PresenceSensor.matches(humanPresence: true) { sensor[$0] })
        #expect(!PresenceSensor.matches(humanPresence: false) { sensor[$0] })
        for key in sensor.keys {
            var missing = sensor
            missing[key] = nil
            #expect(!PresenceSensor.matches(humanPresence: true) { missing[$0] })
        }
        for product in [0xc03d, 0xc03b] {
            var other = sensor
            other["ProductID"] = product
            #expect(!PresenceSensor.matches(humanPresence: true) { other[$0] })
        }
    }

    @Test func distinguishPermissionFailureFromAnotherOwner() throws {
        try PresenceSensor.checkAccess(kIOReturnSuccess)
        let busy = #expect(throws: BridgeError.self) { try PresenceSensor.checkAccess(kIOReturnExclusiveAccess) }
        let denied = #expect(throws: BridgeError.self) { try PresenceSensor.checkAccess(kIOReturnNotPermitted) }
        let other = #expect(throws: BridgeError.self) { try PresenceSensor.checkAccess(kIOReturnError) }
        #expect(busy?.description.contains("busy") == true)
        #expect(denied?.description.contains("denied") == true)
        #expect(other?.description.contains("0x") == true)
    }

    @Test func onlyAnExplicitChoiceCanBlockPresence() {
        let control = PresenceControl(defaults: defaults, observe: devices.observe)
        devices.connected = [1]
        control.restore()
        #expect(control.state == .off)
        #expect(!devices.observing)
        #expect(devices.opened.isEmpty)

        control.setEnabled(true)
        #expect(control.state == .active)
        #expect(devices.held == 1)
        control.stop()
        #expect(devices.held == nil)
        #expect(!devices.observing)

        let nextLaunch = PresenceControl(defaults: defaults, observe: devices.observe)
        nextLaunch.restore()
        #expect(nextLaunch.state == .active)
        #expect(devices.held == 1)
        nextLaunch.setEnabled(false)
        nextLaunch.restore()
        #expect(nextLaunch.state == .off)
        #expect(!devices.observing)
        #expect(devices.held == nil)
        #expect(devices.closed == [1, 1])
    }

    @Test func reconnectsFollowTheSensorAndNeverPickOneOfTwo() {
        let control = PresenceControl(defaults: defaults, observe: devices.observe)
        control.setEnabled(true)
        defer { control.setEnabled(false) }
        #expect(control.state == .waiting)
        devices.connected = [1, 2]
        #expect(control.state == .multiple)
        #expect(devices.opened.isEmpty)
        devices.connected = [2]
        devices.connected = [2]
        #expect(devices.held == 2)
        #expect(devices.opened == [2])
        devices.connected = [2, 3]
        #expect(control.state == .multiple)
        #expect(devices.held == nil)
        devices.connected = [3]
        devices.connected = []
        #expect(control.state == .waiting)
        #expect(devices.held == nil)
        devices.connected = [4]
        // A fast KVM round trip can replace the registry entry between snapshots.
        devices.connected = [5]
        #expect(control.state == .active)
        #expect(devices.held == 5)
        #expect(devices.closed == [2, 3, 4])
    }

    @Test func failedOpenIsVisibleAndCanBeRetriedOrCancelled() {
        let control = PresenceControl(defaults: defaults, observe: devices.observe)
        devices.connected = [8]
        devices.busy = true
        control.setEnabled(true)
        #expect(control.state == .failed("Sensor busy"))
        #expect(devices.held == nil)
        devices.busy = false
        control.retry()
        #expect(control.state == .active)
        #expect(devices.held == 8)
        control.setEnabled(false)
        devices.connected = [9]
        control.retry()
        #expect(control.state == .off)
        #expect(!devices.observing)
        #expect(devices.held == nil)
        #expect(devices.closed == [8])
    }

    @Test func closingTheMenuAndWatchingUSBLeaveTheSensorAlone() throws {
        _ = NSApplication.shared
        let control = PresenceControl(defaults: defaults, observe: devices.observe)
        let watch = USBWatch()
        let controller = StatusMenu(display: DisplayModel(locate: { nil }),
                                    webcam: WebcamModel(webcam: MemoryWebcam()),
                                    watch: watch, presence: control)
        let submenu = try #require(controller.menu.item(withTitle: "Webcam")?.submenu)
        // The switch is available before any camera settings have loaded.
        let controls = try #require(submenu.item(withTitle: "Webcam controls")?.view)
        #expect(controls.frame.height > 0)
        devices.connected = [1]
        control.setEnabled(true)
        defer { control.setEnabled(false) }
        watch.setEnabled(true)
        controller.menuWillOpen(controller.menu)
        controller.menuWillOpen(submenu)
        controller.menuDidClose(controller.menu)
        watch.setEnabled(false)
        #expect(devices.held == 1)
        #expect(devices.closed.isEmpty)
        #expect(devices.opened == [1])
    }
}

/// A USB bus with the same one-owner rule as an exclusive HID open.
@MainActor
private final class MemoryPresenceSensors {
    var connected: [UInt64] = [] {
        didSet { changed?(sensors) }
    }
    var busy = false
    private(set) var held: UInt64?
    private(set) var opened = [UInt64]()
    private(set) var closed = [UInt64]()
    private var changed: (([PresenceSensor]) -> Void)?

    var observing: Bool { changed != nil }

    func observe(_ notify: @escaping ([PresenceSensor]) -> Void) -> AnyCancellable {
        #expect(!observing)
        changed = notify
        notify(sensors)
        return AnyCancellable { self.changed = nil }
    }

    private var sensors: [PresenceSensor] {
        connected.map { id in
            PresenceSensor(id: id) { [self] in
                guard !busy, held == nil else { throw BridgeError("Sensor busy") }
                held = id
                opened.append(id)
                return AnyCancellable { [self] in
                    #expect(held == id)
                    held = nil
                    closed.append(id)
                }
            }
        }
    }
}
