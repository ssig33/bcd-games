// SPDX-License-Identifier: GPL-3.0-only
// Copyright 2026 thebcd69 (BCD)
// BCD Material: additional terms under GPL-3.0 section 7 apply; see LICENSE-BCD.md.

// The performance trace (app/Madeira/BCDPerfTraceCore.swift): the row and its reading back, the frames of an interval, the cut, the file
// names, the store (what Send Log appends, the note for the comment box, keeping the newest 20), the digest.
// LogUploadCore.pack's trailer is tested in tests/host/check-log-upload.py.
import Foundation
import Testing
@testable import MadeiraCore

private func near(_ a: Double?, _ b: Double, _ eps: Double) -> Bool { a.map { abs($0 - b) < eps } ?? false }

private func sample(_ t: Int, fps: Double? = 58.1, mem: Int? = 1024, free: Int? = 4890, th: Int = 0) -> BCDTraceSample {
    var s = BCDTraceSample()
    s.t = t; s.fps = fps; s.frameMs = fps.map { 1000 / $0 }; s.worstMs = 33; s.cpu = 41; s.top = 22.3
    s.memoryMB = mem; s.freeMB = free; s.swapMB = 0; s.jitMB = 40; s.thermal = th; s.lowPower = false; s.batteryPercent = 71
    return s
}

@Suite("Performance trace: the row")
struct PerfTraceRowTests {
    private let row = sample(1).row()

    @Test("13 cells in the declared order")
    func cells() {
        #expect(row.split(separator: ",", omittingEmptySubsequences: false).count == 13)
        #expect(BCDTraceRules.columns.count == 13)
        #expect(BCDTraceRules.columns.first == "t")
        #expect(BCDTraceRules.columns.last == "batt")
    }

    @Test("one short line")
    func short() {
        #expect(!row.contains("\n"))
        #expect(row.utf8.count < 60)
    }

    @Test("reading it back gives the same sample (the numbers it writes)")
    func readBack() {
        #expect(BCDTraceSample.parse(row)?.row() == row)
    }

    @Test("readings the device could not give are empty cells and read back as nil")
    func unknown() throws {
        var unknown = BCDTraceSample()
        unknown.t = 0
        #expect(unknown.row() == "0,,,,,,,,,,0,0,")
        let back = try #require(BCDTraceSample.parse(unknown.row()))
        #expect(back.fps == nil)
        #expect(back.memoryMB == nil)
    }

    @Test("a row with 3 or 14 cells, a non-numeric time or a negative time is no row")
    func noRow() {
        #expect(BCDTraceSample.parse("1,2,3") == nil)
        #expect(BCDTraceSample.parse(row + ",9") == nil)
        #expect(BCDTraceSample.parse("x" + row.dropFirst()) == nil)
        #expect(BCDTraceSample.parse("-1" + row.dropFirst()) == nil)
    }

    @Test("the heat is kept to 0...3")
    func heat() {
        #expect(BCDTraceSample.parse(sample(5, th: 9).row())?.thermal == 3)
    }
}

@Suite("Performance trace: the frames of an interval")
struct PerfTraceFrameTests {
    @Test("four frames in a second: 4 fps, the mean gap and the worst gap (60 ms)")
    func four() {
        let a = BCDTraceFrames.summarize(times: [10.00, 10.02, 10.04, 10.10], previous: 9.99, now: 10.5, elapsed: 1.0)
        #expect(near(a.fps, 4, 1e-9))
        #expect(near(a.frameMs, 27.5, 1e-6))
        #expect(near(a.worstMs, 60, 1e-6))
    }

    @Test("the first frames of a session have no gap before the first (two gaps for three frames)")
    func first() {
        let first = BCDTraceFrames.summarize(times: [1.0, 1.5, 2.0], previous: nil, now: 2.0, elapsed: 1.0)
        #expect(near(first.frameMs, 500, 1e-6))
        #expect(near(first.worstMs, 500, 1e-6))
        #expect(near(first.fps, 3, 1e-9))
    }

    @Test("no frame in an interval that follows frames: 0 fps and the silence so far as the worst gap (a stall shows)")
    func stall() {
        let stall = BCDTraceFrames.summarize(times: [], previous: 20.0, now: 23.5, elapsed: 1.0)
        #expect(stall.fps == 0)
        #expect(stall.frameMs == nil)
        #expect(near(stall.worstMs, 3500, 1e-6))
    }

    @Test("a session that has never presented a frame (a 2D program) has empty cells, not zeros")
    func none() {
        let none = BCDTraceFrames.summarize(times: [], previous: nil, now: 3, elapsed: 1.0)
        #expect(none.fps == nil)
        #expect(none.frameMs == nil)
        #expect(none.worstMs == nil)
    }

    @Test("an interval of no time gives nothing (no division by zero)")
    func noTime() {
        #expect(BCDTraceFrames.summarize(times: [1], previous: 0.5, now: 1, elapsed: 0).fps == nil)
    }

    @Test("one frame, nothing before it: 1 fps, no mean")
    func one() {
        let one = BCDTraceFrames.summarize(times: [5.0], previous: nil, now: 5.2, elapsed: 1.0)
        #expect(one.fps == 1)
        #expect(one.frameMs == nil)
        #expect(one.worstMs == 0)
    }
}

@Suite("Performance trace: cutting back, recording, file names")
struct PerfTraceRuleTests {
    private let many = (0..<5000).map { sample($0).row() }

    @Test("5000 rows are cut to an hour: the first 120 and the newest 3480, in order, and the count of those dropped")
    func hour() throws {
        let cut = BCDTraceRules.cut(many)
        try #require(cut.rows.count == 3600)
        #expect(cut.dropped == 1400)
        #expect(cut.rows.first == many.first)
        #expect(cut.rows[119] == many[119])
        #expect(cut.rows[120] == many[1520])
        #expect(cut.rows.last == many.last)
    }

    @Test("3600 rows or fewer are not touched")
    func untouched() {
        #expect(BCDTraceRules.cut(Array(many.prefix(3600))).dropped == 0)
        #expect(BCDTraceRules.cut(Array(many.prefix(10))).rows.count == 10)
    }

    @Test("a tiny limit still keeps both ends")
    func tiny() {
        let cut = BCDTraceRules.cut(Array(many.prefix(50)), limit: 10)
        #expect(cut.rows.count == 10)
        #expect(cut.rows.first == many.first)
    }

    @Test("the file may pass the hour by 300 rows before it is cut (one rewrite in 300 seconds)")
    func slack() {
        #expect(BCDTraceRules.maxLines == 3600)
        #expect(BCDTraceRules.slack == 300)
    }

    @Test("a guided run and a switch: either one records, neither does not", arguments: [(true, false, true), (false, true, true), (false, false, false)])
    func records(switchOn: Bool, guidedRun: Bool, expected: Bool) {
        #expect(BCDTraceRules.records(switchOn: switchOn, guidedRun: guidedRun) == expected)
    }

    @Test("the trace is named after the session log's inode, and the inode reads back")
    func fileName() {
        #expect(BCDTraceRules.fileName(inode: 12345) == "trace-12345.trace.csv")
        #expect(BCDTraceRules.inode(ofFileName: "trace-12345.trace.csv") == 12345)
        for other in ["bcd-log.txt", "trace-x.trace.csv", "trace-1.txt"] {
            #expect(BCDTraceRules.inode(ofFileName: other) == nil, "\(other)")
        }
    }
}

@Suite("Performance trace: the store")
final class PerfTraceStoreTests {
    private let dir: URL
    private let store: BCDTraceStore
    private let header = BCDTraceStore.header(date: "2026-10-25", start: "21:05:03.120", jitTotalMB: 896)
    private let rows = (0..<200).map { sample($0, mem: 1000 + $0).row() }

    init() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("bcd-trace-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        store = BCDTraceStore(folder: dir)
    }

    deinit { try? FileManager.default.removeItem(at: dir) }

    private func write(_ lines: [String], inode: UInt64 = 7) throws {
        try lines.joined(separator: "\n").write(to: store.url(inode: inode), atomically: true, encoding: .utf8)
    }

    @Test("the header names the version, the date, the start, the columns and the pool, which is left out when it is not known")
    func headerLine() {
        #expect(header == "#bcd-trace v1 date=2026-10-25 start=21:05:03.120 columns=t,fps,ms,worst,cpu,top,mem,free,swap,jit,th,lp,batt jit_total=896")
        #expect(!BCDTraceStore.header(date: "d", start: "s", jitTotalMB: nil).contains("jit_total"))
    }

    @Test("a missing trace sends nothing and says nothing")
    func missing() {
        #expect(store.linesToSend(inode: 7).isEmpty)
        #expect(store.note(inode: 7) == nil)
        #expect(store.linesToSend(inode: 0).isEmpty)
    }

    @Test("the sent block is begin, the rows each with the tag, end; a last line cut by a crash is left out")
    func sent() throws {
        try write([header] + rows + ["3,garbage"])
        let sent = store.linesToSend(inode: 7)
        try #require(sent.count == 202)
        #expect(sent[0].hasPrefix("[trace] begin v1 "))
        #expect(sent.last == "[trace] end")
        #expect(sent.dropFirst().dropLast().allSatisfy { $0.hasPrefix("[trace] ") })
        #expect(!sent.contains { $0.contains("garbage") })
        // The begin line carries the header's words and the number of rows.
        #expect(sent[0].contains("date=2026-10-25"))
        #expect(sent[0].contains("jit_total=896"))
        #expect(sent[0].contains("rows=200"))
        #expect(!sent[0].contains("dropped"))
    }

    @Test("the note says how long, in seconds under two minutes and minutes after")
    func note() throws {
        try write([header] + rows + ["3,garbage"])
        let long = try #require(store.note(inode: 7))
        #expect(long.contains("3 minutes"))
        #expect(long.contains("goes with it"))
        try write([header] + rows.prefix(60), inode: 8)
        #expect(try #require(store.note(inode: 8)).contains("59 seconds"))
    }

    @Test("a trace of one row is no trace (nothing to say, but it still goes if asked)")
    func oneRow() throws {
        try write([header, rows[0]], inode: 9)
        #expect(store.note(inode: 9) == nil)
        #expect(store.linesToSend(inode: 9).count == 3)
    }

    @Test("a header alone sends nothing")
    func headerAlone() throws {
        try write([header], inode: 10)
        #expect(store.linesToSend(inode: 10).isEmpty)
    }

    @Test("a file longer than an hour is sent cut (first 120 + newest 3480) and says how many were dropped")
    func long() throws {
        try write([header] + (0..<5000).map { sample($0).row() }, inode: 11)
        let sent = store.linesToSend(inode: 11)
        try #require(sent.count == 3602)
        #expect(sent[0].contains("dropped=1400"))
        #expect(sent[0].contains("rows=3600"))
        #expect(sent.count <= BCDTraceRules.maxSentLines)
    }

    @Test("only the newest 20 traces are kept, by modification time; a file that is not a trace is never removed")
    func prune() throws {
        func traces() throws -> [String] {
            try FileManager.default.contentsOfDirectory(atPath: dir.path).filter { BCDTraceRules.inode(ofFileName: $0) != nil }
        }
        for i in 7...11 { try write([header], inode: UInt64(i)) }   // newer than all of the next ones
        for i in 100..<130 {
            try write([header], inode: UInt64(i))
            try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_000_000 + Double(i))],
                                                  ofItemAtPath: store.url(inode: UInt64(i)).path)
        }
        let notes = dir.appendingPathComponent("notes.txt")
        try "keep me".write(to: notes, atomically: true, encoding: .utf8)
        let before = try traces().count
        let removed = store.prune(keep: 20)
        let left = try traces()
        #expect(left.count == 20)
        #expect(removed == before - 20)
        #expect(left.contains("trace-129.trace.csv"))
        #expect(!left.contains("trace-100.trace.csv"))
        #expect(FileManager.default.fileExists(atPath: notes.path))
    }
}

@Suite("Performance trace: the digest")
struct PerfTraceDigestTests {
    private var samples: [BCDTraceSample] {
        var samples = (0..<600).map { sample($0, fps: 60, mem: 2000 + $0, free: 3000 - $0) }
        samples[300] = sample(300, fps: 12, mem: 2600, free: 380, th: 2)
        samples[301].worstMs = 450
        return samples
    }

    @Test("the length, the lowest second, the worst frame, the peak memory, the least left, the first serious heat")
    func digest() {
        let d = BCDTraceDigest.of(samples)
        #expect(d.seconds == 599)
        #expect(d.lowestFPS == 12)
        #expect(d.lowestFPSAt == 300)
        #expect(d.worstMs == 450)
        #expect(d.worstMsAt == 301)
        #expect(d.peakMemoryMB == 2600)
        #expect(d.leastFreeMB == 380)
        #expect(d.leastFreeAt == 300)
        #expect(d.thermalPeak == 2)
        #expect(d.thermalFirstSeriousAt == 300)
    }

    @Test("the average is over the seconds that had frames")
    func average() {
        var samples = samples
        #expect(near(BCDTraceDigest.of(samples).averageFPS, (599.0 * 60 + 12) / 600, 0.01))
        samples[10].fps = 0
        #expect(near(BCDTraceDigest.of(samples).averageFPS, (598.0 * 60 + 12) / 599, 0.01))
    }
}
