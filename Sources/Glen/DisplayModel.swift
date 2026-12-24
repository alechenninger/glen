import Combine
import Foundation

@MainActor
final class DisplayModel: ObservableObject {
    @Published private(set) var inactive = false
    @Published private(set) var loading = true
    @Published private(set) var switching = false
    @Published private(set) var brightness: LevelRelay?
    @Published private(set) var contrast: LevelRelay?
    @Published private(set) var input: VideoInput?
    @Published private(set) var snapshot: DisplaySnapshot?
    @Published private(set) var firmware: Int?
    @Published private(set) var problem: String?
    private var target: DesktopDisplay?
    private var panel: (any PicturePanel)?
    private var generation = 0
    private let locate: () -> DesktopDisplay?
    private let open: (DesktopDisplay) async throws -> any PicturePanel
    private let capture: (DesktopDisplay) -> DisplaySnapshot?

    init(locate: @escaping () -> DesktopDisplay? = DesktopDisplay.currentDell,
         open: @escaping (DesktopDisplay) async throws -> any PicturePanel = { try await Monitor.forDesktop($0) },
         capture: @escaping (DesktopDisplay) -> DisplaySnapshot? = { try? DisplaySnapshot.capture($0.id) }) {
        self.locate = locate
        self.open = open
        self.capture = capture
    }

    var subtitle: String {
        guard let snapshot else { return "U3224KB" }
        let resolution = snapshot.pixelsWide == 6144 && snapshot.pixelsHigh == 3456
            ? "6K" : "\(snapshot.pixelsWide) × \(snapshot.pixelsHigh)"
        return "U3224KB  ·  \(resolution) at \(refreshRate)"
    }

    var refreshRate: String {
        let rate = Double(snapshot?.milliHz ?? 0) / 1000
        return rate > 0 ? rate.formatted(.number.precision(.fractionLength(0...2))) + " Hz" : "Variable"
    }

    var connection: DisplayConnection? {
        target.flatMap { DisplayConnection(rawValue: $0.model) }
    }

    /// Run synchronously before presenting cached controls, even if the USB
    /// watch has suspended hardware polling. This only consults Core Graphics.
    @discardableResult
    func updateAvailability() -> Bool {
        let next = locate()
        guard target != next || inactive != (next == nil) else { return false }
        clearControls()
        target = next
        inactive = next == nil
        loading = next != nil
        problem = nil
        return true
    }

    func connect() async {
        updateAvailability()
        guard !switching, let target else { return }
        let session = generation
        loading = true
        defer { if !Task.isCancelled && session == generation { loading = false } }
        problem = nil
        let monitor: any PicturePanel
        if let panel {
            monitor = panel
        } else {
            do {
                monitor = try await open(target)
            } catch {
                guard stillUsing(session) else { return }
                problem = error.localizedDescription
                return
            }
            guard stillUsing(session) else { return }
            panel = monitor
        }
        do {
            let value = try await monitor.read(.brightness)
            guard stillUsing(session) else { return }
            brightness = LevelRelay(panel: monitor, feature: .brightness, level: value)
        } catch {
            guard stillUsing(session) else { return }
            brightness?.invalidate()
            brightness = nil
            problem = error.localizedDescription
        }
        snapshot = capture(target)
        // Optional reads must not keep the user from adjusting brightness.
        // A failed brightness query also mustn't prevent switching inputs.
        let code = try? await monitor.read(.input)
        guard stillUsing(session) else { return }
        input = code.map(VideoInput.init)
        let level = try? await monitor.read(.contrast)
        guard stillUsing(session) else { return }
        contrast = level.map { LevelRelay(panel: monitor, feature: .contrast, level: $0) }
        let version = try? await monitor.read(.firmware)
        guard stillUsing(session) else { return }
        firmware = version
    }

    /// A successful transfer can leave the same Core Graphics screen online.
    /// Retire the sliders before sending and rediscover on the next menu open.
    func switchInput(_ command: InputCommand) async throws -> InputCommand.Result {
        guard !switching else { throw BridgeError("An input switch is already in progress.") }
        updateAvailability()
        guard let target else { throw BridgeError("U3224KB inactive.") }
        let existing = panel
        switching = true
        clearControls()
        let session = generation
        problem = nil
        loading = false
        defer {
            updateAvailability()
            switching = false
        }
        let monitor: any PicturePanel
        if let existing { monitor = existing } else { monitor = try await open(target) }
        guard stillUsing(session) else { throw BridgeError("The display changed before switching.") }
        return try await monitor.input(command)
    }

    func poll(includeContrast: Bool) async {
        updateAvailability()
        guard !switching, target != nil else { return }
        let session = generation
        guard let panel else {
            if problem == nil { await connect() }
            return
        }
        try? await brightness?.refresh()
        // The Dell can keep the desktop online while the other Mac is visible.
        guard stillUsing(session) else { return }
        let code = try? await panel.read(.input)
        guard stillUsing(session) else { return }
        input = code.map(VideoInput.init)
        guard includeContrast else { return }
        try? await contrast?.refresh()
        updateAvailability()
    }

    private func stillUsing(_ session: Int) -> Bool {
        guard !Task.isCancelled else { return false }
        updateAvailability()
        return session == generation
    }

    private func clearControls() {
        generation += 1
        brightness?.invalidate()
        contrast?.invalidate()
        panel = nil
        brightness = nil
        contrast = nil
        snapshot = nil
        firmware = nil
        input = nil
    }
}
