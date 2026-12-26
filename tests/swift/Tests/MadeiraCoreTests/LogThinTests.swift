// SPDX-License-Identifier: GPL-3.0-only
// Copyright 2026 thebcd69 (BCD)
// BCD Material: additional terms under GPL-3.0 section 7 apply; see LICENSE-BCD.md.

// Send Log's "Make big logs smaller" (app/Madeira/BCDLogThin.swift, through the packing of LogUploadCore.swift) and the [benchmark]
// line (app/Madeira/BCDPerfTraceCore.swift).
import Foundation
import Testing
import zlib
@testable import MadeiraCore

/// The text of a gzip file.
private func gunzip(_ url: URL) throws -> String {
    struct Failed: Error { let code: Int32 }
    var packed = [UInt8](try Data(contentsOf: url)), text = Data(), out = [UInt8](repeating: 0, count: 1 << 18)
    var z = z_stream()
    var code = inflateInit2_(&z, MAX_WBITS + 16, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size))   // + 16: gzip, its checksum checked
    guard code == Z_OK else { throw Failed(code: code) }
    defer { inflateEnd(&z) }
    let size = out.count
    try packed.withUnsafeMutableBufferPointer { source in
        z.next_in = source.baseAddress
        z.avail_in = uInt(source.count)
        while code != Z_STREAM_END {
            try out.withUnsafeMutableBufferPointer { target in
                z.next_out = target.baseAddress
                z.avail_out = uInt(size)
                code = inflate(&z, Z_NO_FLUSH)
                guard code == Z_OK || code == Z_STREAM_END else { throw Failed(code: code) }
                text.append(target.baseAddress!, count: size - Int(z.avail_out))
            }
        }
    }
    return try #require(String(data: text, encoding: .utf8))
}

/// A log as Send Log sends it, with the switch off or on.
private struct SentLog {
    let thinned: Bool
    let text: String

    init(_ lines: [String], thin: Bool) throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("bcd-log-thin-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let log = folder.appendingPathComponent("log.txt"), sent = folder.appendingPathComponent("log.gz")
        try Data((lines.joined(separator: "\n") + "\n").utf8).write(to: log)
        var plan = thin ? BCDLogThinner.plan(log) : nil
        _ = try LogUploadCore.pack(log, to: sent, comment: "it stutters", trailer: ["[trace] end"], head: plan.map { [$0.note] } ?? [],
                                   keep: plan == nil ? nil : { plan!.thinner.keep($0) })
        thinned = plan != nil
        text = try gunzip(sent)
    }
}

@Suite("Make big logs smaller")
struct LogThinTests {
    /// A big game's log: 30000 lines of one diagnostic, with BCD's own lines, measurements and Wine's errors among them.
    private static let lines: [String] = {
        var lines = (0..<300).map { "head line \($0) from user@example.com" }
        for i in 0..<30000 {
            lines.append("[thread-stacks]   bt[\(i % 7)] Madeira`server_select+0x\(String(i, radix: 16))")
            if i % 100 == 0 { lines.append(String(format: "[12:00:%02d.%03d] [INFO] [autotune] Game: line %d", i % 60, i % 1000, i)) }
            if i % 500 == 0 { lines.append("[footprint] rev=ml1060 fast phys=\(i) MB") }
            if i % 1000 == 0 { lines.append("0150:err:module:load_dll failed to load L\"x\(i).dll\"") }
        }
        return lines + (0..<400).map { "tail line \($0) 10.0.0.\($0 % 200)" }
    }()
    private static let whole = Result { try SentLog(lines, thin: false) }
    private static let small = Result { try SentLog(lines, thin: true) }

    /// The thinned copy's lines; the last one is empty (the text ends with a newline).
    private func smallLines() throws -> [String] {
        let sent = try Self.small.get().text.components(separatedBy: "\n")
        try #require(sent.count > 704)
        return sent
    }
    /// The log's own lines in it, without the comment, the note and the trailer.
    private func smallBody() throws -> [String] { Array(try smallLines().dropFirst(2).dropLast(2)) }

    @Test("off: every line is sent (scrubbed), the comment first and the trailer last")
    func off() throws {
        let sent = try Self.whole.get()
        #expect(!sent.thinned)
        #expect(sent.text.utf8.filter { $0 == 0x0A }.count == Self.lines.count + 2)
        #expect(sent.text.hasPrefix("[user-comment] it stutters\n"))
        #expect(sent.text.hasSuffix("[trace] end\n"))
        #expect(!sent.text.contains("user@example.com"))
    }

    @Test("on: the comment, then the note, then the log")
    func note() throws {
        let sent = try smallLines()
        #expect(sent[0] == "[user-comment] it stutters")
        #expect(sent[1].hasPrefix("[log-thin] "))
        #expect(sent[1].contains(" of \(Self.lines.count) lines"))
    }

    @Test("the first 300 and the last 400 lines stay, scrubbed")
    func ends() throws {
        let body = try smallBody()
        #expect(Array(body.prefix(300)) == (0..<300).map { "head line \($0) from <email>" })
        #expect(Array(body.suffix(400)) == (0..<400).map { "tail line \($0) <ip>" })
    }

    @Test("BCD's own timestamped lines and its measurement tags stay whole")
    func ownLines() throws {
        let body = try smallBody()
        #expect(body.filter { $0.contains("[INFO] [autotune]") }.count == 300)
        #expect(body.filter { $0.hasPrefix("[footprint]") }.count == 60)
    }

    @Test("a storm of one kind keeps its first 150 and one in 40 after that")
    func storm() throws {
        #expect(try smallBody().filter { $0.hasPrefix("[thread-stacks]") }.count == 150 + (30000 / 40 - 150 / 40))
    }

    @Test("the copy is several times smaller and the trailer still ends it")
    func size() throws {
        #expect(try Self.small.get().text.unicodeScalars.count * 4 < Self.whole.get().text.unicodeScalars.count)
        let sent = try smallLines()
        #expect(sent[sent.count - 2] == "[trace] end")
    }

    @Test("a log under 1.5 MB is sent whole even with the switch on")
    func tiny() throws {
        #expect(try !SentLog(Array(Self.lines.prefix(5000)), thin: true).thinned)
    }
}

@Suite("The [benchmark] line")
struct BenchmarkLineTests {
    private static let samples: [BCDTraceSample] = (0..<100).map { i in
        var s = BCDTraceSample()
        s.t = i + 1
        s.fps = i == 0 ? 0 : Double(i % 10 == 0 ? 20 : 60)
        s.worstMs = i == 50 ? 120 : 17
        s.memoryMB = 1000 + i
        s.freeMB = 3000 - i * 10
        s.swapMB = i
        s.jitMB = 200 + i
        s.thermal = i > 90 ? 2 : 0
        return s
    }
    private func line() throws -> String {
        try #require(BCDBenchmark.line(game: "Some Game", build: "658", samples: Self.samples, switches: ["MADEIRA_PRESENT_FX=1"]))
    }

    @Test("no sample or no frame: no line")
    func noFrames() {
        #expect(BCDBenchmark.line(game: "G", build: "658", samples: [], switches: []) == nil)
        var none = BCDTraceSample()
        none.t = 1
        none.fps = 0
        #expect(BCDBenchmark.line(game: "G", build: "658", samples: [none], switches: []) == nil)
    }

    @Test("the build and the length first, the switches, and the game's name last")
    func ends() throws {
        let line = try line()
        #expect(line.hasPrefix("[benchmark] build=658 seconds=100 "))
        #expect(line.contains(" switches=MADEIRA_PRESENT_FX=1 "))
        #expect(line.hasSuffix(" game=Some Game"))
    }

    @Test("the average and the slowest seconds, over the seconds with frames; the peaks", arguments: [
        "fps-avg=56.4", "fps-1pct=20.0", "fps-5pct=20.0", "fps-min=20.0",
        "worst-ms=120", "peak-mb=1099", "least-free-mb=2010", "swap-peak-mb=99", "jit-peak-mb=299", "heat=serious",
    ])
    func value(part: String) throws {
        #expect(try line().contains(" \(part) "))
    }

    @Test("no switch: none")
    func noSwitch() throws {
        let line = try #require(BCDBenchmark.line(game: "G", build: "1", samples: Self.samples, switches: []))
        #expect(line.contains(" switches=none "))
    }

    @Test("only 1 is on", arguments: [("1", true), (nil, false), ("0", false), ("", false)] as [(String?, Bool)])
    func on(value: String?, expected: Bool) {
        #expect(BCDBenchmark.on(value) == expected)
    }
}
