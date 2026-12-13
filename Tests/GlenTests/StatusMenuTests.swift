import AppKit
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
@Test func openingWebcamNeverRefreshesTheUSBControls() throws {
    _ = NSApplication.shared
    let controller = StatusMenu()
    let submenu = try #require(controller.menu.item(withTitle: "Webcam")?.submenu)
    // The control endpoint is opened only by the explicit load and edit actions.
    #expect(submenu.delegate == nil)
}
