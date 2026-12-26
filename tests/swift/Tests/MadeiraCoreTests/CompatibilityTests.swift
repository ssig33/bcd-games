// SPDX-License-Identifier: GPL-3.0-only
// Copyright 2026 thebcd69 (BCD)
// BCD Material: additional terms under GPL-3.0 section 7 apply; see LICENSE-BCD.md.
// Compatibility results (app/Madeira/BCDCompatibilityCore.swift): what a report may name, the text it is sent as
// (with app/Madeira/FeedbackUploadCore.swift), the published list, and when the list is replaced and refreshed.
import Foundation
import Testing
@testable import MadeiraCore

private let context = BCDCompatibilityContext(model: "iPhone16,2", ios: "27.2.0", build: 736)
private let listing = BCDDocumentedCompatibility(title: "No, I'm not a Human", aliases: ["No I’m not a Human"], note: "iPad Air M2")

private func steamProduct() throws -> BCDCompatibilityProduct {
    try #require(BCDCompatibilityProduct(gameID: "steam.620", store: "steam"))
}

private func measuredReport() throws -> BCDCompatibilityReport {
    let timing = BCDCompatibilityTiming(method: 1, targetSeconds: 7200, measuredSeconds: 100,
        intervals: 3000, averageFPS: 30, low1FPS: 22, high1FPS: 38,
        generated: 9, lost: 0, excludedGaps: 2, partial: true, requestedResolution: "1280x720")
    return BCDCompatibilityReport(id: UUID(), product: try steamProduct(), context: context, verdict: .works, timing: timing)
}

private func catalog(_ revision: Int, _ reports: [BCDCompatibilityReport],
                     games: [BCDDocumentedCompatibility]? = nil) -> BCDCompatibilityCatalog {
    BCDCompatibilityCatalog(schema: BCDCompatibilityCatalog.format, revision: revision, reports: reports, documentedGames: games)
}

@Suite("Compatibility: what a report holds")
struct CompatibilityReportTests {
    @Test("a model has its name")
    func deviceName() {
        #expect(context.deviceName == "iPhone 15 Pro Max")
    }

    @Test("only bounded public product coordinates: no local file, no wrong store, no bad Steam ID", arguments: [
        ("local.user-file", "local"), ("steam.620", "epic"), ("steam.4294967296", "steam"), ("epic.game/name", "epic"),
    ])
    func rejectedProduct(gameID: String, store: String) {
        #expect(BCDCompatibilityProduct(gameID: gameID, store: store) == nil)
    }

    @Test("the requested resolution is normalized, a variable one is not a size")
    func resolution() {
        #expect(BCDCompatibilityTiming.checkedResolution("1920X1080") == "1920x1080")
        #expect(BCDCompatibilityTiming.checkedResolution("screen@720") == nil)
    }

    @Test("an impossible or overstated measurement is rejected")
    func impossibleTiming() {
        let lie = BCDCompatibilityTiming(method: 1, targetSeconds: 7200, measuredSeconds: 100,
            intervals: 3000, averageFPS: 30, low1FPS: 33, high1FPS: 20,
            generated: 0, lost: 2, excludedGaps: 0, partial: false, requestedResolution: nil)
        #expect(!lie.isValid)
    }

    @Test("quantized 120 FPS percentiles are valid")
    func quantizedTiming() {
        let fast = BCDCompatibilityTiming(method: 1, targetSeconds: 7200, measuredSeconds: 60,
            intervals: 7200, averageFPS: 120, low1FPS: 1 / 0.00835, high1FPS: 1 / 0.00835,
            generated: 0, lost: 0, excludedGaps: 0, partial: true, requestedResolution: nil)
        #expect(fast.isValid)
    }

    @Test("the text that is sent reads back as the same report")
    func feedbackText() throws {
        let report = try measuredReport()
        let body = try report.feedbackText()
        #expect(body.hasPrefix("[compatibility-v1]\n"))
        #expect(FeedbackCore.clean(body) == body)
        #expect(try BCDCompatibilityReport.parseFeedback(body) == report)
    }

    @Test("the request has no log or account field")
    func requestFields() throws {
        let body = try measuredReport().feedbackText()
        let request = try FeedbackCore.body(kind: "other", text: body, build: "736", ios: context.ios, model: context.model)
        let envelope = try #require(try JSONSerialization.jsonObject(with: request) as? [String: Any])
        #expect(Set(envelope.keys) == ["kind", "text", "build", "ios", "model"])
    }

    @Test("a simulator's results stay local")
    func simulator() throws {
        let preview = BCDCompatibilityReport(id: UUID(), product: try steamProduct(),
            context: .init(model: "Simulator", ios: "27.2.0", build: 736), verdict: .works, timing: nil)
        #expect(throws: (any Error).self) { try preview.feedbackText() }
    }
}

@Suite("Compatibility: the published list")
struct CompatibilityCatalogTests {
    @Test("a list without documented games decodes")
    func reportsOnly() throws {
        let list = catalog(1, [try measuredReport()])
        let parsed = try BCDCompatibilityCatalog.parse(JSONEncoder().encode(list))
        #expect(parsed == list)
        #expect(parsed.documentedGames == nil)
    }

    @Test("documented games round trip alongside device reports")
    func documentedGames() throws {
        let report = try measuredReport()
        let parsed = try BCDCompatibilityCatalog.parse(JSONEncoder().encode(catalog(2, [report], games: [listing])))
        #expect(parsed.reports == [report])
        #expect(parsed.documentedGames == [listing])
    }

    @Test("game names ignore punctuation and case, a different edition is not a partial match")
    func titleKeys() {
        #expect(listing.titleKeys == ["noimnotahuman"])
        #expect(!listing.titleKeys.contains(BCDDocumentedCompatibility.titleKey("No I’m not a Human 2")))
    }

    @Test("two documented games with one name are rejected")
    func ambiguousGames() throws {
        let bytes = try JSONEncoder().encode(catalog(2, [], games: [listing, .init(title: "No I'm Not A Human")]))
        #expect(throws: (any Error).self) { try BCDCompatibilityCatalog.parse(bytes) }
    }

    @Test("a malformed title is rejected")
    func malformedTitle() {
        #expect(!BCDDocumentedCompatibility(title: "\nA game").isValid)
    }

    @Test("two reports with one ID are rejected")
    func duplicateReports() throws {
        let report = try measuredReport()
        let bytes = try JSONEncoder().encode(catalog(2, [report, report]))
        #expect(throws: (any Error).self) { try BCDCompatibilityCatalog.parse(bytes) }
    }

    @Test("conflicting device reports stay visible, no claim without evidence")
    func verdictText() {
        #expect(BCDCompatibilityCatalog.verdictText([.works, .issues]) == "Mixed results")
        #expect(BCDCompatibilityCatalog.verdictText([]) == nil)
    }

    @Test("the newer of the cached and the built-in list is used")
    func preferred() throws {
        let report = try measuredReport()
        let rev2 = catalog(2, [report], games: [listing])
        let rev3 = catalog(3, [report], games: [listing])
        let rev4 = catalog(4, [report], games: [listing])
        #expect(BCDCompatibilityCatalog.preferred(cached: nil, builtIn: rev3) == rev3)
        #expect(BCDCompatibilityCatalog.preferred(cached: rev2, builtIn: rev3) == rev3)
        #expect(BCDCompatibilityCatalog.preferred(cached: rev4, builtIn: rev3) == rev4)
    }

    @Test("a downloaded list replaces ours unless it is older, or differs at the same revision")
    func replacement() throws {
        let report = try measuredReport()
        let rev3 = catalog(3, [report], games: [listing])
        #expect(!BCDCompatibilityCatalog.allowsReplacement(from: rev3, to: catalog(2, [report], games: [listing])))
        #expect(BCDCompatibilityCatalog.allowsReplacement(from: rev3, to: rev3))
        #expect(!BCDCompatibilityCatalog.allowsReplacement(from: rev3, to: catalog(3, [], games: [listing])))
    }
}

@Suite("Compatibility: when the list is refreshed")
struct CompatibilityRefreshTests {
    private let t0 = Date(timeIntervalSince1970: 1_700_000_000)

    @Test("the first visit refreshes")
    func firstVisit() {
        #expect(BCDCompatibilityRefreshPolicy.shouldRefresh(lastSuccess: nil, lastAttempt: nil, now: t0))
    }

    @Test("a list is fresh for 24 hours", arguments: [(TimeInterval(3600), false), (24 * 60 * 60 + 1, true)])
    func afterSuccess(elapsed: TimeInterval, expected: Bool) {
        #expect(BCDCompatibilityRefreshPolicy.shouldRefresh(lastSuccess: t0, lastAttempt: t0, now: t0.addingTimeInterval(elapsed)) == expected)
    }

    @Test("a failed attempt is retried after 5 minutes", arguments: [(TimeInterval(60), false), (5 * 60 + 1, true)])
    func afterFailure(elapsed: TimeInterval, expected: Bool) {
        #expect(BCDCompatibilityRefreshPolicy.shouldRefresh(lastSuccess: nil, lastAttempt: t0, now: t0.addingTimeInterval(elapsed)) == expected)
    }
}
