import Foundation
import Testing
@testable import Glen

@MainActor
@Test func hostAndPhysicalControlRoundTrip() async throws {
    let panel = MemoryPanel()
    let relay = BrightnessRelay(panel: panel, level: 70)
    try await relay.refresh()
    #expect(await panel.writes == [])
    try relay.receive(BrightnessReport.encode(69))
    try await relay.refresh()
    #expect(await panel.writes == [69])
    #expect(relay.confirmed == 69)
    await panel.joystick(81)
    try await relay.refresh()
    #expect(relay.report == BrightnessReport.encode(81))
    #expect(relay.lastInput == BrightnessReport.encode(81))
    try relay.receive(relay.report)
    try await relay.refresh()
    #expect(await panel.writes == [69])
}

@MainActor
@Test func initializationCannotSetDefaultBrightness() async throws {
    let panel = MemoryPanel()
    let relay = BrightnessRelay(panel: panel, level: 70)
    relay.allowed = []
    try relay.receive(BrightnessReport.encode(100))
    relay.allowed = [69, 70]
    try relay.receive(BrightnessReport.encode(0))
    try await relay.refresh()
    #expect(await panel.writes == [])
    #expect(relay.confirmed == 70)
}

@MainActor
@Test func failedCommitReturnsHardwareReading() async throws {
    let panel = MemoryPanel()
    let relay = BrightnessRelay(panel: panel, level: 70)
    await panel.lockBrightness()
    try relay.receive(BrightnessReport.encode(55))
    await #expect(throws: BridgeError.self) { try await relay.refresh() }
    #expect(relay.lastInput == BrightnessReport.encode(70))
    #expect(relay.level == 70)
    try await relay.refresh()
    #expect(await panel.writes == [55])
}

@MainActor
@Test func independentBrightnessAndContrast() async throws {
    let panel = MemoryPanel()
    let brightness = BrightnessRelay(panel: panel, level: 70)
    let contrast = LevelRelay(panel: panel, feature: .contrast, level: 100)
    contrast.change(90)
    contrast.change(99)
    try await contrast.refresh()
    try await brightness.refresh()
    #expect(contrast.confirmed == 99)
    #expect(brightness.confirmed == 70)
    #expect(await panel.writes == [])
    #expect(await panel.contrastWrites == [99])
    #expect(brightness.lastInput == nil)
    await panel.joystick(73)
    try await contrast.refresh()
    #expect(contrast.level == 99)
    #expect(await panel.contrastWrites == [99])
}

actor MemoryPanel: PicturePanel {
    private(set) var reads = [DDC]()
    private(set) var writes = [Int]()
    private(set) var contrastWrites = [Int]()
    private let inputLink = MemoryInputLink(0x1919)
    private let local: DisplayConnection
    private var contrast = 100
    private var value = 70
    private var locked = false
    private var brightnessAvailable = true

    init(local: DisplayConnection = .thunderbolt) {
        self.local = local
        if local == .displayPort { inputLink.code = 0x1010 }
    }

    var inputPackets: [[UInt8]] { inputLink.packets }
    func joystickInput(_ code: Int) { inputLink.code = code }
    func disableBrightness() { brightnessAvailable = false }

    func input(_ command: InputCommand) throws -> InputCommand.Result {
        try command.perform(on: inputLink, local: local)
    }

    func read(_ feature: DDC) throws -> Int {
        reads.append(feature)
        switch feature {
        case .brightness:
            guard brightnessAvailable else { throw BridgeError("Brightness unavailable.") }
            return value
        case .contrast: return contrast
        case .input: return inputLink.code ?? 0
        case .firmware: return 0x4107
        }
    }

    func setAndRead(_ level: Int, for feature: DDC) -> Int {
        if feature == .contrast {
            contrastWrites.append(level)
            contrast = level
            return level
        }
        writes.append(level)
        if !locked { value = level }
        return value
    }

    func joystick(_ level: Int) { value = level }
    func lockBrightness() { locked = true }
}
