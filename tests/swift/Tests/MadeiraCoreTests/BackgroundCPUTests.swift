// SPDX-License-Identifier: GPL-3.0-only
// Copyright 2026 thebcd69 (BCD)
// BCD Material: additional terms under GPL-3.0 section 7 apply; see LICENSE-BCD.md.

// Settings > Memory & performance > In the background > "CPU limit in the background" (app/Madeira/BCDBackgroundCPU.swift): what the
// row reads, writes, offers and says.
import Foundation
import Testing
@testable import MadeiraCore

private typealias C = BCDBackgroundCPU

@Suite("CPU limit in the background")
struct BackgroundCPUTests {
    /// What the engine does with bcd.cfg's value (BackgroundRun.cpuPercent), as the engine writes it.
    private func engine(_ raw: String?) -> Int32 {
        guard let raw, let v = Int32(raw) else { return 50 }
        return max(0, v)
    }

    @Test("the key is background-cpu and its standard is 50% of one core")
    func key() {
        #expect(C.key == "background-cpu")
        #expect(C.standardPercent == 50)
    }

    @Test("what the row reads is what the engine takes, for every kind of value (junk is 50, a negative is no cap)", arguments: [
        nil, "", " ", "50", "050", "65", "80", "100", "0", "-5", "150", "abc", "6 5", "65 ", "2147483647", "99999999999", "1.5", "+65",
    ] as [String?])
    func effective(raw: String?) {
        #expect(C.effective(raw) == Int(engine(raw)))
    }

    @Test("no line, junk and a hand-typed 50 show as the standard, the other values as plain numbers", arguments: [
        (nil, ""), ("", ""), ("50", ""), ("abc", ""), ("050", ""),
        ("65", "65"), ("0", "0"), ("100", "100"), ("150", "150"), ("065", "65"),
    ] as [(String?, String)])
    func rowValue(raw: String?, expected: String) {
        #expect(C.rowValue(raw) == expected)
    }

    @Test("the standard writes no line at all; the others write their number",
          arguments: [("", nil), ("50", nil), ("65", "65"), ("0", "0"), ("100", "100")] as [(String, String?)])
    func stored(value: String, expected: String?) {
        #expect(C.stored(value) == expected)
    }

    @Test("the default: no line, and the engine holds BCD to 50%")
    func standard() {
        #expect(C.stored("") == nil)
        #expect(C.effective(C.stored("")) == 50)
    }

    @Test("the row offers the standard first, then 65%, 80%, 100% and No limit")
    func choices() {
        let offered = C.choices(current: "")
        #expect(offered.map(\.value) == ["", "65", "80", "100", "0"])
        #expect(offered.map(\.label) == ["50% (standard)", "65%", "80%", "100%", "No limit"])
    }

    @Test("a value set by hand stays reachable; one the row offers is not offered twice")
    func current() {
        #expect(C.choices(current: "40").map(\.value) == ["", "65", "80", "100", "0", "40"])
        #expect(C.choices(current: "40").last?.label == "40%")
        #expect(C.choices(current: "80").count == 5)
    }

    @Test("every choice writes what it says (0 is no cap), and reads back as itself")
    func roundTrip() throws {
        for choice in C.choices(current: "") {
            let percent = choice.value.isEmpty ? 50 : try #require(Int(choice.value))
            #expect(C.effective(C.stored(choice.value)) == percent)
            #expect(C.rowValue(C.stored(choice.value)) == choice.value)
        }
    }

    @Test("the words say what it does, the iOS limit, when it applies and when it is used")
    func words() {
        #expect(C.title == "CPU limit in the background")
        for part in ["50%", "80%", "next time you leave BCD", "Keep a game running", "Keep downloads running"] {
            #expect(C.note.contains(part))
        }
    }

    @Test("the words name no old name and no person")
    func clean() {
        #expect(!(C.note + C.title).localizedCaseInsensitiveContains("madeira"))
        #expect(!C.note.contains("@"))
    }
}
