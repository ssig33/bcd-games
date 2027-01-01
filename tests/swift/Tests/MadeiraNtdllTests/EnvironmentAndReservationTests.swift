// SPDX-License-Identifier: GPL-3.0-only
// Copyright 2026 thebcd69 (BCD)
// BCD Material: additional terms under GPL-3.0 section 7 apply; see LICENSE-BCD.md.

// The environment a child process starts with, and the switches of thin reservations (Sources/MadeiraNtdll).
import Foundation
import MadeiraNtdll
import Testing

/// The emulators find the writable alias of their code buffer through WINE_IOS_JIT_RX, _SIZE and _RW. services.exe builds a service's
/// environment from the registry, so RockstarService.exe ran without them and every store into its code buffer was a fault.
struct ChildEnvironmentTests {
    private static let rx = "WINE_IOS_JIT_RX=148000000", size = "WINE_IOS_JIT_SIZE=38000000", rw = "WINE_IOS_JIT_RW=7918c00000"

    /// The entries of the new block and the names added to it, nil when the block stays as it is. `entries` nil: no block at all.
    private func completed(_ entries: [String]?, withoutSize: Bool = false) -> (entries: [String], added: UInt32)? {
        let block = entries.map { entries -> [UInt16] in entries.flatMap { Array($0.utf16) + [0] } + [0] }
        var length = 0, added: UInt32 = 0xffff_ffff
        guard let out = env_with_jit(block, withoutSize ? 1 : 0, &length, &added) else {
            #expect(added == 0)
            return nil
        }
        defer { free(out) }
        let units = Array(UnsafeBufferPointer(start: out, count: length))
        #expect(units.suffix(2) == [0, 0], "the last entry's end and the block's")
        return (units.dropLast(2).split(separator: 0, omittingEmptySubsequences: false).map { String(decoding: $0, as: UTF16.self) }, added)
    }

    @Test func aServiceGetsAllThreeAfterItsOwn() throws {
        let own = [#"PATH=C:\windows"#, #"SystemRoot=C:\windows"#]
        let result = try #require(completed(own))
        #expect(result.entries == own + [Self.rx, Self.size, Self.rw])
        #expect(result.added == 7)
    }

    @Test func aBlockThatHasThemInAnyCaseIsLeftAlone() {
        #expect(completed(["A=1", "wine_ios_jit_rx=1", "Wine_Ios_Jit_Size=2", "WINE_IOS_JIT_RW=3"]) == nil)
    }

    @Test func onlyTheMissingOnesAreAdded() throws {
        let result = try #require(completed([Self.rx, "X=y"]))
        #expect(result.entries == [Self.rx, "X=y", Self.size, Self.rw])
        #expect(result.added == 6)
    }

    @Test func aNameThatOnlyLooksLikeOneDoesNotCount() throws {
        let own = ["WINE_IOS_JIT_RXX=1", "WINE_IOS_JIT_RX", "WINE_IOS_JIT_SIZE=1", "WINE_IOS_JIT_RW=2"]
        let result = try #require(completed(own))
        #expect(result.entries == own + [Self.rx])
        #expect(result.added == 1)
    }

    @Test(arguments: [nil, []] as [[String]?]) func anEmptyBlockOrNone(entries: [String]?) throws {
        let result = try #require(completed(entries))
        #expect(result.entries == [Self.rx, Self.size, Self.rw])
        #expect(result.added == 7)
    }

    @Test func aVariableTheAppLacksIsNotAdded() throws {
        let result = try #require(completed([], withoutSize: true))
        #expect(result.entries == [Self.rx, Self.rw])
        #expect(result.added == 5)
    }
}

/// env.MADEIRA_THIN_RESERVE: a game that reserves 1 GB blocks and commits a few MB of each runs out of address space at the 43rd. With the
/// switch the later blocks get a small real head; a game that commits more than a head would fail, so it is off by default.
struct ThinReservationSwitchTests {
    private struct Config: Equatable {
        var on: Bool, strideMB: UInt, headMB: UInt, afterGB: UInt

        static func read() -> Config {
            var stride: UInt = 0, head: UInt = 0, after: UInt = 0
            let on = thin_config(&stride, &head, &after) == 1
            return Config(on: on, strideMB: stride >> 20, headMB: head >> 20, afterGB: after >> 30)
        }
    }

    private static func set(_ values: [String: String]) {
        for name in ["MADEIRA_THIN_RESERVE", "MADEIRA_THIN_RESERVE_MB", "MADEIRA_THIN_RESERVE_AFTER_GB"] {
            if let value = values[name] { setenv(name, value, 1) } else { unsetenv(name) }
        }
    }

    @Test(arguments: [nil, "", "0", "2", "on"] as [String?]) func onlyOneTurnsItOn(value: String?) async throws {
        let result = try await #require(processExitsWith: .success, observing: [\.standardErrorContent]) { [value = value as String?] in
            Self.set(value.map { ["MADEIRA_THIN_RESERVE": $0] } ?? [:])
            #expect(!Config.read().on)
        }
        #expect(!String(decoding: result.standardErrorContent, as: UTF8.self).contains("[thin]"))
    }

    @Test func onWithA63MBHeadAfter8GBReadOnce() async throws {
        let result = try await #require(processExitsWith: .success, observing: [\.standardErrorContent]) {
            Self.set(["MADEIRA_THIN_RESERVE": "1"])
            let expected = Config(on: true, strideMB: 64, headMB: 63, afterGB: 8)
            #expect(Config.read() == expected)
            Self.set(["MADEIRA_THIN_RESERVE": "0", "MADEIRA_THIN_RESERVE_MB": "128"])
            #expect(Config.read() == expected)
        }
        #expect(String(decoding: result.standardErrorContent, as: UTF8.self).components(separatedBy: "[thin] on").count == 2, "one line")
    }

    @Test(arguments: [("128", 128), ("16", 16), ("2", 16), ("512", 512), ("9999", 512)] as [(String, UInt)])
    func theStrideStaysBetween16And512MB(value: String, stride: UInt) async {
        await #expect(processExitsWith: .success) { [value = value as String, stride = stride as UInt] in
            Self.set(["MADEIRA_THIN_RESERVE": "1", "MADEIRA_THIN_RESERVE_MB": value, "MADEIRA_THIN_RESERVE_AFTER_GB": "4"])
            #expect(Config.read() == Config(on: true, strideMB: stride, headMB: stride - 1, afterGB: 4))
        }
    }
}
