import AppKit
import Combine
import SwiftUI

/// Direct hardware control for builds without the virtual HID capability.
@MainActor
enum MenuApp {
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let controller = StatusMenu()
        controller.shortcut.restore()
        controller.presence.restore()
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.image = statusIcon
        item.button?.toolTip = "Glen"
        item.menu = controller.menu

        // NSMenu's delegate and its action targets are weak.
        withExtendedLifetime((controller, item)) { app.run() }
    }
}

/// AppKit owns placement, keyboard navigation, highlighting and dismissal.
/// Keep the root's geometry independent of submenus and asynchronous reads.
@MainActor
final class StatusMenu: NSObject, NSMenuDelegate {
    let menu = NSMenu(title: "Glen")
    let shortcut = ShortcutSettings()
    let presence: PresenceControl
    private let inputs = NSMenu(title: "Input Source")
    private let picture = NSMenu(title: "Picture & Display")
    private let camera = NSMenu(title: "Webcam")
    private let display: DisplayModel
    private let webcam: WebcamModel
    // An explicitly started USB watch can outlive the menu bar popover.
    private let watch: USBWatch
    private(set) var displayTask: Task<Void, Never>?
    private(set) var switchTask: Task<Void, Never>?
    private var subscriptions = Set<AnyCancellable>()
    private var showingMenu = false
    private var showingPicture = false
    private var showingCamera = false

    init(display: DisplayModel = DisplayModel(), webcam: WebcamModel = WebcamModel(),
         watch: USBWatch = USBWatch(), presence: PresenceControl = PresenceControl()) {
        self.display = display
        self.webcam = webcam
        self.watch = watch
        self.presence = presence
        super.init()
        for list in [menu, inputs, picture, camera] {
            list.autoenablesItems = false
            list.delegate = self
        }
        // Pause automatic hardware reads even if the watch starts mid-read.
        watch.$started.sink { [weak self] start in
            guard let self else { return }
            if start != nil {
                displayTask?.cancel()
                webcam.cancelRead()
            } else if showingCamera && webcam.settings == nil {
                webcam.refresh()
            }
        }.store(in: &subscriptions)

        menu.addItem(hosted("Glen", height: 44, content: DisplayHeader(display: display)))
        menu.addItem(.separator())
        menu.addItem(hosted("Brightness", height: 56, content: DisplayControls(display: display, watch: watch)))
        menu.addItem(.separator())
        addSubmenu(inputs)
        addSubmenu(picture)
        addSubmenu(camera)
        menu.addItem(.separator())
        command("Refresh Display", key: "r", action: #selector(refresh))
        command("Displays Settings…", key: ",", action: #selector(openSettings))
        menu.addItem(.separator())
        command("Quit Glen", key: "q", action: #selector(quit))

        for source in DisplayConnection.allCases {
            let item = inputs.addItem(withTitle: source.name, action: #selector(selectInput), keyEquivalent: "")
            item.target = self
            item.representedObject = source
        }
        inputs.addItem(.separator())
        inputs.addItem(shortcut.item)
        shortcut.onRelease = { [weak self] in self?.switchInput(.switchComputer) }
        display.$input.combineLatest(display.$inactive, display.$loading, display.$switching)
            .combineLatest(watch.$started)
            .sink { [weak self] state, started in
                let (input, inactive, loading, switching) = state
                self?.updateInputs(input, inactive: inactive, loading: loading,
                                   switching: switching, paused: started != nil)
            }.store(in: &subscriptions)

        picture.addItem(hosted("Contrast and display details", height: 175,
                               content: PictureControls(display: display)))
        camera.addItem(hosted("Webcam controls", content: WebcamSection(model: webcam, watch: watch,
                                                                       presence: presence)))

        NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)
            .sink { [weak presence] _ in presence?.stop() }
            .store(in: &subscriptions)

        display.$inactive.sink { [weak self] inactive in
            guard let self else { return }
            menu.item(withTitle: picture.title)?.isEnabled = !inactive
        }.store(in: &subscriptions)
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .sink { [weak self] _ in
                guard let self, display.updateAvailability() else { return }
                displayTask?.cancel()
                if showingMenu && watch.started == nil { loadDisplay(poll: true) }
            }.store(in: &subscriptions)
    }

    func menuWillOpen(_ menu: NSMenu) {
        if menu === self.menu {
            showingMenu = true
            display.updateAvailability()
            if watch.started == nil { loadDisplay(poll: true) }
        } else if menu === picture {
            showingPicture = true
        } else if menu === camera && !showingCamera {
            showingCamera = true
            if watch.started == nil { webcam.refresh() }
        }
    }

    func menuDidClose(_ menu: NSMenu) {
        if menu === self.menu {
            showingMenu = false
            displayTask?.cancel()
            displayTask = nil
        }
        if menu === picture || menu === self.menu { showingPicture = false }
        if menu === camera || menu === self.menu {
            showingCamera = false
            webcam.cancelRead()
        }
    }

    private func addSubmenu(_ child: NSMenu) {
        let item = menu.addItem(withTitle: child.title, action: nil, keyEquivalent: "")
        item.submenu = child
    }

    private func command(_ title: String, key: String, action: Selector) {
        let item = menu.addItem(withTitle: title, action: action, keyEquivalent: key)
        item.target = self
        #if compiler(>=6.4)
        if #available(macOS 27, *) {
            // Keep the system-supplied Settings glyph from indenting just one row.
            item.preferredImageVisibility = .hidden
        }
        #endif
    }

    /// Only the webcam's manual controls and diagnostics can change height.
    /// Size their menu item to its content, never the window hosting it.
    private func hosted<Content: View>(_ title: String, height: CGFloat? = nil,
                                       content: Content) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        let width: CGFloat = 274
        let view = NSHostingView(rootView: content
            .padding(.horizontal, 15)
            .frame(width: width, height: height)
            .fixedSize(horizontal: false, vertical: true)
            .environment(\.controlActiveState, .key)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { [weak item] measured in
                guard height == nil, let view = item?.view, measured > 0 else { return }
                let size = NSSize(width: view.frame.width, height: ceil(measured))
                if view.frame.size != size { view.setFrameSize(size) }
            })
        // Disabling automatic sizing also clears the hosting view’s fitting size.
        let initialHeight = height ?? ceil(view.fittingSize.height)
        view.sizingOptions = []
        view.frame = NSRect(x: 0, y: 0, width: width, height: initialHeight)
        view.autoresizingMask = [.width]
        item.view = view
        return item
    }

    private func loadDisplay(poll: Bool) {
        displayTask?.cancel()
        displayTask = Task { [weak self, display, switchTask] in
            // A user can reopen the menu while the previous selection is
            // still in flight. Defer that new read until the old link retires.
            await switchTask?.value
            guard !Task.isCancelled else { return }
            await display.connect()
            // A separately submitted write finishes even if the user clicks away
            // immediately. Only the read loop belongs to this menu session.
            while poll && !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(2)) } catch { return }
                await display.poll(includeContrast: self?.showingPicture == true)
            }
        }
    }

    private func updateInputs(_ input: VideoInput?, inactive: Bool, loading: Bool, switching: Bool, paused: Bool) {
        let item = menu.item(withTitle: inputs.title)
        if switching { item?.subtitle = "Switching…" }
        else if inactive { item?.subtitle = "Display inactive" }
        else if paused { item?.subtitle = input.map { "\($0.name) · Refresh paused" } ?? "Refresh paused" }
        else { item?.subtitle = input?.menuTitle ?? (loading ? "Reading…" : "Unavailable") }
        item?.toolTip = input?.rawCode
        for choice in inputs.items {
            guard let source = choice.representedObject as? DisplayConnection else { continue }
            choice.state = input?.source == source ? .on : .off
            choice.isEnabled = !inactive && !switching && choice.state == .off &&
                input?.matches(display.connection) == true
        }
    }

    @objc private func selectInput(_ sender: NSMenuItem) {
        guard sender.isEnabled, let destination = sender.representedObject as? DisplayConnection else { return }
        switchInput(.select(destination))
    }

    private func switchInput(_ command: InputCommand) {
        guard switchTask == nil else { return }
        if showingMenu { menu.cancelTracking() }
        displayTask?.cancel()
        webcam.cancelRead()
        // The menu closes when an item is chosen. Only polling belongs to
        // that menu session, so keep this command alive through dismissal.
        switchTask = Task { [weak self, display] in
            do {
                _ = try await display.switchInput(command)
            } catch {
                let alert = NSAlert()
                alert.messageText = "Couldn’t switch the Dell input"
                alert.informativeText = error.localizedDescription
                NSApp.activate()
                alert.runModal()
            }
            self?.switchTask = nil
        }
    }

    @objc private func refresh() {
        loadDisplay(poll: false)
    }

    @objc private func openSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Displays-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func quit() { NSApp.terminate(nil) }
}
