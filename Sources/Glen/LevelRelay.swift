import Combine
import Foundation

/// All host commands enter here, whether from the HID feature or the menu.
/// DDC runs on another actor so macOS never has to wait for the bus to reply.
@MainActor
class LevelRelay: ObservableObject {
    @Published private(set) var level: Int
    @Published private(set) var issue: String?
    let feature: DDC
    private(set) var busy = false
    var allowed: Set<Int>?
    private var state: BrightnessState
    private let panel: any PicturePanel
    private var invalidated = false

    init(panel: any PicturePanel, feature: DDC, level: Int) {
        self.feature = feature
        self.panel = panel
        self.level = level
        state = BrightnessState(initial: level)
    }

    var confirmed: Int { state.confirmed }

    func change(_ value: Int) {
        guard !invalidated, allowed?.contains(value) ?? true else { return }
        state.request(value)
        level = state.displayed
    }

    func refresh() async throws {
        guard !invalidated, !busy else { return }
        busy = true
        defer { busy = false }
        do {
            repeat {
                let requested = state.nextWrite()
                let actual: Int
                if let requested {
                    actual = try await panel.setAndRead(requested, for: feature)
                } else {
                    actual = try await panel.read(feature)
                }
                guard !invalidated else { return }
                let correction = state.observe(actual)
                level = state.displayed
                if let correction {
                    try await reportChange(correction)
                    if requested != nil {
                        throw BridgeError("Monitor retained \(actual)% \(feature).")
                    }
                }
                issue = nil
            } while state.displayed != state.confirmed
        } catch {
            state.disconnect()
            level = confirmed
            issue = error.localizedDescription
            throw error
        }
    }

    /// A detached slider may still have a queued edit or an outstanding poll.
    func invalidate() {
        invalidated = true
        state.disconnect()
    }

    /// The optional native brightness bridge also reports changes to macOS.
    func reportChange(_ level: Int) async throws {}
}

protocol PicturePanel: Actor {
    func read(_ feature: DDC) throws -> Int
    func setAndRead(_ level: Int, for feature: DDC) throws -> Int
    func input(_ command: InputCommand) throws -> InputCommand.Result
}

extension Monitor: PicturePanel {}
