import SwiftUI

struct WebcamSection: View {
    @ObservedObject var model: WebcamModel
    @ObservedObject var watch: USBWatch
    @ObservedObject var presence: PresenceControl

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let settings = model.settings {
                VStack(alignment: .leading, spacing: 10) {
                    slider(.zoom, title: "Zoom") { value in
                        (Double(value) / 100).formatted(.number.precision(.fractionLength(1...2))) + "×"
                    }
                    toggle(.autofocus, title: "Autofocus")
                    if settings[.autofocus]?.current == 0 {
                        slider(.focus, title: "Focus") { String($0) }
                    }
                    toggle(.autoWhiteBalance, title: "Auto White Balance")
                    if settings[.autoWhiteBalance]?.current == 0 {
                        slider(.temperature, title: "Temperature") { "\($0) K" }
                    }
                    if let flicker = settings[.antiFlicker] {
                        HStack {
                            Text("Anti-Flicker")
                            Spacer()
                            Picker("Anti-Flicker", selection: Binding(
                                get: { flicker.current },
                                set: { model.change(.antiFlicker, value: $0) }
                            )) {
                                Text("50 Hz").tag(1)
                                Text("60 Hz").tag(2)
                            }
                            .labelsHidden()
                            .pickerStyle(.segmented)
                            .frame(width: 132)
                            .disabled(!flicker.writable)
                            .help("Match your lighting’s power frequency")
                        }
                    }
                }
                .disabled(model.busy)
            }
            if let issue = model.issue {
                Text(issue).font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            readStatus
            Divider()
            wakeOnApproach
            Divider()
            diagnostics
        }
        .padding(.vertical, 10)
        .toggleStyle(.switch)
        .controlSize(.small)
        .font(.body)
    }

    @ViewBuilder private var readStatus: some View {
        if model.issue != nil || watch.started != nil {
            Button(action: model.refresh) {
                HStack {
                    if model.busy {
                        Text("Reading webcam…")
                        Spacer()
                    } else if model.issue != nil {
                        Label("Try Again", systemImage: "arrow.clockwise")
                        Spacer()
                    } else if model.settings == nil {
                        Label("Load Webcam Controls", systemImage: "arrow.clockwise")
                        Spacer()
                    } else {
                        linkSpeed
                        Spacer()
                        Label("Refresh", systemImage: "arrow.clockwise")
                    }
                }
                .font(.callout)
            }
            .buttonStyle(MenuRowStyle())
            .disabled(model.busy)
        } else if model.settings == nil {
            HStack {
                ProgressView().controlSize(.small)
                Text("Reading webcam…")
            }
            .foregroundStyle(.secondary)
        } else {
            linkSpeed.font(.callout).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var linkSpeed: some View {
        if let speed = model.settings?.linkSpeed, speed > 0 {
            Text("USB · \(Double(speed) / 1e9, format: .number.precision(.fractionLength(0...3))) Gb/s")
        }
    }

    @ViewBuilder private var wakeOnApproach: some View {
        switchRow("Disable Wake on Approach", isOn: Binding(
            get: { presence.enabled }, set: presence.setEnabled
        ))
        VStack(alignment: .leading, spacing: 6) {
            switch presence.state {
            case .off:
                Text("Block Dell presence events while Glen runs. The webcam stays available.")
            case .active:
                Text("Blocking Dell presence events. Use the keyboard or mouse to wake the display.")
            case .waiting:
                Text("Waiting for the Dell presence sensor to connect over USB.")
            case .multiple:
                Text("Blocking paused. Connect just one Dell presence sensor.")
            case .failed(let message):
                Text(message)
                Button(action: presence.retry) {
                    Label("Retry Sensor", systemImage: "arrow.clockwise")
                }
                .buttonStyle(MenuRowStyle())
            }
        }
        .font(.callout)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private var diagnostics: some View {
        switchRow("Watch USB Connection", isOn: Binding(
            get: { watch.started != nil }, set: watch.setEnabled
        ))
        VStack(alignment: .leading, spacing: 4) {
            if let started = watch.started {
                let history = watch.history
                Text(history.connected ? "Connected" : "No single webcam detected")
                    .fontWeight(.medium)
                Text("Reconnects since \(started, style: .time) · \(history.reconnects)")
                if let time = history.lastReconnect {
                    Text("Last reconnect · \(time.formatted(date: .omitted, time: .standard))")
                }
            } else {
                Text("Watch for reconnects and pause automatic display and webcam reads.")
            }
        }
        .font(.callout)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
        Divider()
        Button {
            Task { await watch.checkVideoErrors() }
        } label: {
            HStack {
                Label(watch.checking ? "Checking…" : "Check Video Errors", systemImage: "waveform.path.ecg")
                Spacer()
            }
        }
        .buttonStyle(MenuRowStyle())
        .disabled(watch.checking)
        VStack(alignment: .leading, spacing: 4) {
            if let issue = watch.issue {
                Text(issue)
            } else if let report = watch.report {
                Text("USB video errors · \(report.errors.count)").fontWeight(.medium)
                Text("\(time(report.since)) – \(time(report.checked))")
                if let last = report.errors.last {
                    Text("Last error · \(time(last))")
                }
                if let format = report.lastFormat, let start = report.lastFormatTime {
                    Text("Last stream · \(format) at \(time(start))")
                } else if report.errors.isEmpty {
                    Text("No matching log entries found.")
                }
            }
            if watch.report != nil {
                Text("Snapshot · All USB cameras")
            } else {
                Text(watch.started == nil ? "All USB cameras · Last 10 minutes" : "All USB cameras · Since start, up to 1 hour")
            }
        }
        .font(.callout)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func time(_ value: Date) -> String {
        value.formatted(date: .omitted, time: .standard)
    }

    @ViewBuilder private func toggle(_ control: CameraControl, title: String) -> some View {
        if let setting = model.settings?[control] {
            switchRow(title, isOn: Binding(
                get: { setting.current != 0 },
                set: { model.change(control, value: $0 ? 1 : 0) }
            ))
            .disabled(!setting.writable)
        }
    }

    private func switchRow(_ title: String, isOn: Binding<Bool>) -> some View {
        Button {
            isOn.wrappedValue.toggle()
        } label: {
            HStack {
                Text(title)
                Spacer()
                Toggle(title, isOn: isOn).labelsHidden().allowsHitTesting(false)
            }
        }
        .buttonStyle(MenuRowStyle())
        .accessibilityRepresentation { Toggle(title, isOn: isOn) }
    }

    @ViewBuilder private func slider(_ control: CameraControl, title: String,
                                     format: @escaping (Int) -> String) -> some View {
        if let setting = model.settings?[control] {
            CameraSlider(title: title, setting: setting, format: format) {
                model.change(control, value: $0)
            }
            .disabled(!setting.writable)
        }
    }
}

/// Match the menu's selection colors while keeping the webcam open for edits.
private struct MenuRowStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    @State private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        let selected = enabled && (hovered || configuration.isPressed)
        configuration.label
            .foregroundStyle(selected ? Color(nsColor: .alternateSelectedControlTextColor) : .primary)
            .padding(.horizontal, 10)
            .padding(.vertical, 3)
            .background(selected ? Color(nsColor: .selectedContentBackgroundColor) : .clear,
                        in: RoundedRectangle(cornerRadius: 6))
            .contentShape(Rectangle())
            .onHover { hovered = $0 }
            .padding(.horizontal, -10)
            .padding(.vertical, -3)
    }
}

@MainActor
final class WebcamModel: ObservableObject {
    @Published private(set) var settings: CameraSettings?
    @Published private(set) var issue: String?
    @Published private(set) var readTask: Task<Void, Never>?
    @Published private var editing = false
    private let webcam: any WebcamControls

    init(webcam: any WebcamControls = Webcam()) {
        self.webcam = webcam
    }

    var busy: Bool { editing || readTask != nil }

    func refresh() {
        guard !busy else { return }
        readTask = Task {
            do {
                try Task.checkCancellation()
                let latest = try await webcam.read()
                guard !Task.isCancelled else { return }
                settings = latest
                issue = nil
            } catch {
                guard !Task.isCancelled else { return }
                settings = nil
                issue = error.localizedDescription
            }
            readTask = nil
        }
    }

    /// Cancel only the snapshot. An edit and its confirmation must finish even
    /// if the user leaves the submenu while the camera is responding.
    func cancelRead() {
        readTask?.cancel()
        readTask = nil
    }

    func change(_ control: CameraControl, value: Int) {
        guard !busy, let previous = settings, previous[control]?.current != value else { return }
        editing = true
        Task {
            defer { editing = false }
            do {
                settings = try await webcam.change(control, value: value, from: previous)
                issue = nil
            } catch {
                settings = try? await webcam.read()
                issue = error.localizedDescription
            }
        }
    }
}

private struct CameraSlider: View {
    let title: String
    let setting: CameraSettings.Setting
    let format: (Int) -> String
    let commit: (Int) -> Void
    @State private var draft: Int?
    @State private var dragging = false

    var body: some View {
        let minimum = setting.range.lowerBound
        let maximum = setting.range.upperBound
        VStack(spacing: 4) {
            HStack {
                Text(title)
                Spacer()
                Text(format(draft ?? setting.current)).monospacedDigit().foregroundStyle(.secondary)
            }
            // Commit a drag on release. Flooding the camera with requests while
            // it is streaming makes it harder to diagnose a momentary glitch.
            Slider(value: Binding(
                get: { Double(draft ?? setting.current) },
                set: { value in
                    let steps = Int(((value - Double(minimum)) / Double(setting.step)).rounded())
                    let rounded = minimum + steps * setting.step
                    if dragging { draft = rounded } else { commit(rounded) }
                }
            ), in: Double(minimum)...Double(maximum)) { editing in
                dragging = editing
                if !editing, let draft {
                    commit(draft)
                    self.draft = nil
                }
            }
            .accessibilityLabel(title)
            .accessibilityValue(format(draft ?? setting.current))
        }
    }
}
