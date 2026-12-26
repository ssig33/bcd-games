// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright 2026 Madeira contributors
// Madeira Converter Exception: see LICENSE-EXCEPTION.md
// Modified by BCD (thebcd69), 2026-11-05: Madeira's check-ea-store.py for BCD's files (SwiftEA/, BCDEA/): the registry writer, the dates and
// BCD's machine choice compiled and run.
// Portions copyright 2026 ft7t8drgwf-wq: code taken from https://github.com/willfaust/Madeira (pull request #523)
// under GPL-3.0-or-later and modified for BCD in November 2026. See THIRD-PARTY-NOTICES.md.
//
// The experimental EA store, without contacting EA: the registry writer (app/Madeira/SwiftEA/EARegistry.swift), the dates
// (EAClock in app/Madeira/SwiftEA/EAFormats.swift) and the machine a launch reports (app/Madeira/BCDEA/BCDEAMachine.swift).
import Foundation
import Testing
@testable import MadeiraCore

private func text(_ key: String, _ name: String, _ text: String, follows: Bool = false) -> EARegistryValue {
    EARegistryValue(hive: .machine, key: key, name: name, data: .string(text), followsInstall: follows)
}

private let base = "WINE REGISTRY Version 2\n;; All keys relative to \\\\Machine\n\n[Software\\\\Electronic Arts\\\\Origin] 1000\n\"ClientPath\"=\"C:\\\\old.exe\"\n\n[Software\\\\Other] 5\n\"A\"=\"1\"\n"
private let values = [
    text("Software\\Electronic Arts\\EA Desktop", "InstallSuccessful", "true"),
    text("Software\\Electronic Arts\\Origin", "InstallSuccessful", "true"),
    text("Software\\Electronic Arts\\Origin", "ClientPath", "C:\\Windows\\System32\\conhost.exe"),
    text("Software\\BioWare\\Mass Effect", "Install Dir", "C:\\Program Files\\EA Games\\Mass Effect\\", follows: true),
]

@Suite("EA: the registry writer")
struct EARegistryTests {
    @Test("a value's line, as wineserver writes it", arguments: [
        (text("Software\\X", "Install Dir", "C:\\Program Files\\EA Games\\X\\"), "\"Install Dir\"=\"C:\\\\Program Files\\\\EA Games\\\\X\\\\\""),
        (text("Software\\X", "", "a\"b"), "@=\"a\\\"b\""),
        (text("Software\\X", "N", "é"), "\"N\"=\"\\xe9\""),
        (EARegistryValue(hive: .machine, key: "Software\\X", name: "D", data: .dword(255), followsInstall: false), "\"D\"=dword:000000ff"),
    ])
    func line(value: EARegistryValue, expected: String) {
        #expect(EARegistry.line(value) == expected)
    }

    @Test("HKLM\\Software has both registry views; a Wow6432Node key and a user key have one")
    func views() {
        #expect(EARegistry.keys(.machine, "Software\\Electronic Arts\\Origin")
                == ["Software\\Electronic Arts\\Origin", "Software\\Wow6432Node\\Electronic Arts\\Origin"])
        #expect(EARegistry.keys(.machine, "Software\\Wow6432Node\\A") == ["Software\\Wow6432Node\\A"])
        #expect(EARegistry.keys(.user, "Software\\A") == ["Software\\A"])
    }

    @Test("missing keys and values are added, what is there stays")
    func firstWrite() {
        let first = EARegistry.write(values, in: base, now: 2000).text
        #expect(first.contains("[Software\\\\Electronic Arts\\\\EA Desktop] 2000\n\"InstallSuccessful\"=\"true\""))
        #expect(first.contains("[Software\\\\Wow6432Node\\\\Electronic Arts\\\\EA Desktop] 2000"))
        #expect(first.contains("[Software\\\\Electronic Arts\\\\Origin] 1000\n\"ClientPath\"=\"C:\\\\old.exe\"\n\"InstallSuccessful\"=\"true\""))
        #expect(first.contains("\"Install Dir\"=\"C:\\\\Program Files\\\\EA Games\\\\Mass Effect\\\\\""))
        #expect(first.contains("[Software\\\\Other] 5\n\"A\"=\"1\"\n"))
    }

    @Test("a second write changes nothing")
    func secondWrite() {
        let first = EARegistry.write(values, in: base, now: 2000)
        let again = EARegistry.write(values, in: first.text, now: 3000)
        #expect(again.changed == 0)
        #expect(again.text == first.text)
    }

    @Test("a path that follows the install folder is corrected in both views, any other is never replaced")
    func movedInstall() {
        let first = EARegistry.write(values, in: base, now: 2000).text
        let moved = EARegistry.write([text("Software\\BioWare\\Mass Effect", "Install Dir", "C:\\Program Files\\EA Games\\Elsewhere\\", follows: true)],
                                     in: first, now: 4000)
        #expect(moved.changed == 2)
        #expect(moved.text.contains("\\\\Elsewhere\\\\"))
        #expect(!moved.text.contains("\\\\Mass Effect\\\\\\\\\""))
        let kept = EARegistry.write([text("Software\\BioWare\\Mass Effect", "Install Dir", "C:\\Other\\")], in: first, now: 5000)
        #expect(kept.changed == 0)
    }

    private func withPrefix(_ body: (URL) throws -> Void) throws {
        let prefix = FileManager.default.temporaryDirectory.appendingPathComponent("ea-registry-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: prefix, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: prefix) }
        try body(prefix)
    }

    @Test("system.reg is written, and a .bcd-bak copy is kept")
    func files() throws {
        try withPrefix { (prefix: URL) throws in
            let file = prefix.appendingPathComponent("system.reg")
            try Data(base.utf8).write(to: file)
            #expect(try EARegistry.write(values, prefix: prefix) > 0)
            #expect(try String(contentsOf: file, encoding: .utf8).contains("InstallSuccessful"))
            #expect(FileManager.default.fileExists(atPath: prefix.appendingPathComponent("system.reg.bcd-bak").path))
        }
    }

    @Test("a prefix with no registry file yet: nothing written")
    func noFiles() throws {
        try withPrefix { (prefix: URL) throws in
            #expect(try EARegistry.write(values, prefix: prefix) == 0)
        }
    }
}

@Suite("EA: the machine a launch reports")
struct EAMachineTests {
    private func choice(_ lines: [String: String] = [:], nvidia: Bool = false, avx: Bool = false) -> BCDEAMachine.Choice {
        BCDEAMachine.choose(line: { lines[$0] }, nvidiaSwitch: nvidia, avxSwitch: avx)
    }

    @Test("no choice: Apple's GPU 106B:0001, no AVX, plain CPUID")
    func defaults() {
        let c = choice()
        #expect(c.vendor == 0x106B)
        #expect(c.device == 0x0001)
        #expect(!c.avx)
        #expect(!c.classicCPUID)
    }

    @Test("the NVIDIA switch, or DXMT_ENABLE_NVEXT = 1 in the game's lines: 10DE:2544")
    func nvidia() {
        for c in [choice(nvidia: true), choice(["env.DXMT_ENABLE_NVEXT": "1"])] {
            #expect(c.vendor == 0x10DE)
            #expect(c.device == 0x2544)
        }
        #expect(choice(["env.DXMT_ENABLE_NVEXT": "0"]).vendor == 0x106B)
    }

    @Test("a gpu-card line wins over the NVIDIA switch: AMD, or Apple chosen on purpose", arguments: [
        ("amd", 0x1002, 0x73DF), ("apple", 0x106B, 0x0001),
    ])
    func cardOverSwitch(card: String, vendor: Int, device: Int) {
        let c = choice(["env.DXMT_ENABLE_NVEXT": "0", "gpu-card": card], nvidia: true)
        #expect(Int(c.vendor) == vendor)
        #expect(Int(c.device) == device)
    }

    @Test("another card, and one this build does not know")
    func otherCards() {
        #expect(choice(["env.DXMT_ENABLE_NVEXT": "0", "gpu-card": "amd-rx580"]).device == 0x67DF)
        #expect(choice(["env.DXMT_ENABLE_NVEXT": "0", "gpu-card": "no-such-card"]).vendor == 0x106B)
    }

    @Test("AVX: the switch, or MADEIRA_FEX_AVX = 1 or 2 (AVX without AVX2)")
    func avx() {
        #expect(choice(avx: true).avx)
        #expect(choice(["env.MADEIRA_FEX_AVX": "1"]).avx)
        #expect(choice(["env.MADEIRA_FEX_AVX": "2"]).avx)
        #expect(!choice(["env.MADEIRA_FEX_AVX": "0"]).avx)
    }

    /// 2 also adds 1 GB pages in leaf 0x80000001, which the hash does not read.
    @Test("MADEIRA_FEX_CPUID_CLASSIC = 1 or 2: DE and PSE (EDX bits 2 and 3); any other value: plain", arguments: [
        ("1", true), ("2", true), ("3", false), ("0", false), ("11", false), ("22", false), ("yes", false), ("", false),
    ])
    func classicCPUID(value: String, expected: Bool) {
        #expect(choice(["env.MADEIRA_FEX_AVX": "0", "env.MADEIRA_FEX_CPUID_CLASSIC": value]).classicCPUID == expected)
        #expect(BCDEAMachine.classicEDXBits == 0xC)
    }
}

/// Dates are made from numbers: the app builds no ICU date formatter for them, the tests may.
@Suite("EA: dates")
struct EAClockTests {
    private let moment = Date(timeIntervalSince1970: 1793881845)

    @Test("UTC, a fraction, a zone offset, no zone (UTC), a space or padding", arguments: [
        ("2026-11-05T12:30:45Z", 0.0), ("2026-11-05T12:30:45.500Z", 0.5), ("2026-11-05T15:30:45+03:00", 0), ("2026-11-05T07:30:45-0500", 0),
        ("2026-11-05 12:30:45", 0), (" 2026-11-05T12:30:45 ", 0),
    ])
    func parse(text: String, fraction: Double) {
        #expect(EAClock.parse(text) == moment.addingTimeInterval(fraction))
    }

    @Test("a leap day is a date")
    func leapDay() {
        #expect(EAClock.parse("2024-02-29T00:00:00Z") != nil)
    }

    @Test("a wrong day, month, hour or shape is not", arguments: [
        "2025-02-29T00:00:00Z", "2026-13-01T00:00:00Z", "2026-11-05T25:00:00Z", "garbage", "", "2026-11-05T12:30:45Zjunk", "2026-11-05T12:30:45.Z",
    ])
    func rejected(text: String) {
        #expect(EAClock.parse(text) == nil)
    }

    @Test("a licence's start time goes through it")
    func licence() {
        #expect(EALicenseInfo.date("2026-11-05T12:30:45Z") == moment)
    }

    @Test("the same as ISO8601DateFormatter", arguments: [
        "1970-01-01T00:00:00Z", "1999-12-31T23:59:59Z", "2000-02-29T12:00:00Z", "2026-11-05T12:30:45Z", "2038-01-19T03:14:07Z", "2100-03-01T00:00:00Z",
    ])
    func reference(text: String) {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        #expect(EAClock.parse(text) == formatter.date(from: text))
    }

    @Test("the service's system time text, before 1970 and for a value that is no date")
    func utcText() {
        #expect(EAClock.utcText(moment) == "2026-11-05T12:30:45")
        #expect(EAClock.utcText(Date(timeIntervalSince1970: 0)) == "1970-01-01T00:00:00")
        #expect(EAClock.utcText(Date(timeIntervalSince1970: -86_400)) == "1969-12-31T00:00:00")
        #expect(EAClock.utcText(Date(timeIntervalSince1970: .infinity)) == "1970-01-01T00:00:00")
    }

    @Test("5000 moments from 1906 to 2223: the text, and back, agree with the calendar")
    func calendar() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
        var state: UInt64 = 7
        for _ in 0..<5000 {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            let seconds = Double(Int64(bitPattern: state >> 20) % 8_000_000_000 - 2_000_000_000)
            let date = Date(timeIntervalSince1970: seconds)
            let c = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
            let expected = String(format: "%04d-%02d-%02dT%02d:%02d:%02d", c.year!, c.month!, c.day!, c.hour!, c.minute!, c.second!)
            try #require(EAClock.utcText(date) == expected)
            try #require(EAClock.parse(expected) == Date(timeIntervalSince1970: seconds.rounded(.down)))
        }
    }
}
