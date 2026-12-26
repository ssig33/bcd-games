// SPDX-License-Identifier: GPL-3.0-or-later
// Madeira Converter Exception: see LICENSE-EXCEPTION.md

// Line splitting in app/Madeira/LogTail.swift: the lines a tail delivers are those of a plain split of the file, across empty lines,
// CRLF, UTF-8 cut by the 64 KB reads or between writes, a BOM, invalid UTF-8 and NUL; a line over 1 MB is dropped, and so are the
// lines written while the log is hidden.
import Foundation
import Testing
@testable import MadeiraCore

/// The lines the tail must deliver: not empty, valid UTF-8, without the newline.
private func referenceSplit(_ raw: Data) -> [String] {
    var buf = raw
    var out: [String] = []
    while let nlIdx = buf.firstIndex(of: 0x0A) {
        let lineData = buf.prefix(nlIdx)
        buf.removeSubrange(0...nlIdx)
        if let line = String(data: Data(lineData), encoding: .utf8),
           !line.isEmpty {
            out.append(line)
        }
    }
    return out
}

/// What a tail delivered, and a signal each time one of the awaited lines comes.
private final class DeliveredLines {
    private let lock = NSLock()
    private var lines: [String] = []
    private let awaited: [String: DispatchSemaphore]

    init(awaiting: [String]) { awaited = Dictionary(uniqueKeysWithValues: awaiting.map { ($0, DispatchSemaphore(value: 0)) }) }

    func add(_ line: String) {
        lock.withLock { lines.append(line) }
        awaited[line]?.signal()
    }
    func wait(for line: String, seconds: Double) -> Bool { awaited[line]!.wait(timeout: .now() + seconds) == .success }
    var all: [String] { lock.withLock { lines } }
}

private func withLogFile(_ body: (_ path: String) throws -> Void) throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("madeira-logtail-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    try body(folder.appendingPathComponent("log.txt").path)
}

/// The lines a tail delivers for a file that holds `data`.
private func drain(_ data: Data) throws -> [String] {
    let sentinel = "__SENTINEL__"
    var delivered: [String] = []
    try withLogFile { path in
        try (data + Data((sentinel + "\n").utf8)).write(to: URL(fileURLWithPath: path))
        let lines = DeliveredLines(awaiting: [sentinel])
        let tail = LogTail(path: path) { lines.add($0) }
        tail.start()
        defer { tail.stop() }
        try #require(lines.wait(for: sentinel, seconds: 10), "timeout waiting for the sentinel")
        delivered = lines.all
    }
    try #require(delivered.last == sentinel)
    return Array(delivered.dropLast())
}

private func append(_ bytes: [UInt8], to path: String) throws {
    let handle = try FileHandle(forWritingTo: URL(fileURLWithPath: path))
    defer { try? handle.close() }
    try handle.seekToEnd()
    try handle.write(contentsOf: Data(bytes))
}

/// The same lines, byte for byte (== on strings alone takes canonically equal ones for the same).
private func expectSame(_ got: [String], _ expected: [String], sourceLocation: SourceLocation = #_sourceLocation) {
    #expect(got.count == expected.count, sourceLocation: sourceLocation)
    let different = zip(got, expected).enumerated().first { !$1.0.utf8.elementsEqual($1.1.utf8) }
    #expect(different == nil, sourceLocation: sourceLocation)
}

@Suite("Log tail: line splitting")
struct LogTailTests {
    @Test("empty lines, CRLF, multi-byte UTF-8, BOM, invalid UTF-8, NUL")
    func edgeCases() throws {
        let chunks: [[UInt8]] = [
            [],                                                            // empty line
            [],                                                            // consecutive empty line
            Array("plain ascii line".utf8),
            Array("crlf line\r".utf8),
            Array("\r".utf8),                                              // bare CR before LF
            Array("double cr\r\r".utf8),
            Array("jp \u{65E5}\u{672C}\u{8A9E}\u{30ED}\u{30B0}".utf8),
            Array("zh \u{4E2D}\u{6587}\u{65E5}\u{5FD7}".utf8),
            Array("emoji \u{1F3AE}\u{1F680}\u{1F525}".utf8),
            Array("symbols \u{2192} \u{2014} \u{2022}".utf8),
            [0xEF, 0xBB, 0xBF],                                            // BOM-only line
            [0xEF, 0xBB, 0xBF] + Array("bom-prefixed".utf8),               // BOM + text
            [0x61, 0x00, 0x62],                                            // embedded NUL
            [0x00],                                                        // lone NUL
            Array("pre".utf8) + [0x00] + Array("mid".utf8) + [0x00] + Array("post".utf8),
            [0x80],                                                        // lone continuation
            Array("after-lone-cont".utf8),
            [0xFF],                                                        // invalid 0xFF
            [0xFE],                                                        // invalid 0xFE
            [0xC0, 0xAF],                                                  // overlong '/'
            [0xED, 0xA0, 0x80],                                            // UTF-16 surrogate
            [0xF4, 0x90, 0x80, 0x80],                                      // out of Unicode range
            [0xC2],                                                        // truncated 2-byte
            [0xE2, 0x82],                                                  // truncated 3-byte
            [0xF0, 0x9F, 0x98],                                            // truncated 4-byte
            Array("abc".utf8) + [0xFF],                                    // valid + invalid tail
            [0x80] + Array("xyz".utf8),                                    // invalid head + valid
            Array("valid-after-all-invalid".utf8),
            [],
        ]
        var raw = Data()
        for c in chunks {
            raw.append(contentsOf: c)
            raw.append(0x0A)
        }
        let expected = referenceSplit(raw)
        #expect(expected.contains("crlf line\r"), "CRLF must keep trailing CR")
        #expect(expected.contains("\r"), "bare CRLF must yield CR")
        #expect(expected.contains("a\0b"), "embedded NUL must be preserved")
        #expect(expected.contains("\0"), "lone NUL must be preserved")
        #expect(!expected.contains(""), "empty and BOM-only lines must be omitted")
        expectSame(try drain(raw), expected)
    }

    @Test("a 4, 3 and 2-byte character and an ASCII line cut by a 64 KB read")
    func chunkSplits() throws {
        var raw = Data()

        // Pad so a 4-byte emoji (F0 9F 8E AE) starts at byte 65535 (1 byte in chunk 1, 3 bytes in chunk 2).
        let pad1 = 65535 - 10
        raw.append(contentsOf: [UInt8](repeating: 0x61, count: pad1 - 1))
        raw.append(0x0A)
        raw.append(contentsOf: Array("split4-xy:".utf8)) // 10 bytes -> offset now 65535
        try #require(raw.count == 65535)
        raw.append(contentsOf: Array("\u{1F3AE}-ok\n".utf8))

        // Pad so a 3-byte Japanese char (E8 AA 9E) starts at 131070 (2 bytes in chunk 2, 1 byte in chunk 3).
        raw.append(contentsOf: [UInt8](repeating: 0x62, count: 131070 - raw.count - 1))
        raw.append(0x0A)
        try #require(raw.count == 131070)
        raw.append(contentsOf: Array("\u{8A9E}-ok\n".utf8))

        // Pad so a 2-byte UTF-8 char (C3 A9) starts at 196607 (1 byte in chunk 3, 1 byte in chunk 4).
        raw.append(contentsOf: [UInt8](repeating: 0x63, count: 196607 - raw.count - 1))
        raw.append(0x0A)
        try #require(raw.count == 196607)
        raw.append(contentsOf: Array("\u{00E9}-ok\n".utf8))

        // Pad so an ASCII line straddles byte 262144.
        raw.append(contentsOf: [UInt8](repeating: 0x64, count: 262100 - raw.count - 1))
        raw.append(0x0A)
        raw.append(contentsOf: Array((String(repeating: "z", count: 100) + "\n").utf8))

        expectSame(try drain(raw), referenceSplit(raw))
    }

    @Test("a 64 KB read that ends in a newline, and one without any")
    func exactChunk() throws {
        var newline = Data(repeating: 0x79, count: 65535)
        newline.append(0x0A)
        newline.append(contentsOf: Array("after-exact-64k-nl\n".utf8))
        expectSame(try drain(newline), referenceSplit(newline))

        var none = Data(repeating: 0x78, count: 65536)
        none.append(contentsOf: Array("-tail\n".utf8))
        expectSame(try drain(none), referenceSplit(none))
    }

    @Test("a line over 1 MB is dropped, the next one delivered")
    func oversize() throws {
        let before = Array("before-oversize\n".utf8)
        var raw = Data(before)
        // Fill through the end of chunk 17 (17 * 65536 = 1,114,112 > 1,048,576) with no newline.
        raw.append(contentsOf: [UInt8](repeating: 0x41, count: 17 * 65536 - before.count))
        raw.append(contentsOf: Array("after-oversize\n".utf8))
        expectSame(try drain(raw), ["before-oversize", "after-oversize"])
    }

    @Test("a line and a UTF-8 character cut between two writes")
    func incremental() throws {
        try withLogFile { path in
            let rocket = Array("\u{1F680}".utf8) // 4 bytes: F0 9F 9A 80
            try Data(Array("inc-1\npart-".utf8) + rocket[0..<2]).write(to: URL(fileURLWithPath: path))
            let lines = DeliveredLines(awaiting: ["inc-1", "inc-3"])
            let tail = LogTail(path: path) { lines.add($0) }
            tail.start()
            defer { tail.stop() }
            try #require(lines.wait(for: "inc-1", seconds: 5), "timeout waiting for inc-1")
            try append(rocket[2..<4] + Array("-end\ninc-3\n".utf8), to: path)
            try #require(lines.wait(for: "inc-3", seconds: 5), "timeout waiting for inc-3")
            expectSame(lines.all, ["inc-1", "part-\u{1F680}-end", "inc-3"])
        }
    }

    @Test("lines written while the log is hidden are skipped, those after it is shown again delivered")
    func hidden() throws {
        try withLogFile { path in
            try Data("pre-pause\n".utf8).write(to: URL(fileURLWithPath: path))
            let lines = DeliveredLines(awaiting: ["pre-pause", "post"])
            let tail = LogTail(path: path) { lines.add($0) }
            let queue = try #require(Mirror(reflecting: tail).children.first { $0.label == "queue" }?.value as? DispatchQueue)
            tail.start()
            defer { tail.stop() }
            try #require(lines.wait(for: "pre-pause", seconds: 5), "timeout waiting for pre-pause")
            tail.setDisplayPaused(true)
            queue.sync {}   // the pause is asynchronous: a read still under way would deliver lines written before it
            try append(Array("hidden-1\nhidden-2\n".utf8), to: path)
            tail.setDisplayPaused(false)
            // The tail resumes on its own queue, so write until a line comes through.
            var delivered = false
            for _ in 0..<50 where !delivered {
                try append(Array("post\n".utf8), to: path)
                delivered = lines.wait(for: "post", seconds: 0.1)
            }
            try #require(delivered, "timeout waiting for post")
            let got = lines.all
            #expect(got.first == "pre-pause")
            #expect(got.dropFirst().allSatisfy { $0 == "post" })
        }
    }

    @Test("512 KB of Wine, FEX and JIT pool lines")
    func realistic() throws {
        let templates = [
            "[22:02:41.548] [jit-pool] image 0x119810000+0x70000 (ntdll.dll) \u{2192} pool 0x148078000 used=0x17600000/0x23000000",
            "[xp] 22:36:38.872 +35.70 dt=315 cpu=25",
            "0024:err:module:load_dll [dll-missing] rev=ml336 #1 L\"winemac.drv\" status=c0000135",
            "",
            "[22:02:40.904] [ERR] ml1036: no hole fits a 896MB pool \u{2014} SHRINKING to 560MB",
        ]
        var raw = Data()
        var idx = 0
        while raw.count < 512 * 1024 {
            let t = templates[idx % templates.count]
            raw.append(contentsOf: t.isEmpty ? "\n".utf8 : "\(idx): \(t)\n".utf8)
            idx += 1
        }
        expectSame(try drain(raw), referenceSplit(raw))
    }
}
