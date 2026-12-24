import CoreGraphics
import CoreHID
import Foundation
import Security

/// The virtual device and all rollback checks must succeed before a mode change.
/// The menu bar application never installs an EDID override.
@MainActor
struct Experiment {
    let identity: DisplayIdentity
    let physical: Monitor
    let baseline: DisplaySnapshot
    let start: Int
    private let desktop: DesktopDisplay?

    init(desktop: DesktopDisplay? = nil) async throws {
        self.desktop = desktop
        if let desktop {
            physical = try await Monitor.forDesktop(desktop)
            identity = physical.identity
        } else {
            identity = try Monitor.discover()
            physical = Monitor(identity: identity)
        }
        let id = try desktop?.id ?? Native.display(identity)
        baseline = try DisplaySnapshot.capture(id)
        start = try await physical.read()
    }

    func status() async throws {
        let id = try desktop?.id ?? Native.display(identity)
        print("Dell U3224KB · \(baseline)")
        print("Hardware brightness \(start)% · EDID \(identity.original.count) bytes")
        if let contrast = try? await physical.read(.contrast) {
            print("Hardware contrast \(contrast)%")
        }
        if let code = try? await physical.read(.input) {
            print(InputCommand.Result.current(VideoInput(code)))
        }
        if let firmware = try? await physical.read(.firmware) {
            print(String(format: "Firmware code 0x%04X", firmware))
        }
        print("Native brightness available: \(try Native.api.get().canChange(id))")
        print("HID Virtual Device entitlement: \(Self.entitled)")
    }

    func testContrast() async throws {
        try checkMode()
        let original = try await physical.read(.contrast)
        guard original > 0 else { throw BridgeError("Cannot lower contrast at zero.") }
        let cleanup = try Rollback(identity: identity, original: original, native: false, feature: .contrast)
        DispatchQueue.global().asyncAfter(deadline: .now() + 22) { exit(124) }
        let relay = LevelRelay(panel: physical, feature: .contrast, level: original)
        relay.allowed = [original - 1]
        relay.change(original - 1)
        var failure: Error?
        do {
            try await relay.refresh()
            print("Contrast trial: \(original)% → \(relay.confirmed)%")
            guard try await physical.read(.contrast) == original - 1 else {
                throw BridgeError("The monitor did not confirm the contrast change.")
            }
        } catch { failure = error }
        // The guard also handles the normal return so it only writes if the
        // current value is exactly the one we requested.
        try cleanup.finish()
        let first = try await physical.read(.contrast)
        let second = try await physical.read(.contrast)
        print("Restored contrast readings: \(first)%, \(second)%")
        guard first == original, second == original, try await physical.read() == start,
              try DisplaySnapshot.capture(Native.display(identity)) == baseline else {
            throw BridgeError("Recheck the monitor's picture settings.")
        }
        print("Original brightness, mode, HDR state and ICC profile verified.")
        if let failure { throw failure }
    }

    func run(native: Bool, test: Bool) async throws {
        try await status()
        try checkMode()
        let device = native ? try makeDevice() : nil
        guard start > 0 || !test, try await physical.read() == start else {
            throw BridgeError("Cannot start a one-point test at zero or with a changing brightness.")
        }
        let guardProcess = try Rollback(identity: identity, original: test ? start : nil, native: native)
        if test {
            // This CLI operation is the entire lifetime of this process.
            DispatchQueue.global().asyncAfter(deadline: .now() + 22) { exit(124) }
        }
        var failure: Error?
        do {
            if let device {
                try await runNative(device, test: test)
            } else {
                let relay = BrightnessRelay(panel: physical, level: start)
                relay.allowed = [start, start - 1]
                try await roundTrip(panel: physical, relay: relay, display: nil)
            }
        } catch { failure = error }
        try guardProcess.finish()
        _ = try await awaitDisplay(temporary: false)
        if test {
            let first = try await physical.read()
            let second = try await physical.read()
            print("Restored readings: \(first)%, \(second)%")
            guard first == start, second == start else { throw BridgeError("Brightness restoration failed.") }
        }
        print("Original mode, HDR state and ICC profile verified.")
        if let failure { throw failure }
    }

    private func checkMode() throws {
        guard !baseline.hdr, baseline.pixelsWide == 6144, baseline.pixelsHigh == 3456,
              abs(baseline.milliHz - 60_000) < 100 else {
            throw BridgeError("Expected the U3224KB in 6K SDR at 60 Hz.")
        }
    }

    private static var entitled: Bool {
        guard let task = SecTaskCreateFromSelf(nil) else { return false }
        let key = "com.apple.developer.hid.virtual.device" as CFString
        return SecTaskCopyValueForEntitlement(task, key, nil) as? Bool == true
    }

    private func makeDevice() throws -> HIDVirtualDevice {
        guard identity.connection == .thunderbolt else {
            throw BridgeError("The native brightness experiment requires Thunderbolt.")
        }
        guard Self.entitled else {
            throw BridgeError("Native slider requires a build signed with Apple's HID Virtual Device capability. No override applied.")
        }
        guard identity.serial != 0, identity.serial != UInt32.max else {
            throw BridgeError("A unique EDID serial is required.")
        }
        let properties = HIDVirtualDevice.Properties(
            descriptor: BrightnessReport.descriptor, vendorID: 0x05ac, productID: 0x9227,
            transport: .virtual, product: "Glen Brightness", serialNumber: identity.hidSerial
        )
        guard let device = HIDVirtualDevice(properties: properties) else {
            throw BridgeError("CoreHID declined the device. Check the signing profile and macOS permission. No override applied.")
        }
        return device
    }

    private func runNative(_ device: HIDVirtualDevice, test: Bool) async throws {
        let panel = Monitor(identity: identity, temporary: true)
        let relay = BrightnessRelay(panel: panel, level: start)
        // Reject host defaults during display enumeration.
        relay.allowed = []
        await relay.attach(device)
        defer { relay.allowed = []; withExtendedLifetime(device) {} }
        try Monitor.installTemporaryIdentity(identity)
        let display = try await awaitDisplay(temporary: true)
        guard try await panel.read() == start else { throw BridgeError("Unexpected level after display change.") }
        let api = try Native.api.get()
        try await waitForLevel(start, display: display)
        print("macOS recognized hardware brightness. Mode and profile unchanged.")
        if test {
            relay.allowed = [start - 1, start]
            try await roundTrip(panel: panel, relay: relay, display: display)
            return
        }
        print("Bridge active. Press Control-C to remove the temporary display identity.")
        relay.allowed = nil
        while true {
            try await Task.sleep(for: .seconds(2))
            guard try Native.display(identity, temporary: true) == display, api.canChange(display),
                  try DisplaySnapshot.capture(display) == baseline else {
                throw BridgeError("The active display configuration changed.")
            }
            try await relay.refresh()
        }
    }

    private func roundTrip(panel: Monitor, relay: BrightnessRelay, display: CGDirectDisplayID?) async throws {
        let target = start - 1
        if let display {
            guard try Native.api.get().set(display, Float(target) / 100) == 0 else {
                throw BridgeError("macOS declined the slider change.")
            }
            // The system feature callback is asynchronous. Do not substitute a
            // DDC write here if the callback never arrives.
            let deadline = ContinuousClock.now + .seconds(3)
            while relay.confirmed != target || relay.busy {
                guard ContinuousClock.now < deadline else { throw BridgeError("No confirmed slider write.") }
                try await Task.sleep(for: .milliseconds(50))
            }
            try await waitForLevel(target, display: display)
        } else {
            print("Testing the report and DDC paths without a macOS virtual device.")
            try relay.receive(BrightnessReport.encode(target))
            try await relay.refresh()
        }
        let readback = try await panel.read()
        print("Trial hardware reading: \(readback)%")
        guard readback == target else { throw BridgeError("The monitor did not confirm the target.") }

        // Restore directly, outside the relay, to exercise the same observation
        // path used when the joystick changes the hardware level.
        relay.allowed = []
        guard try await panel.setAndRead(start) == start else { throw BridgeError("Restoration needs a retry.") }
        try await relay.refresh()
        guard relay.lastInput == BrightnessReport.encode(start) else { throw BridgeError("No return report.") }
        if let display { try await waitForLevel(start, display: display) }
        print("Return report: \(relay.confirmed)%")
    }

    private func waitForLevel(_ level: Int, display: CGDirectDisplayID) async throws {
        let api = try Native.api.get()
        for _ in 0..<25 {
            if (try? api.brightness(display)) == level { return }
            try await Task.sleep(for: .milliseconds(100))
        }
        throw BridgeError("The system slider did not report \(level)%.")
    }

    private func awaitDisplay(temporary: Bool) async throws -> CGDirectDisplayID {
        for _ in 0..<24 {
            try await Task.sleep(for: .milliseconds(250))
            if let id = try? Native.display(identity, temporary: temporary),
               let snapshot = try? DisplaySnapshot.capture(id), snapshot == baseline { return id }
        }
        throw BridgeError("Could not verify the display identity, resolution, refresh rate, HDR state and ICC profile.")
    }
}
