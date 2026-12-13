import SwiftUI

struct DisplayHeader: View {
    @ObservedObject var display: DisplayModel

    var body: some View {
        HStack(spacing: 10) {
            Image(nsImage: Bundle.main.image(forResource: "Glen") ?? MenuApp.statusIcon)
                .resizable().scaledToFit().frame(width: 44, height: 44)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("Glen").font(.system(size: 13, weight: .semibold))
                Text(display.subtitle).font(.system(size: 11)).foregroundStyle(.secondary)
                    .lineLimit(1).minimumScaleFactor(0.85)
            }
            Spacer(minLength: 0)
        }
    }
}

struct DisplayControls: View {
    @ObservedObject var display: DisplayModel
    @ObservedObject var watch: USBWatch

    var body: some View {
        VStack(spacing: 8) {
            if let brightness = display.brightness {
                HardwareSlider(title: "Brightness", symbol: "sun.max.fill", relay: brightness)
                HStack {
                    Text(watch.started == nil ? "Input Source" : "Auto-refresh paused")
                    Spacer()
                    Text(display.input).lineLimit(1)
                }
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .help("Active video input, read from the monitor")
            } else if let problem = display.problem {
                VStack(alignment: .leading, spacing: 3) {
                    Text(problem).lineLimit(2)
                    Text("Check the connection and refresh the display.")
                        .foregroundStyle(.secondary).font(.caption)
                }
            } else if watch.started != nil {
                Text("Auto-refresh paused during USB watch")
                    .foregroundStyle(.secondary)
            } else {
                HStack {
                    ProgressView().controlSize(.small)
                    Text("Reading display…").foregroundStyle(.secondary)
                    Spacer()
                }
            }
        }
    }
}

struct PictureControls: View {
    @ObservedObject var display: DisplayModel

    var body: some View {
        VStack(spacing: 7) {
            if let contrast = display.contrast {
                HardwareSlider(title: "Contrast", symbol: "circle.lefthalf.filled", relay: contrast)
            } else {
                Text(display.loading ? "Reading contrast…" : "Contrast unavailable")
                    .foregroundStyle(.secondary).frame(height: 40)
            }
            Divider()
            if let snapshot = display.snapshot {
                detail("Resolution", "\(snapshot.pixelsWide) × \(snapshot.pixelsHigh)")
                detail("Looks like", "\(snapshot.width) × \(snapshot.height)")
                detail("Refresh rate", display.refreshRate)
                detail("HDR", snapshot.hdr ? "On" : "Off")
            } else {
                Text(display.loading ? "Reading display…" : "Display details unavailable")
                    .foregroundStyle(.secondary)
            }
            if let firmware = display.firmware {
                detail("Firmware code", String(format: "0x%04X", firmware))
                    .help("Raw monitor firmware code from DDC/CI")
            }
        }
        .font(.system(size: 12))
    }

    private func detail(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).foregroundStyle(.secondary)
            Spacer()
            Text(value).monospacedDigit()
        }
    }
}

@MainActor
final class DisplayModel: ObservableObject {
    @Published private(set) var loading = true
    @Published var brightness: LevelRelay?
    @Published var contrast: LevelRelay?
    @Published var input = "Reading…"
    @Published var snapshot: DisplaySnapshot?
    @Published var firmware: Int?
    @Published var problem: String?
    private var panel: Monitor?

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

    func connect() async {
        loading = true
        defer { if !Task.isCancelled { loading = false } }
        problem = nil
        do {
            let identity = try await Task.detached { try Monitor.discover() }.value
            try Task.checkCancellation()
            let monitor = panel.flatMap { $0.identity == identity ? $0 : nil } ?? Monitor(identity: identity)
            let value = try await monitor.read()
            try Task.checkCancellation()
            panel = monitor
            snapshot = try? DisplaySnapshot.capture(Native.display(identity))
            brightness = LevelRelay(panel: monitor, feature: .brightness, level: value)

            // Optional reads must not keep the user from adjusting brightness.
            let code = try? await monitor.read(.input)
            try Task.checkCancellation()
            input = code.map { VideoInput($0).name } ?? "Unavailable"
            let level = try? await monitor.read(.contrast)
            try Task.checkCancellation()
            contrast = level.map { LevelRelay(panel: monitor, feature: .contrast, level: $0) }
            let version = try? await monitor.read(.firmware)
            try Task.checkCancellation()
            firmware = version
        } catch {
            guard !Task.isCancelled else { return }
            panel = nil
            brightness = nil
            contrast = nil
            snapshot = nil
            firmware = nil
            input = "Unavailable"
            problem = error.localizedDescription
        }
    }
}

private struct HardwareSlider: View {
    let title: String
    let symbol: String
    @ObservedObject var relay: LevelRelay

    var body: some View {
        VStack(spacing: 5) {
            HStack {
                PanelLabel(title: title, symbol: symbol)
                Spacer()
                if let issue = relay.issue {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange).accessibilityLabel(issue)
                }
                Text("\(relay.level)%").monospacedDigit().foregroundStyle(.secondary)
            }
            Slider(value: Binding(
                get: { Double(relay.level) },
                set: { level in
                    let value = Int(level.rounded())
                    guard value != relay.level else { return }
                    relay.change(value)
                    if !relay.busy { Task { try? await relay.refresh() } }
                }), in: 0...100)
                .accessibilityLabel("Hardware \(title)")
                .accessibilityValue("\(relay.level) percent")
        }
        .help(relay.issue ?? title)
    }
}

private struct PanelLabel: View {
    let title: String
    let symbol: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).frame(width: 17).accessibilityHidden(true)
            Text(title)
        }
        .font(.system(size: 13, weight: .medium))
    }
}
