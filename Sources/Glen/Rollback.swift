import Foundation

/// Keep cleanup independent of the GUI process, including a crash, Ctrl-C or
/// a stuck HID callback. The guard receives the original EDID through a pipe
/// and never stores the display serial number on disk.
@MainActor
final class Rollback {
    private let process = Process()
    private let input = Pipe()

    init(identity: DisplayIdentity, original: Int?, native: Bool, feature: DDC = .brightness) throws {
        guard let executable = Bundle.main.executableURL else { throw BridgeError("Cannot start rollback guard.") }
        let ready = Pipe()
        process.executableURL = executable
        process.arguments = ["--guard"]
        process.standardInput = input
        process.standardOutput = ready
        try process.run()
        let plan = Plan(bytes: identity.original, original: original, native: native, feature: feature)
        let payload = try JSONEncoder().encode(plan)
        try input.fileHandleForWriting.write(contentsOf: payload + [10])
        guard try ready.fileHandleForReading.read(upToCount: 1) == Data([1]) else {
            throw BridgeError("Rollback guard did not start. Display unchanged.")
        }
    }

    func finish() throws {
        try input.fileHandleForWriting.close()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw BridgeError("Rollback incomplete. Reconnect the monitor and check its picture settings.")
        }
    }

    static func watch() async throws {
        // Let the foreground process exit on Ctrl-C. Cleanup must survive it.
        signal(SIGINT, SIG_IGN)
        signal(SIGHUP, SIG_IGN)
        signal(SIGTERM, SIG_IGN)
        guard let line = readLine() else { throw BridgeError("Missing rollback plan.") }
        let plan = try JSONDecoder().decode(Plan.self, from: Data(line.utf8))
        guard plan.feature == .brightness || (plan.feature == .contrast && !plan.native) else {
            throw BridgeError("Unsupported rollback feature.")
        }
        let identity = try DisplayIdentity(plan.bytes)
        guard try Monitor.discover() == identity else { throw BridgeError("The display changed.") }
        if let original = plan.original {
            guard try await Monitor(identity: identity).read(plan.feature) == original else {
                throw BridgeError("The hardware level changed before the test.")
            }
        }
        try FileHandle.standardOutput.write(contentsOf: Data([1]))

        // The parent closes its pipe at the end of the session. The one-point
        // test also has an independent deadline if the parent stops responding.
        var fd = pollfd(fd: STDIN_FILENO, events: Int16(POLLIN | POLLHUP), revents: 0)
        _ = poll(&fd, 1, plan.original == nil ? -1 : 25_000)
        let panel = Monitor(identity: identity)
        for attempt in 0..<15 {
            do {
                if plan.native { try Monitor.restoreIdentity(identity) }
                guard let original = plan.original else { return }
                let current = try await panel.read(plan.feature)
                if current == original { return }
                guard current == original - 1 else {
                    throw BridgeError("Unexpected manual change. Check the monitor \(plan.feature).")
                }
                if try await panel.setAndRead(original, for: plan.feature) == original { return }
            } catch where attempt < 14 {
                // Re-enumeration briefly removes the display service.
            }
            try await Task.sleep(for: .milliseconds(250))
        }
        throw BridgeError("Could not verify the restored hardware level.")
    }

    private struct Plan: Codable {
        let bytes: [UInt8]
        let original: Int?
        let native: Bool
        let feature: DDC
    }
}
