import AppKit
import Carbon.HIToolbox

/// Only deliberate chords can move the keyboard to another computer.
struct SwitchShortcut: Equatable {
    let keyCode: UInt16
    private let key: String
    private let flags: NSEvent.ModifierFlags

    init?(keyCode: UInt16, key: String, flags: NSEvent.ModifierFlags) {
        let flags = flags.intersection([.control, .option, .shift, .command])
        guard keyCode < 128, key.count == 1, let character = key.first,
              character.isLetter || character.isNumber,
              flags.contains(.control) || flags.contains(.command),
              flags.rawValue.nonzeroBitCount >= 2 else { return nil }
        self.keyCode = keyCode
        self.key = key
        self.flags = flags
    }

    init?(settings: [String: Any]?) {
        guard let code = settings?["code"] as? UInt16, let key = settings?["key"] as? String,
              let flags = settings?["flags"] as? UInt else { return nil }
        self.init(keyCode: code, key: key, flags: .init(rawValue: flags))
    }

    var settings: [String: Any] { ["code": keyCode, "key": key, "flags": flags.rawValue] }

    var title: String {
        (flags.contains(.control) ? "⌃" : "") + (flags.contains(.option) ? "⌥" : "") +
        (flags.contains(.shift) ? "⇧" : "") + (flags.contains(.command) ? "⌘" : "") + key.uppercased()
    }

    var carbonModifiers: UInt32 {
        var result: UInt32 = 0
        if flags.contains(.control) { result |= UInt32(controlKey) }
        if flags.contains(.option) { result |= UInt32(optionKey) }
        if flags.contains(.shift) { result |= UInt32(shiftKey) }
        if flags.contains(.command) { result |= UInt32(cmdKey) }
        return result
    }
}

/// Register just the chosen chord. Receiving its release avoids auto-repeat
/// and lets the originating Mac handle key-up before the USB bus moves.
final class GlobalShortcut {
    let shortcut: SwitchShortcut
    private let action: @MainActor () -> Void
    private var registration: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private static let signature: OSType = 0x476c656e // Glen

    @MainActor init(_ shortcut: SwitchShortcut, action: @escaping @MainActor () -> Void) throws {
        self.shortcut = shortcut
        self.action = action
        let target = GetApplicationEventTarget()
        let id = EventHotKeyID(signature: Self.signature, id: UInt32(shortcut.keyCode) | shortcut.carbonModifiers)
        guard RegisterEventHotKey(UInt32(shortcut.keyCode), shortcut.carbonModifiers, id, target,
                                  OptionBits(kEventHotKeyExclusive), &registration) == noErr else {
            throw BridgeError("Couldn’t register \(shortcut.title). Try a different shortcut.")
        }
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased))
        let result = InstallEventHandler(target, { _, event, context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            var id = EventHotKeyID()
            let status = GetEventParameter(event, EventParamName(kEventParamDirectObject),
                                           EventParamType(typeEventHotKeyID), nil,
                                           MemoryLayout<EventHotKeyID>.size, nil, &id)
            guard status == noErr, id.signature == GlobalShortcut.signature else { return OSStatus(eventNotHandledErr) }
            let owner = Unmanaged<GlobalShortcut>.fromOpaque(context).takeUnretainedValue()
            guard id.id == UInt32(owner.shortcut.keyCode) | owner.shortcut.carbonModifiers else {
                return OSStatus(eventNotHandledErr)
            }
            MainActor.assumeIsolated { owner.action() }
            return noErr
        }, 1, &eventType, Unmanaged.passUnretained(self).toOpaque(), &handler)
        guard result == noErr else { throw BridgeError("Couldn’t install the shortcut handler.") }
    }

    deinit {
        if let handler { RemoveEventHandler(handler) }
        if let registration { UnregisterEventHotKey(registration) }
    }
}

@MainActor
final class ShortcutSettings: NSObject {
    let item = NSMenuItem(title: "Switch Computer Shortcut…", action: nil, keyEquivalent: "")
    var onRelease: () -> Void = {}
    private let defaults: UserDefaults
    private let preference = "SwitchComputerShortcut"
    private var registration: GlobalShortcut?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        super.init()
        item.subtitle = "Off"
        item.target = self
        item.action = #selector(record)
    }

    func restore() {
        guard let saved = SwitchShortcut(settings: defaults.dictionary(forKey: preference)) else { return }
        do { try register(saved) }
        catch { item.subtitle = "\(saved.title) unavailable" }
    }

    func apply(_ shortcut: SwitchShortcut?) throws {
        if let shortcut {
            try register(shortcut)
            defaults.set(shortcut.settings, forKey: preference)
        } else {
            registration = nil
            defaults.removeObject(forKey: preference)
            item.subtitle = "Off"
        }
    }

    private func register(_ shortcut: SwitchShortcut) throws {
        guard registration?.shortcut != shortcut else { return }
        // Replace the previous registration only after the new one succeeds.
        registration = try GlobalShortcut(shortcut) { [weak self] in
            guard NSApp.modalWindow == nil else { return }
            self?.onRelease()
        }
        item.subtitle = shortcut.title
    }

    @objc private func record() {
        let alert = NSAlert()
        alert.messageText = "Switch Computer Shortcut"
        alert.informativeText = "Press a letter or number with at least two modifiers, including Control or Command. The shortcut switches the Dell between Mini DisplayPort and Thunderbolt."
        let save = alert.addButton(withTitle: "Save")
        save.isEnabled = false
        alert.addButton(withTitle: "Cancel")
        if defaults.object(forKey: preference) != nil { alert.addButton(withTitle: "Turn Off") }
        let label = NSTextField(labelWithString: "Press shortcut…")
        label.alignment = .center
        label.font = .systemFont(ofSize: 17, weight: .medium)
        label.frame.size = NSSize(width: 280, height: 28)
        alert.accessoryView = label

        var choice: SwitchShortcut?
        // Capture only this dialog's keystrokes. Leave Escape, Return and
        // Tab to AppKit for dismissal, confirmation and focus navigation.
        let monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard event.window === alert.window, ![36, 48, 53].contains(event.keyCode) else { return event }
            guard !event.isARepeat else { return nil }
            choice = SwitchShortcut(keyCode: event.keyCode, key: event.characters(byApplyingModifiers: []) ?? "",
                                    flags: event.modifierFlags)
            label.stringValue = choice?.title ?? "Try another combination"
            save.isEnabled = choice != nil
            return nil
        }
        NSApp.activate()
        let response = alert.runModal()
        if let monitor { NSEvent.removeMonitor(monitor) }
        do {
            if response == .alertFirstButtonReturn, let choice { try apply(choice) }
            if response == .alertThirdButtonReturn { try apply(nil) }
        } catch {
            NSAlert(error: error).runModal()
        }
    }
}
