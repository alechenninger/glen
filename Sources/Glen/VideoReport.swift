import Foundation

/// A point-in-time count of macOS USB video service errors. No USB transfers,
/// live log subscription or camera session are needed to review a call.
struct VideoReport {
    let since: Date
    let checked: Date
    private(set) var errors: [Date] = []
    private(set) var lastFormat: String?
    private(set) var lastFormatTime: Date?

    static func recent(since start: Date? = nil) async throws -> Self {
        try await Task.detached(priority: .utility) {
            let checked = Date()
            // Ask for the last hour so a stream started before the watch can
            // still supply a format. Count only errors in the requested period.
            let since = windowStart(watchingSince: start, checked: checked)
            let process = Process()
            let output = Pipe()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/log")
            process.arguments = [
                "show", "--info", "--style", "ndjson", "--last", "1h",
                "--predicate", predicate
            ]
            process.standardOutput = output
            process.standardError = FileHandle.nullDevice
            try process.run()
            let data = try output.fileHandleForReading.readToEnd() ?? Data()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else {
                throw BridgeError("macOS couldn’t read USB video diagnostics.")
            }
            return try parse(String(decoding: data, as: UTF8.self), since: since, checked: checked)
        }.value
    }

    static func windowStart(watchingSince start: Date?, checked: Date) -> Date {
        max(start ?? checked.addingTimeInterval(-600), checked.addingTimeInterval(-3600))
    }

    static func parse(_ lines: String, since: Date, checked: Date = .distantFuture) throws -> Self {
        let decoder = JSONDecoder()
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyy-MM-dd HH:mm:ss.SSSSSSZ"
        var report = Self(since: since, checked: checked)
        for line in lines.split(whereSeparator: \.isNewline) {
            guard let event = try? decoder.decode(Event.self, from: Data(line.utf8)) else {
                throw BridgeError("Unexpected USB video log format.")
            }
            // The log command can also emit a final JSON statistics record.
            guard let message = event.eventMessage else { continue }
            guard let timestamp = event.timestamp, let date = format.date(from: timestamp) else {
                throw BridgeError("Unreadable USB video timestamp.")
            }
            guard date <= checked else { continue }
            if message.lowercased() == "error reported:0xe00002ed", date >= since {
                report.errors.append(date)
            } else if let range = message.range(of: "Start Stream format UVCDeviceStreamFormat:[") {
                let dimensions = message[range.upperBound...].prefix { $0 != "(" }
                    .split(separator: "*").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
                if dimensions.count == 2 {
                    report.lastFormat = "\(dimensions[0]) × \(dimensions[1])"
                    report.lastFormatTime = date
                }
            }
        }
        return report
    }

    // One device-not-responding event can produce many packet and dropped-frame
    // messages. Count only the error reported by UVCFamily, never those repeats.
    private static let predicate = """
        process == "UVCAssistant" AND (
            (subsystem == "com.apple.UVCFamily" AND eventMessage ==[c] "Error reported:0xe00002ed")
            OR (subsystem == "com.apple.UVCExtension" AND eventMessage CONTAINS "Start Stream format UVCDeviceStreamFormat:")
        )
        """

    private struct Event: Decodable {
        let timestamp: String?
        let eventMessage: String?
    }
}
