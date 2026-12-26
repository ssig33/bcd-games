// SPDX-License-Identifier: GPL-3.0-only
// Copyright 2026 thebcd69 (BCD)
// BCD Material: additional terms under GPL-3.0 section 7 apply; see LICENSE-BCD.md.
// The FPS measurement (BCDPerformanceCollector in app/Madeira/BCDPerfTraceCore.swift): frame rates from present times,
// what is left out, and the bounds of a long run.
import Foundation
import Testing
@testable import MadeiraCore

private func near(_ a: Double?, _ b: Double, _ eps: Double) -> Bool { a.map { abs($0 - b) < eps } ?? false }

@Suite("FPS measurement")
struct PerformanceCollectorTests {
    private func collector(_ seconds: Int = 7200) throws -> BCDPerformanceCollector {
        try #require(BCDPerformanceCollector(requestedSeconds: seconds, start: 0))
    }

    /// 98 gaps of 10 ms, one of 100 ms and one of 20 ms, with two generated frames.
    private func sampled() throws -> BCDPerformanceCollector {
        var c = try collector()
        var times = [1.0]
        for _ in 0..<98 { times.append(times.last! + 0.01) }
        times.append(times.last! + 0.1)
        times.append(times.last! + 0.02)
        c.ingest(guest: times, generated: [1.1, 1.2], lost: 0, lostGenerated: 0)
        return c
    }

    /// The same, then a boundary at 100 s with frames on both sides of it.
    private func pastBoundary() throws -> BCDPerformanceCollector {
        var c = try sampled()
        c.boundary(at: 100)
        c.ingest(guest: [50, 100, 101, 101.01, 104, 104.01], generated: [99, 101], lost: 0, lostGenerated: 0)
        return c
    }

    /// The same, then two frames after a loss.
    private func pastLoss() throws -> BCDPerformanceCollector {
        var c = try pastBoundary()
        c.ingest(guest: [200, 200.01], generated: [], lost: 3, lostGenerated: 1)
        return c
    }

    @Test("a run is two to four hours, from a valid clock", arguments: [(7199, 0.0), (14401, 0), (7200, .nan)])
    func rejected(seconds: Int, start: Double) {
        #expect(BCDPerformanceCollector(requestedSeconds: seconds, start: start) == nil)
    }

    @Test("gaps are counted, not presents; the mean and the percentiles are weighted by time")
    func rates() throws {
        let r = try sampled().result()
        #expect(r.frameCount == 100)
        #expect(near(r.averageFPS, 100.0 / 1.1, 0.0001))
        #expect(near(r.low1FPS, 10, 0.02))
        #expect(near(r.high1FPS, 100, 1.1))
        #expect(near(r.points.last?.low1FPS, 10, 0.02))
        #expect(near(r.points.last?.high1FPS, 100, 1.1))
    }

    @Test("generated frames are counted apart, and an unfinished run is partial")
    func generated() throws {
        let r = try sampled().result()
        #expect(r.generatedFrames == 2)
        #expect(r.isPartial)
    }

    @Test("a boundary and 2 s of idling are left out, and so are frames from before the boundary")
    func boundary() throws {
        let before = try sampled().result().sampledSeconds
        let r = try pastBoundary().result()
        #expect(r.excludedGaps == 1)
        #expect(abs(r.sampledSeconds - before - 0.02) < 0.000001)
        #expect(r.generatedFrames == 3)
    }

    @Test("a loss breaks continuity and marks the run partial")
    func loss() throws {
        let before = try pastBoundary().result().frameCount
        let r = try pastLoss().result()
        #expect(r.lostFrames == 3)
        #expect(r.lostGeneratedFrames == 1)
        #expect(r.frameCount == before + 1)
        #expect(r.isPartial)
    }

    @Test("a time out of order counts as a lost frame")
    func outOfOrder() throws {
        var c = try pastLoss()
        c.ingest(guest: [200.02, 200.019, 200.03], generated: [], lost: 0, lostGenerated: 0)
        #expect(c.result().lostFrames == 4)
    }

    @Test("a small sample has no percentiles")
    func smallSample() throws {
        var c = try collector()
        c.ingest(guest: [1, 1.01], generated: [], lost: 0, lostGenerated: 0)
        #expect(c.result().low1FPS == nil)
        #expect(c.result().high1FPS == nil)
    }

    @Test("two hours: complete, cut off at the end, 120 points, and the result encodes exactly")
    func twoHours() throws {
        var c = try collector()
        c.ingest(guest: (0...14_405).map { 1 + Double($0) * 0.5 }, generated: [1.1, 7201, 9000], lost: 0, lostGenerated: 0)
        let r = c.result()
        #expect(!r.isPartial)
        #expect(r.frameCount == 14400)
        #expect(near(r.averageFPS, 2, 0.0001))
        #expect(r.points.count == 120)
        #expect(r.generatedFrames == 2)
        #expect(try JSONDecoder().decode(BCDPerformanceResult.self, from: JSONEncoder().encode(r)) == r)
    }

    @Test("four hours: complete, 240 points")
    func fourHours() throws {
        var c = try collector(14400)
        c.ingest(guest: (0...28_810).map { 1 + Double($0) * 0.5 }, generated: [], lost: 0, lostGenerated: 0)
        let r = c.result()
        #expect(!r.isPartial)
        #expect(r.frameCount == 28800)
        #expect(r.points.count == 240)
    }
}
