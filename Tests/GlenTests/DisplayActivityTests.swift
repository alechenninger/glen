import AppKit
import Testing
@testable import Glen

private let dell = DesktopDisplay(id: 5, vendor: 0x10ac, model: 0x42b0, serial: 0x1234abcd, active: true, asleep: false)
// Screen Sharing on this Mac leaves the Thunderbolt device attached and replaces the desktop.
private let virtual = DesktopDisplay(id: 43, vendor: 0x6161706c, model: 0x1234, serial: 0, active: true, asleep: false)

@Test func identifiesPhysicalDesktopEvenWhenItIsNotMain() throws {
    #expect(DesktopDisplay.dell(in: [virtual]) == nil)
    #expect(DesktopDisplay.dell(in: [virtual, dell]) == dell)
    #expect(DesktopDisplay.dell(in: [dell, dell]) == nil)
    var sleeping = dell
    sleeping.asleep = true
    #expect(DesktopDisplay.dell(in: [sleeping, virtual]) == nil)
    var offline = dell
    offline.active = false
    #expect(DesktopDisplay.dell(in: [offline]) == nil)
    let identity = try DisplayIdentity(displayBytes())
    #expect(dell.matches(identity))
    var other = dell
    other.serial += 1
    #expect(!other.matches(identity))
    #expect(!virtual.matches(identity))
}

@MainActor @Test func virtualDesktopSkipsDiscoveryAndKeepsWebcamAvailable() async throws {
    _ = NSApplication.shared
    let desktop = Desktop([virtual])
    let model = desktop.model()
    let controller = StatusMenu(display: model)
    let root = controller.menu
    let size = root.size
    controller.menuWillOpen(root)
    #expect(model.inactive)
    #expect(root.item(withTitle: "Picture & Display")?.isEnabled == false)
    #expect(root.item(withTitle: "Webcam")?.isEnabled == true)
    #expect(root.size == size)
    controller.menuDidClose(root)
    await model.connect()
    await model.poll(includeContrast: true)
    #expect(model.brightness == nil)
    #expect(model.input == nil)
    #expect(!model.loading)
    #expect(desktop.opens == 0)
    #expect(await desktop.panel.reads.isEmpty)
}

@MainActor @Test func switchToVirtualDropsControlsAndRechecksDellOnReturn() async throws {
    let desktop = Desktop([dell])
    let model = desktop.model()
    await model.connect()
    let stale = try #require(model.brightness)
    #expect(stale.level == 70)
    #expect(model.input?.name == "Thunderbolt")
    #expect(model.contrast?.level == 100)
    #expect(model.firmware == 0x4107)
    let reads = await desktop.panel.reads
    stale.change(80)
    desktop.screens = [virtual]
    await desktop.panel.joystick(100)
    await model.poll(includeContrast: true)
    #expect(model.inactive)
    #expect(model.brightness == nil && model.contrast == nil)
    #expect(model.firmware == nil && model.input == nil && model.snapshot == nil)
    try? await stale.refresh()
    #expect(await desktop.panel.writes.isEmpty)
    #expect(await desktop.panel.reads == reads)
    await desktop.panel.joystick(76)
    desktop.screens = [virtual, dell]
    await model.poll(includeContrast: false)
    #expect(!model.inactive)
    #expect(model.brightness?.level == 76)
    #expect(desktop.opens == 2)
    #expect(await desktop.panel.writes.isEmpty)
}

@MainActor @Test func displayChangesDuringDiscoveryCancelTheRead() async {
    let desktop = Desktop([dell])
    let model = DisplayModel(locate: desktop.current, open: { _ in
        desktop.screens = [virtual]
        return desktop.panel
    })
    await model.connect()
    #expect(model.inactive)
    #expect(await desktop.panel.reads.isEmpty)
}

@MainActor @Test func screenChangeImmediatelyRetiresCachedMenuItems() async throws {
    _ = NSApplication.shared
    let desktop = Desktop([dell])
    let model = desktop.model()
    await model.connect()
    let controller = StatusMenu(display: model)
    let picture = try #require(controller.menu.item(withTitle: "Picture & Display"))
    let initial = controller.menu.size
    let contrast = try #require(model.contrast)
    let originalReads = await desktop.panel.reads

    // Even with the menu closed (no polling), cached controls must be safe.
    desktop.screens = [virtual]
    NotificationCenter.default.post(name: NSApplication.didChangeScreenParametersNotification, object: NSApp)
    #expect(!picture.isEnabled)
    #expect(model.inactive && model.input == nil && model.brightness == nil)
    contrast.change(88)
    try await contrast.refresh()
    #expect(await desktop.panel.contrastWrites.isEmpty)
    #expect(controller.menu.size == initial)

    desktop.screens = [dell]
    NotificationCenter.default.post(name: NSApplication.didChangeScreenParametersNotification, object: NSApp)
    #expect(picture.isEnabled)
    #expect(await desktop.panel.reads == originalReads)
    #expect(desktop.opens == 1)
}

@MainActor private final class Desktop {
    let panel = MemoryPanel()
    var screens: [DesktopDisplay]
    var opens = 0

    init(_ screens: [DesktopDisplay]) { self.screens = screens }

    func current() -> DesktopDisplay? { DesktopDisplay.dell(in: screens) }

    func model() -> DisplayModel {
        DisplayModel(locate: current, open: { _ in
            self.opens += 1
            return self.panel
        }, capture: { _ in nil })
    }
}
