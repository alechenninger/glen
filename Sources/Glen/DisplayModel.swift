import Combine
import Foundation

@MainActor
final class DisplayModel: ObservableObject {
    @Published private(set) var inactive = false
    @Published private(set) var loading = true
    @Published private(set) var brightness: LevelRelay?
    @Published private(set) var contrast: LevelRelay?
    @Published private(set) var input: VideoInput?
    @Published private(set) var snapshot: DisplaySnapshot?
    @Published private(set) var firmware: Int?
    @Published private(set) var problem: String?
    private var target: DesktopDisplay?
    private var panel: (any PicturePanel)?
    private let locate: () -> DesktopDisplay?
    private let open: (DesktopDisplay) async throws -> any PicturePanel
    private let capture: (DesktopDisplay) -> DisplaySnapshot?

    init(locate: @escaping () -> DesktopDisplay? = DesktopDisplay.currentDell,
         open: @escaping (DesktopDisplay) async throws -> any PicturePanel = { try await Monitor.forMenu($0) },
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
        guard let target else { return }
        loading = true
        defer { if !Task.isCancelled && self.target == target { loading = false } }
        problem = nil
        do {
            let monitor: any PicturePanel
            if let panel {
                monitor = panel
            } else {
                monitor = try await open(target)
                guard stillUsing(target) else { return }
                panel = monitor
            }
            let value = try await monitor.read(.brightness)
            guard stillUsing(target) else { return }
            snapshot = capture(target)
            brightness = LevelRelay(panel: monitor, feature: .brightness, level: value)

            // Optional reads must not keep the user from adjusting brightness.
            let code = try? await monitor.read(.input)
            guard stillUsing(target) else { return }
            input = code.map(VideoInput.init)
            let level = try? await monitor.read(.contrast)
            guard stillUsing(target) else { return }
            contrast = level.map { LevelRelay(panel: monitor, feature: .contrast, level: $0) }
            let version = try? await monitor.read(.firmware)
            guard stillUsing(target) else { return }
            firmware = version
        } catch {
            guard stillUsing(target) else { return }
            clearControls()
            problem = error.localizedDescription
        }
    }

    func poll(includeContrast: Bool) async {
        updateAvailability()
        guard let target else { return }
        guard let brightness else {
            if problem == nil { await connect() }
            return
        }
        try? await brightness.refresh()
        guard stillUsing(target), includeContrast else { return }
        try? await contrast?.refresh()
        updateAvailability()
    }

    private func stillUsing(_ original: DesktopDisplay) -> Bool {
        guard !Task.isCancelled else { return false }
        updateAvailability()
        return target == original
    }

    private func clearControls() {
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
