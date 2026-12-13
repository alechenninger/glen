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
            if display.inactive {
                VStack(alignment: .leading, spacing: 5) {
                    PanelLabel(title: "Display inactive", symbol: "pause.circle")
                    Text("Controls resume automatically.")
                        .font(.callout).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else if let brightness = display.brightness {
                HardwareSlider(title: "Brightness", symbol: "sun.max.fill", relay: brightness)
                HStack {
                    Text(watch.started == nil ? "Input Source" : "Auto-refresh paused")
                    Spacer()
                    Text(display.input?.menuTitle ?? (display.loading ? "Reading…" : "Unavailable")).lineLimit(1)
                }
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .help(display.input?.name ?? "Active video input, read from the monitor")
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
