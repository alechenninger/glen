import Combine
import Foundation
import IOKit.hid

/// The preference belongs to this Mac. Exclusive access belongs to one USB
/// connection and ends when the sensor leaves, Glen quits, or the user opts out.
@MainActor
final class PresenceControl: ObservableObject {
    enum State: Equatable {
        case off, waiting, multiple, active
        case failed(String)
    }

    typealias Observe = @MainActor (@escaping ([PresenceSensor]) -> Void) -> AnyCancellable

    @Published private(set) var state = State.off
    private let defaults: UserDefaults
    private let preference = "DisableWakeOnApproach"
    private let observe: Observe
    private var observation: AnyCancellable?
    private var held: (id: UInt64, access: AnyCancellable)?

    init(defaults: UserDefaults = .standard, observe: @escaping Observe = DellPresenceMonitor.observe) {
        self.defaults = defaults
        self.observe = observe
    }

    var enabled: Bool { state != .off }

    func restore() {
        if !enabled && defaults.bool(forKey: preference) { start() }
    }

    func setEnabled(_ enabled: Bool) {
        guard enabled != self.enabled else { return }
        if enabled {
            defaults.set(true, forKey: preference)
            start()
        } else {
            defaults.removeObject(forKey: preference)
            stop()
        }
    }

    func retry() {
        guard case .failed = state else { return }
        start()
    }

    func stop() {
        observation = nil
        held = nil
        state = .off
    }

    private func start() {
        observation = nil
        state = .waiting
        observation = observe { [weak self] sensors in self?.update(sensors) }
    }

    private func update(_ sensors: [PresenceSensor]) {
        guard enabled else { return }
        guard sensors.count == 1, let sensor = sensors.first else {
            held = nil
            state = sensors.isEmpty ? .waiting : .multiple
            return
        }
        guard held?.id != sensor.id else { return }
        held = nil
        do {
            held = (sensor.id, try sensor.seize())
            state = .active
        } catch {
            state = .failed(error.localizedDescription)
        }
    }
}

@MainActor
struct PresenceSensor {
    let id: UInt64
    let seize: () throws -> AnyCancellable
    static let identity: [String: AnyHashable] = [
        kIOHIDVendorIDKey: 0x413c, kIOHIDProductIDKey: 0xd004, kIOHIDTransportKey: "USB",
        kIOHIDPrimaryUsagePageKey: 0xff83, kIOHIDPrimaryUsageKey: 0x80,
    ]

    /// Recheck the properties on the actual device before allowing an
    /// exclusive open. The sensor also advertises mouse functionality.
    static func matches(humanPresence: Bool, property: (String) -> AnyHashable?) -> Bool {
        humanPresence && identity.allSatisfy { property($0.key) == $0.value }
    }

    static func checkAccess(_ result: IOReturn) throws {
        switch result {
        case kIOReturnSuccess: return
        case kIOReturnExclusiveAccess, kIOReturnBusy:
            throw BridgeError("The Dell presence sensor is busy. Close other apps using it and retry.")
        case kIOReturnNotPermitted, kIOReturnNotPrivileged:
            throw BridgeError("macOS denied access to the Dell presence sensor. Check Input Monitoring in System Settings.")
        default:
            throw BridgeError(String(format: "Can’t access the Dell presence sensor (0x%08x).", result))
        }
    }
}

/// Use the manager only for discovery. Open one verified HID device directly
/// without subscribing to input reports or changing the monitor's settings.
@MainActor
private final class DellPresenceMonitor {
    private let manager = IOHIDManagerCreate(nil, IOHIDManagerOptions.independentDevices.rawValue)
    private let changed: ([PresenceSensor]) -> Void
    private var lastIDs: Set<UInt64>?

    private init(changed: @escaping ([PresenceSensor]) -> Void) {
        self.changed = changed
    }

    static func observe(_ changed: @escaping ([PresenceSensor]) -> Void) -> AnyCancellable {
        let monitor = DellPresenceMonitor(changed: changed)
        monitor.start()
        return AnyCancellable { monitor.stop() }
    }

    private func start() {
        var match = PresenceSensor.identity
        match[kIOHIDDeviceUsagePageKey] = kHIDPage_Sensor
        match[kIOHIDDeviceUsageKey] = kHIDUsage_Snsr_Biometric_HumanPresence
        IOHIDManagerSetDeviceMatching(manager, match as CFDictionary)
        // The cancellable keeps the context alive until both callbacks have
        // been removed on this same run loop. Read the whole set after IOKit
        // finishes the callback, including removals during a KVM handoff.
        let context = Unmanaged.passUnretained(self).toOpaque()
        let callback: IOHIDDeviceCallback = { context, _, _, _ in
            guard let context else { return }
            let monitor = Unmanaged<DellPresenceMonitor>.fromOpaque(context).takeUnretainedValue()
            Task { @MainActor [weak monitor] in monitor?.refresh() }
        }
        IOHIDManagerRegisterDeviceMatchingCallback(manager, callback, context)
        IOHIDManagerRegisterDeviceRemovalCallback(manager, callback, context)
        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        refresh()
    }

    private func stop() {
        IOHIDManagerUnscheduleFromRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        IOHIDManagerRegisterDeviceMatchingCallback(manager, nil, nil)
        IOHIDManagerRegisterDeviceRemovalCallback(manager, nil, nil)
    }

    private func refresh() {
        let devices = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice> ?? []
        let sensors = devices.compactMap { Self.sensor($0) }
        let ids = Set(sensors.map(\.id))
        guard ids != lastIDs else { return }
        lastIDs = ids
        changed(sensors)
    }

    private static func sensor(_ device: IOHIDDevice) -> PresenceSensor? {
        var id: UInt64 = 0
        let humanPresence = IOHIDDeviceConformsTo(device, UInt32(kHIDPage_Sensor),
                                                   UInt32(kHIDUsage_Snsr_Biometric_HumanPresence))
        let matches = PresenceSensor.matches(humanPresence: humanPresence) {
            IOHIDDeviceGetProperty(device, $0 as CFString) as? AnyHashable
        }
        guard matches, IORegistryEntryGetRegistryEntryID(IOHIDDeviceGetService(device), &id) == KERN_SUCCESS
        else { return nil }
        return PresenceSensor(id: id) {
            let options = IOOptionBits(kIOHIDOptionsTypeSeizeDevice)
            try PresenceSensor.checkAccess(IOHIDDeviceOpen(device, options))
            return AnyCancellable { IOHIDDeviceClose(device, options) }
        }
    }
}
