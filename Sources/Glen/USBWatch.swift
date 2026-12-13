import Combine
import DellUSB
import Foundation

/// Optional, session-only diagnostics. A registry ID changes even when a USB
/// reconnect is faster than the sampling interval. No camera controls are queried.
@MainActor
final class USBWatch: ObservableObject {
    @Published private(set) var history = USBHistory()
    @Published private(set) var started: Date?
    @Published private(set) var report: VideoReport?
    @Published private(set) var checking = false
    @Published private(set) var issue: String?
    private var task: Task<Void, Never>?

    func setEnabled(_ enabled: Bool) {
        task?.cancel()
        started = enabled ? Date() : nil
        report = nil
        issue = nil
        guard enabled else { return }
        history = USBHistory()
        task = Task { [weak self] in
            while !Task.isCancelled {
                let session = await Task.detached(priority: .utility) { DellCameraSession() }.value
                guard let self, !Task.isCancelled else { return }
                var next = self.history
                next.observe(session == 0 ? nil : session, at: Date())
                if next != self.history { self.history = next }
                do { try await Task.sleep(for: .seconds(2)) } catch { return }
            }
        }
    }

    func checkVideoErrors() async {
        guard !checking else { return }
        let start = started
        checking = true
        issue = nil
        report = nil
        defer { checking = false }
        do {
            let result = try await VideoReport.recent(since: start)
            guard started == start else { return }
            report = result
        } catch {
            guard started == start else { return }
            issue = error.localizedDescription
        }
    }
}

struct USBHistory: Equatable {
    private(set) var connected = false
    private(set) var reconnects = 0
    private(set) var lastReconnect: Date?
    private var lastSession: UInt64?

    mutating func observe(_ session: UInt64?, at time: Date) {
        connected = session != nil
        guard let session else { return }
        if let lastSession, lastSession != session {
            reconnects += 1
            lastReconnect = time
        }
        lastSession = session
    }
}
