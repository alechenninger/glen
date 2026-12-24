import AppKit
import Carbon.HIToolbox
import Testing
@testable import Glen

@Test func switchShortcutUsesTheRecordedKeyAndModifiers() throws {
    let shortcut = try #require(SwitchShortcut(keyCode: 40, key: "k",
                                               flags: [.control, .option, .command, .capsLock]))
    #expect(shortcut.title == "⌃⌥⌘K")
    #expect(shortcut.carbonModifiers == UInt32(controlKey | optionKey | cmdKey))
    #expect(shortcut.keyCode == 40)
    #expect(SwitchShortcut(settings: shortcut.settings) == shortcut)
    let another = try #require(SwitchShortcut(keyCode: 19, key: "2", flags: [.command, .shift]))
    #expect(another.title == "⇧⌘2")
    #expect(another.carbonModifiers == UInt32(shiftKey | cmdKey))
}

@Test func recordedShortcutSurvivesPropertyListStorage() throws {
    let shortcut = try #require(SwitchShortcut(keyCode: 40, key: "k", flags: [.control, .option, .command]))
    let data = try PropertyListSerialization.data(fromPropertyList: shortcut.settings, format: .binary, options: 0)
    let stored = try PropertyListSerialization.propertyList(from: data, format: nil)
    #expect(SwitchShortcut(settings: stored as? [String: Any]) == shortcut)
}

@Test func neverRegisterPlainKeysOrMalformedShortcutPreferences() {
    for flags: NSEvent.ModifierFlags in [[], .command, .shift, [.option, .shift], [.control, .capsLock]] {
        #expect(SwitchShortcut(keyCode: 40, key: "k", flags: flags) == nil)
    }
    for key in ["", "abc", "\r", "\u{1b}", " "] {
        #expect(SwitchShortcut(keyCode: 40, key: key, flags: [.command, .control]) == nil)
    }
    #expect(SwitchShortcut(settings: nil) == nil)
    #expect(SwitchShortcut(settings: ["code": 40, "key": "k", "flags": 0]) == nil)
    #expect(SwitchShortcut(settings: ["code": -1, "key": "k", "flags": 0xff0000]) == nil)
}

@MainActor @Test func shortcutSettingsAreAvailableEvenWithoutTheDell() throws {
    _ = NSApplication.shared
    let controller = StatusMenu(display: DisplayModel(locate: { nil }))
    let menu = controller.menu
    controller.menuWillOpen(menu)
    let item = try #require(menu.item(withTitle: "Input Source"))
    let settings = try #require(item.submenu?.item(withTitle: "Switch Computer Shortcut…"))
    #expect(item.isEnabled && settings.isEnabled)
    #expect(settings.action != nil && settings.view == nil)
    #expect(settings.subtitle == "Off")
    controller.menuDidClose(menu)
}
