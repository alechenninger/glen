import AppKit
import SwiftUI
import Testing
@testable import Glen

@MainActor
@Test func menuIdentifiesGlenAndTheSupportedModel() {
    _ = NSApplication.shared
    let controller = StatusMenu()
    #expect(controller.menu.title == "Glen")
    #expect(controller.menu.items.first?.title == "Glen")
    #expect(DisplayModel().subtitle == "U3224KB")
}

@MainActor
@Test func displayHeaderFitsTwoLinesWithRoomForVerticalPadding() throws {
    _ = NSApplication.shared
    let controller = StatusMenu()
    let row = try #require(controller.menu.items.first?.view)
    let content = NSHostingView(rootView: DisplayHeader(display: DisplayModel()))
    #expect(row.frame.height <= 44)
    #expect(content.fittingSize.height + 8 <= row.frame.height)
}

@MainActor
@Test func menuBarUsesATemplateForLightAndDarkAppearances() {
    _ = NSApplication.shared
    let icon = MenuApp.statusIcon
    #expect(icon.isTemplate)
    #expect(icon.accessibilityDescription == "Glen")
    #expect(icon.size.height <= NSStatusBar.system.thickness)
    #expect(icon.tiffRepresentation != nil)
}

@MainActor
@Test func expandingAndClosingControlsDoesNotResizeTheStatusMenu() throws {
    _ = NSApplication.shared
    let controller = StatusMenu()
    let root = controller.menu
    let initial = root.size
    #expect(initial.width > 200)
    #expect(initial.height > 100)
    let picture = try #require(root.item(withTitle: "Picture & Display")?.submenu)
    let webcam = try #require(root.item(withTitle: "Webcam")?.submenu)
    #expect(picture !== webcam)

    // Simulate the taller child changing size while open, then being dismissed.
    // Both actions used to move the status window down from its menu bar icon.
    for child in [picture, webcam, picture] {
        let controls = try #require(child.items.compactMap(\.view).first)
        let normal = controls.frame.size
        controls.setFrameSize(NSSize(width: normal.width, height: normal.height + 140))
        #expect(root.size == initial)
        controls.setFrameSize(normal)
        controller.menuDidClose(child)
        #expect(root.size == initial)
    }
    controller.menuDidClose(root)
    #expect(root.size == initial)
}

@MainActor
@Test func commandsKeepSystemHighlightingAndShortcuts() throws {
    _ = NSApplication.shared
    let controller = StatusMenu()
    let root = controller.menu
    for (title, key) in [("Refresh Display", "r"), ("Displays Settings…", ","), ("Quit Glen", "q")] {
        let item = try #require(root.item(withTitle: title))
        #expect(item.view == nil)
        #expect(item.isEnabled)
        #expect(item.action != nil)
        #expect(item.keyEquivalent == key)
        #expect(item.keyEquivalentModifierMask == .command)
    }
    for title in ["Picture & Display", "Webcam"] {
        let item = try #require(root.item(withTitle: title))
        #expect(item.isEnabled)
        #expect(item.view == nil)
        #expect(item.submenu != nil)
    }
}

@MainActor
@Test func openingWebcamLoadsOnlyTheSubmenuAndReadsAgainOnReopen() async throws {
    _ = NSApplication.shared
    let camera = MemoryWebcam()
    let model = WebcamModel(webcam: camera)
    let controller = StatusMenu(display: DisplayModel(locate: { nil }), webcam: model)
    let root = controller.menu
    let submenu = try #require(root.item(withTitle: "Webcam")?.submenu)
    controller.menuWillOpen(root)
    controller.menuWillOpen(try #require(root.item(withTitle: "Picture & Display")?.submenu))
    #expect(model.readTask == nil)
    #expect(submenu.delegate === controller)
    controller.menuWillOpen(submenu)
    #expect(model.busy)
    await model.readTask?.value
    #expect(!model.busy)
    #expect(model.settings?[.zoom]?.current == 100)
    controller.menuWillOpen(submenu)
    #expect(model.readTask == nil)
    #expect(await camera.reads == 1)
    controller.menuDidClose(submenu)
    await camera.setZoom(120)
    controller.menuWillOpen(submenu)
    await model.readTask?.value
    #expect(model.settings?[.zoom]?.current == 120)
    #expect(await camera.reads == 2)
    #expect(await camera.writes == 0)
    controller.menuDidClose(root)
}

@MainActor
@Test func watchSuppressesAutomaticReadsAndKeepsManualRefresh() async throws {
    _ = NSApplication.shared
    let camera = MemoryWebcam()
    let model = WebcamModel(webcam: camera)
    let watch = USBWatch()
    let controller = StatusMenu(webcam: model, watch: watch)
    let submenu = try #require(controller.menu.item(withTitle: "Webcam")?.submenu)
    controller.menuWillOpen(submenu)
    let pending = try #require(model.readTask)
    watch.setEnabled(true)
    #expect(pending.isCancelled)
    controller.menuDidClose(submenu)
    controller.menuWillOpen(submenu)
    #expect(model.readTask == nil)
    model.refresh()
    let manual = try #require(model.readTask)
    // Stop before yielding so this test never samples the physical USB registry.
    watch.setEnabled(false)
    await pending.value
    await manual.value
    #expect(await camera.reads == 1)
    #expect(model.settings != nil)
    controller.menuDidClose(submenu)
}

@MainActor
@Test func stoppingWatchResumesAnInterruptedWebcamLoadOnlyWhileOpen() async throws {
    _ = NSApplication.shared
    let camera = MemoryWebcam()
    let model = WebcamModel(webcam: camera)
    let watch = USBWatch()
    let controller = StatusMenu(webcam: model, watch: watch)
    let submenu = try #require(controller.menu.item(withTitle: "Webcam")?.submenu)
    controller.menuWillOpen(submenu)
    watch.setEnabled(true)
    #expect(model.readTask == nil)
    watch.setEnabled(false)
    let resumed = try #require(model.readTask)
    await resumed.value
    #expect(model.settings != nil)
    #expect(await camera.reads == 1)
    controller.menuDidClose(controller.menu)
    watch.setEnabled(true)
    watch.setEnabled(false)
    #expect(model.readTask == nil)
}

@MainActor
@Test func closingAndReopeningWebcamDiscardsAQueuedRead() async throws {
    _ = NSApplication.shared
    let camera = MemoryWebcam()
    let model = WebcamModel(webcam: camera)
    let controller = StatusMenu(webcam: model)
    let submenu = try #require(controller.menu.item(withTitle: "Webcam")?.submenu)
    controller.menuWillOpen(submenu)
    let previous = try #require(model.readTask)
    controller.menuDidClose(submenu)
    controller.menuWillOpen(submenu)
    let current = try #require(model.readTask)
    await previous.value
    await current.value
    #expect(previous.isCancelled)
    #expect(await camera.reads == 1)
    #expect(model.issue == nil)
    #expect(model.settings != nil)
    controller.menuDidClose(controller.menu)
}
