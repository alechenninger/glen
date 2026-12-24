import AppKit
import Testing
@testable import Glen

private let dell = DesktopDisplay(id: 5, vendor: 0x10ac, model: 0x42b0, serial: 0x1234abcd, active: true, asleep: false)
private let dp = DesktopDisplay(id: 6, vendor: 0x10ac, model: 0x42ac, serial: dell.serial, active: true, asleep: false)
// Screen Sharing on this Mac leaves the Thunderbolt device attached and replaces the desktop.
private let virtual = DesktopDisplay(id: 43, vendor: 0x6161706c, model: 0x1234, serial: 0, active: true, asleep: false)

@Test func recognizesMiniDisplayPortAndThunderboltWithoutConfusingTheirServices() throws {
    let builtIn = DesktopDisplay(id: 1, vendor: 0x0610, model: 0x1234, serial: 0, active: true, asleep: false)
    #expect(DesktopDisplay.dell(in: [builtIn, dp]) == dp)
    #expect(DesktopDisplay.dell(in: [builtIn, dell]) == dell)
    #expect(DesktopDisplay.dell(in: [dp, dell]) == nil)

    var bytes = displayBytes()
    bytes[10] = 0xac
    bytes[127] = 0 &- bytes.prefix(127).reduce(0, &+)
    let identity = try DisplayIdentity(bytes)
    #expect(dp.matches(identity))
    #expect(!dell.matches(identity))
    #expect(try !dp.matches(DisplayIdentity(displayBytes())))
    bytes[127] ^= 1
    #expect(throws: BridgeError.self) { try DisplayIdentity(bytes) }
}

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

@MainActor @Test func switchRetiresSlidersEvenWhenMacOSStillSeesTheDell() async throws {
    let desktop = Desktop([dell])
    let model = desktop.model()
    await model.connect()
    let brightness = try #require(model.brightness)
    let contrast = try #require(model.contrast)
    brightness.change(90)
    contrast.change(82)
    let result = try await model.switchInput(.select(.displayPort))
    #expect(result == .requested(.displayPort))
    #expect(!model.switching)
    #expect(model.input == nil && model.brightness == nil && model.contrast == nil)
    try await brightness.refresh()
    try await contrast.refresh()
    #expect(await desktop.panel.writes.isEmpty)
    #expect(await desktop.panel.contrastWrites.isEmpty)
    #expect(await desktop.panel.inputPackets == [DDC.select(.displayPort), DDC.select(.displayPort)])
    await desktop.panel.joystick(35)
    await model.connect()
    #expect(model.brightness?.level == 35)
    #expect(desktop.opens == 2)
}

@MainActor @Test func shortcutCanSwitchWithMenuClosedAndRejectsInactiveOrStaleSources() async throws {
    let desktop = Desktop([dell])
    let model = desktop.model()
    let result = try await model.switchInput(.switchComputer)
    #expect(result == .requested(.displayPort))
    #expect(await desktop.panel.reads.isEmpty)
    await model.connect()
    await desktop.panel.joystickInput(0x1111)
    await #expect(throws: BridgeError.self) { try await model.switchInput(.switchComputer) }
    #expect(!model.switching)
    desktop.screens = [virtual]
    await #expect(throws: BridgeError.self) { try await model.switchInput(.switchComputer) }
    #expect(model.inactive)
    #expect(await desktop.panel.inputPackets.count == 2)
}

@MainActor @Test func changingScreensDuringSwitchDiscoveryPreventsTheCommand() async {
    let desktop = Desktop([dell])
    let model = DisplayModel(locate: desktop.current, open: { _ in
        desktop.screens = []
        return desktop.panel
    })
    await #expect(throws: BridgeError.self) { try await model.switchInput(.switchComputer) }
    #expect(await desktop.panel.inputPackets.isEmpty)
    #expect(!model.switching && model.inactive)
}

@MainActor @Test func shortcutWhileLocalDisplaySleepsIsNotReplayedOnWake() async throws {
    var sleeping = dp
    sleeping.asleep = true
    let desktop = Desktop([sleeping])
    let model = desktop.model()
    await #expect(throws: BridgeError.self) { try await model.switchInput(.switchComputer) }
    #expect(desktop.opens == 0)
    desktop.screens = [dp]
    await model.connect()
    #expect(model.input?.source == .displayPort)
    #expect(await desktop.panel.inputPackets.isEmpty)
    let result = try await model.switchInput(.switchComputer)
    #expect(result == .requested(.thunderbolt))
    #expect(await desktop.panel.inputPackets == [DDC.select(.thunderbolt)])
}

@MainActor @Test func inputSubmenuShowsCurrentSourceAndDoesNotResizeTheRoot() async throws {
    _ = NSApplication.shared
    let desktop = Desktop([dell])
    let model = desktop.model()
    let controller = StatusMenu(display: model)
    let root = controller.menu
    let initial = root.size
    let item = try #require(root.item(withTitle: "Input Source"))
    let inputs = try #require(item.submenu)
    let dp = try #require(inputs.item(withTitle: "Mini DisplayPort"))
    let tb = try #require(inputs.item(withTitle: "Thunderbolt"))
    #expect(!dp.isEnabled && !tb.isEnabled)
    await model.connect()
    #expect(tb.state == .on && !tb.isEnabled)
    #expect(dp.state == .off && dp.isEnabled)
    #expect(dp.view == nil && dp.action != nil)
    #expect(root.size == initial)
    await desktop.panel.joystickInput(0x1910)
    await model.poll(includeContrast: false)
    #expect(item.subtitle == "Mini DisplayPort")
    #expect(dp.state == .on && !dp.isEnabled)
    #expect(tb.state == .off && tb.isEnabled)
    await desktop.panel.joystickInput(0x1111)
    await model.connect()
    #expect(item.subtitle == "Unknown · 0x1111")
    #expect(dp.state == .off && tb.state == .off)
    #expect(!dp.isEnabled && !tb.isEnabled)
    desktop.screens = []
    model.updateAvailability()
    #expect(!dp.isEnabled && !tb.isEnabled)
    #expect(root.size == initial)
}

@MainActor @Test func joystickSwitchUpdatesTheMenuWithoutACoreGraphicsNotification() async throws {
    _ = NSApplication.shared
    let desktop = Desktop([dp])
    let model = desktop.model()
    let controller = StatusMenu(display: model)
    let item = try #require(controller.menu.item(withTitle: "Input Source"))
    let sources = try #require(item.submenu)
    let displayPort = try #require(sources.item(withTitle: "Mini DisplayPort"))
    let thunderbolt = try #require(sources.item(withTitle: "Thunderbolt"))
    await model.connect()
    #expect(displayPort.state == .on && thunderbolt.isEnabled)
    await desktop.panel.joystickInput(0x1019)
    await model.poll(includeContrast: false)
    #expect(item.subtitle == "Thunderbolt")
    #expect(thunderbolt.state == .on && displayPort.isEnabled)
    #expect(await desktop.panel.inputPackets.isEmpty)
}

@MainActor @Test func inputWorksIndependentlyOfBrightness() async throws {
    let desktop = Desktop([dp])
    let model = desktop.model()
    await desktop.panel.disableBrightness()
    await model.connect()
    #expect(model.problem != nil && model.brightness == nil)
    #expect(model.input?.source == .displayPort)
    await desktop.panel.joystickInput(0x1019)
    await model.poll(includeContrast: false)
    #expect(model.input?.source == .thunderbolt)
    let result = try await model.switchInput(.select(.displayPort))
    #expect(result == .requested(.displayPort))
}

@MainActor @Test func usbWatchLeavesInputSwitchingAvailableButMarksStaleStatus() async throws {
    _ = NSApplication.shared
    let desktop = Desktop([dell])
    let model = desktop.model()
    let watch = USBWatch()
    let controller = StatusMenu(display: model, watch: watch)
    await model.connect()
    let source = try #require(controller.menu.item(withTitle: "Input Source"))
    watch.setEnabled(true)
    controller.menuWillOpen(controller.menu)
    #expect(source.subtitle?.contains("paused") == true)
    #expect(source.submenu?.item(withTitle: "Mini DisplayPort")?.isEnabled == true)
    controller.menuDidClose(controller.menu)
    watch.setEnabled(false)
    #expect(source.subtitle == "Thunderbolt")
}

@MainActor @Test func inputSelectionOutlivesDismissalAndCoalescesOverlappingShortcut() async throws {
    _ = NSApplication.shared
    let desktop = Desktop([dell])
    let model = desktop.model()
    let controller = StatusMenu(display: model)
    await model.connect()
    let root = controller.menu
    let sources = try #require(root.item(withTitle: "Input Source")?.submenu)
    let dp = try #require(sources.item(withTitle: "Mini DisplayPort"))
    sources.performActionForItem(at: sources.index(of: dp))
    let pending = try #require(controller.switchTask)
    controller.shortcut.onRelease()
    controller.menuDidClose(root)
    await pending.value
    #expect(!pending.isCancelled && controller.switchTask == nil)
    #expect(await desktop.panel.inputPackets == [DDC.select(.displayPort), DDC.select(.displayPort)])
    #expect(!dp.isEnabled)
}

@MainActor @Test func openingTheMenuDuringASwitchDefersTheNewReadUntilCompletion() async throws {
    _ = NSApplication.shared
    let desktop = Desktop([dp])
    let model = desktop.model()
    let controller = StatusMenu(display: model)
    let root = controller.menu
    controller.shortcut.onRelease()
    let pending = try #require(controller.switchTask)
    // Reopen before the shortcut's task has had a chance to run. A manual
    // refresh replaces the polling task with a single, awaitable read.
    controller.menuWillOpen(root)
    let poll = controller.displayTask
    root.performActionForItem(at: root.indexOfItem(withTitle: "Refresh Display"))
    let refresh = controller.displayTask
    await pending.value
    #expect(poll?.isCancelled == true)
    await refresh?.value
    #expect(model.input?.source == .displayPort)
    #expect(await desktop.panel.inputPackets == [DDC.select(.thunderbolt)])
    #expect(await desktop.panel.reads == [.brightness, .input, .contrast, .firmware])
    controller.menuDidClose(root)
}

@MainActor @Test func closingTheReopenedMenuCancelsOnlyItsDeferredRead() async throws {
    _ = NSApplication.shared
    let desktop = Desktop([dp])
    let controller = StatusMenu(display: desktop.model())
    controller.shortcut.onRelease()
    let pending = try #require(controller.switchTask)
    controller.menuWillOpen(controller.menu)
    let poll = try #require(controller.displayTask)
    controller.menuDidClose(controller.menu)
    await pending.value
    await poll.value
    #expect(poll.isCancelled && !pending.isCancelled)
    #expect(await desktop.panel.inputPackets == [DDC.select(.thunderbolt)])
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
    let panel: MemoryPanel
    var screens: [DesktopDisplay]
    var opens = 0

    init(_ screens: [DesktopDisplay]) {
        self.screens = screens
        let connection = screens.lazy.compactMap { DisplayConnection(rawValue: $0.model) }.first
        panel = MemoryPanel(local: connection ?? .thunderbolt)
    }

    func current() -> DesktopDisplay? { DesktopDisplay.dell(in: screens) }

    func model() -> DisplayModel {
        DisplayModel(locate: current, open: { _ in
            self.opens += 1
            return self.panel
        }, capture: { _ in nil })
    }
}
