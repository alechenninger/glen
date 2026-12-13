import CoreHID
import Foundation

/// Only brightness can be published to the virtual monitor device.
@MainActor
final class BrightnessRelay: LevelRelay, HIDVirtualDeviceDelegate {
    private(set) var lastInput: Data?
    private weak var device: HIDVirtualDevice?

    init(panel: any PicturePanel, level: Int) {
        super.init(panel: panel, feature: .brightness, level: level)
    }

    var report: Data { BrightnessReport.encode(level) }

    func attach(_ device: HIDVirtualDevice) async {
        self.device = device
        await device.activate(delegate: self)
    }

    func receive(_ data: Data) throws {
        change(try BrightnessReport.decode(data))
    }

    override func reportChange(_ level: Int) async throws {
        let data = BrightnessReport.encode(level)
        lastInput = data
        try await device?.dispatchInputReport(data: data, timestamp: .now)
    }

    func hidVirtualDevice(_ device: HIDVirtualDevice, receivedSetReportRequestOfType type: HIDReportType,
                          id: HIDReportID?, data: Data) async throws {
        guard type == .feature, id == nil || id?.rawValue == BrightnessReport.id else {
            throw HIDDeviceError.unsupported
        }
        do {
            // Some clients provide the report ID separately from its payload.
            let packet = data.count == 2 && id != nil ? Data([BrightnessReport.id]) + data : data
            try receive(packet)
        } catch {
            throw HIDDeviceError.badArgument
        }
        // Return to the HID client immediately. The pending level can still
        // change while the previous DDC transaction is in progress.
        if level != confirmed && !busy {
            Task { try? await refresh() }
        }
    }

    func hidVirtualDevice(_ device: HIDVirtualDevice, receivedGetReportRequestOfType type: HIDReportType,
                          id: HIDReportID?, maxSize: Int) async throws -> Data {
        guard type == .feature, id == nil || id?.rawValue == BrightnessReport.id else {
            throw HIDDeviceError.unsupported
        }
        if maxSize == 2 && id != nil { return Data(report.dropFirst()) }
        guard maxSize >= report.count else { throw HIDDeviceError.messageTooLarge }
        return report
    }
}
