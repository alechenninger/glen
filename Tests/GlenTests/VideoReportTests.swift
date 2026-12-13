import Foundation
import Testing
@testable import Glen

@Test func transientErrorsWithoutReconnects() throws {
    let report = try VideoReport.parse("""
    {"timestamp":"2026-12-12 18:36:57.169754-0500","eventMessage":"UVCExtensionStream: Start Stream format UVCDeviceStreamFormat:[1920 * 1080 (YUV420_420v)] [id] [subtype 4] frameInterval 333333"}
    {"timestamp":"2026-12-12 18:37:18.438948-0500","eventMessage":"Error reported:0xe00002ed"}
    {"timestamp":"2026-12-12 18:37:43.551759-0500","eventMessage":"Error reported:0xe00002ed"}
    {"timestamp":"2026-12-12 18:37:44.739737-0500","eventMessage":"Error reported:0xe00002ed"}
    {"timestamp":"2026-12-12 18:37:44.740000-0500","eventMessage":"Frame error bit set, drop frame"}
    {"timestamp":"2026-12-12 18:37:44.741000-0500","eventMessage":"Error reported:0xe00002ec"}
    """, since: instant("2026-12-12T23:37:24Z"))
    #expect(report.errors.count == 2)
    #expect(report.lastFormat == "1920 × 1080")
    let interval = try #require(report.errors.last).timeIntervalSince(try #require(report.errors.first))
    #expect(abs(interval - 1.188) < 0.002)
}

@Test func lastFormatCanChangeWithoutAnError() throws {
    let report = try VideoReport.parse("""
    {"timestamp":"2026-12-12 18:36:57.169754-0500","eventMessage":"Start Stream format UVCDeviceStreamFormat:[1920 * 1080 (YUV420_420v)] [id]"}
    {"timestamp":"2026-12-12 18:36:57.189754-0500","eventMessage":"Start Stream format UVCDeviceStreamFormat:[1280 * 720 (YUV420_420v)] [id]"}
    """, since: .distantPast)
    #expect(report.lastFormat == "1280 × 720")
    #expect(report.lastFormatTime?.formatted(.iso8601) == "2026-12-12T23:36:57Z")
    #expect(report.errors.isEmpty)
}

@Test func videoReviewHasABoundedObservationWindow() throws {
    let now = instant("2026-12-12T23:37:45Z")
    let start = now.addingTimeInterval(-5)
    #expect(VideoReport.windowStart(watchingSince: nil, checked: now) == now.addingTimeInterval(-600))
    #expect(VideoReport.windowStart(watchingSince: start, checked: now) == start)
    #expect(VideoReport.windowStart(watchingSince: .distantPast, checked: now) == now.addingTimeInterval(-3600))
    let report = try VideoReport.parse("""
    {"timestamp":"2026-12-12 18:37:40.000000-0500","eventMessage":"Error reported:0xe00002ed"}
    {"timestamp":"2026-12-12 18:37:45.500000-0500","eventMessage":"Error reported:0xe00002ed"}
    {"timestamp":"2026-12-12 18:37:45.600000-0500","eventMessage":"Start Stream format UVCDeviceStreamFormat:[1280 * 720 (YUV420_420v)] [id]"}
    {"finished":true}
    """, since: start, checked: now)
    #expect(report.errors == [start])
    #expect(report.lastFormat == nil)
}

@Test func inaccessibleOrUnexpectedDiagnosticsAreNotReportedAsClean() throws {
    #expect(throws: BridgeError.self) { try VideoReport.parse("Access denied", since: .distantPast) }
    #expect(throws: BridgeError.self) {
        try VideoReport.parse(#"{"timestamp":"invalid","eventMessage":"Error reported:0xe00002ed"}"#, since: .distantPast)
    }
    let noData = try VideoReport.parse("", since: .distantPast)
    #expect(noData.lastFormat == nil)
    #expect(noData.errors.isEmpty)
}

private func instant(_ date: String) -> Date {
    ISO8601DateFormatter().date(from: date)!
}
