// SPDX-License-Identifier: GPL-3.0-only
// Copyright 2026 thebcd69 (BCD)
// BCD Material: additional terms under GPL-3.0 section 7 apply; see LICENSE-BCD.md.

// A game that never asks for a controller (a game's own line `pad-auto = 1`): the rules of app/Madeira/BCDPadAuto.swift, and the count
// of controller reads they are fed (app/Madeira/Winios/WiniosGamepad.c).
import Foundation
import MadeiraWinios
import Testing
@testable import MadeiraCore

private func started(now: TimeInterval = 0, reads: UInt64 = 0, preferKeys: Bool = false) -> BCDPadAuto {
    var rule = BCDPadAuto()
    rule.start(now: now, reads: reads, preferKeys: preferKeys)
    return rule
}

private func startedHint(reads: UInt64 = 0) -> BCDLayoutHint {
    var hint = BCDLayoutHint()
    hint.start(now: 0, reads: reads)
    return hint
}

private extension BCDPadAuto {
    /// What the rule decides at each of these seconds.
    mutating func decisions(_ seconds: ClosedRange<Int>, reads: UInt64, padConnected: Bool = true) -> Set<String> {
        var all: Set<String> = []
        for second in seconds { all.insert("\(update(now: Double(second), reads: reads, padConnected: padConnected))") }
        return all
    }
}

@Suite("Controller as keys: the rule")
struct PadAutoRuleTests {
    @Test("the key: only 1 is on")
    func key() {
        for on in ["1", " 1 "] { #expect(BCDPadAuto.on(on)) }
        for off in [nil, "", "0", "on"] { #expect(!BCDPadAuto.on(off)) }
    }

    @Test("a game that never asks: at 25 seconds the controller becomes keys, once; when the game asks later it is a controller again for the run")
    func neverAsks() {
        var rule = started(now: 100)
        #expect(rule.decisions(101...124, reads: 0) == ["none"])
        #expect(!rule.usingKeys)
        #expect(rule.decisions(125...125, reads: 0) == ["useKeys"])
        #expect(rule.usingKeys)
        #expect(rule.decisions(126...500, reads: 0) == ["none"])
        #expect(rule.decisions(501...501, reads: 3) == ["useXInput"])
        #expect(!rule.usingKeys)
        #expect(rule.gameReads)
        #expect(rule.decisions(502...700, reads: 3) == ["none"])
    }

    @Test("reads from before the start do not count; a game that asks within the grace period is left alone for the whole run")
    func asksInTime() {
        var rule = started(reads: 40)
        #expect(rule.decisions(10...10, reads: 40) == ["none"])
        #expect(!rule.gameReads)
        #expect(rule.decisions(20...20, reads: 41) == ["none"])
        #expect(rule.gameReads)
        #expect(rule.decisions(21...200, reads: 41) == ["none"])
        #expect(!rule.usingKeys)
    }

    @Test("without a controller connected nothing is switched, however long; with one, the time already passed counts")
    func noController() {
        var rule = started()
        #expect(rule.decisions(1...300, reads: 0, padConnected: false) == ["none"])
        #expect(rule.decisions(301...301, reads: 0) == ["useKeys"])
    }

    @Test("a game whose last run never asked starts as keys, and goes back the moment it asks")
    func startsAsKeys() {
        var rule = started(reads: 7, preferKeys: true)
        #expect(rule.usingKeys)
        #expect(rule.decisions(1...1, reads: 7) == ["none"])
        #expect(rule.decisions(2...2, reads: 8) == ["useXInput"])
        #expect(!rule.usingKeys)
    }

    @Test("the grace period is the rule's own number")
    func grace() {
        var rule = BCDPadAuto()
        #expect(rule.grace == 25)
        rule.grace = 5
        rule.start(now: 0, reads: 0, preferKeys: false)
        let before = rule.update(now: 4.9, reads: 0, padConnected: true)
        let after = rule.update(now: 5, reads: 0, padConnected: true)
        #expect(before == .none)
        #expect(after == .useKeys)
    }

    @Test("a run that never asked is remembered once by the game's path, whatever its case; a run that asked takes it off the list")
    func remembered() {
        let path = "C:\\Games\\Old\\game.exe"
        var list = BCDPadAuto.remember(path, noReads: true, in: [])
        #expect(BCDPadAuto.remembered("c:\\games\\old\\GAME.EXE", in: list))
        #expect(list.count == 1)
        list = BCDPadAuto.remember(path, noReads: true, in: list)
        #expect(list.count == 1)
        list = BCDPadAuto.remember(path, noReads: false, in: list)
        #expect(list.isEmpty)
        #expect(!BCDPadAuto.remembered(path, in: list))
    }

    @Test("at most 300 games are remembered, the newest")
    func rememberedLimit() {
        let list = (0..<320).reduce(into: [String]()) { $0 = BCDPadAuto.remember("c:\\g\\\($1).exe", noReads: true, in: $0) }
        #expect(list.count == 300)
        #expect(list.first == "c:\\g\\20.exe")
        #expect(list.last == "c:\\g\\319.exe")
    }

    @Test("the words say what the controller is now")
    func words() {
        #expect(BCDPadAuto.switchedToKeys.contains("keyboard and mouse"))
        #expect(BCDPadAuto.switchedBack.contains("a controller again"))
    }
}

@Suite("Controller as keys: the keyboard layout's hint")
struct LayoutHintTests {
    /// The seconds at which the line is shown.
    private func shown(_ hint: inout BCDLayoutHint, _ seconds: ClosedRange<Int>, reads: UInt64 = 0, eligible: Bool = true) -> [Int] {
        var at: [Int] = []
        for second in seconds where hint.update(now: Double(second), reads: reads, eligible: eligible) { at.append(second) }
        return at
    }

    @Test("the on-screen controller, no real one, no reads: the line after 20 seconds, once")
    func once() {
        var hint = startedHint()
        #expect(shown(&hint, 1...99) == [20])
    }

    @Test("the clock runs only while the line could be shown (the menu open, a controller connected, another layout start it again)")
    func clock() {
        var hint = startedHint()
        #expect(shown(&hint, 30...30, eligible: false) == [])
        #expect(shown(&hint, 49...50) == [50])
    }

    @Test("a game that reads the controller at any time ends the matter for the run")
    func reads() {
        var hint = startedHint(reads: 5)
        #expect(shown(&hint, 10...10, reads: 6) == [])
        #expect(shown(&hint, 100...100, reads: 6) == [])
    }

    @Test("a game is told once: its path is kept, whatever its case")
    func told() {
        #expect(BCDLayoutHint.mayTell("C:\\a.exe", told: []))
        let told = BCDLayoutHint.remember("C:\\a.exe", told: [])
        #expect(!BCDLayoutHint.mayTell("c:\\A.EXE", told: told))
        #expect(BCDLayoutHint.remember("C:\\a.exe", told: told) == told)
    }

    @Test("the words say where the keyboard layout is")
    func words() {
        #expect(BCDLayoutHint.text.contains("under Controls"))
    }
}

@Suite("Controller as keys: the engine's count")
struct GamepadReadCountTests {
    // The count belongs to the process and starts at 0: one test, and no other reads a slot.
    @Test("only reads of the four XInput slots count, connected or not")
    func count() {
        #expect(winios_gamepad_read_count() == 0)

        var pad = winios_gamepad()
        pad.connected = 1
        pad.buttons = 0x1000
        winios_gamepad_set_state(0, &pad)
        var hid = winios_hidpad()
        _ = winios_hidpad_get_state(&hid)
        winios_gamepad_set_vibration(0, 1, 2)
        #expect(winios_gamepad_read_count() == 0, "publishing a pad, the HID pad and vibration are not reads")

        var out = winios_gamepad()
        let connected = winios_gamepad_get_state(0, &out)
        #expect(connected == 1)
        #expect(out.buttons == 0x1000)
        #expect(winios_gamepad_read_count() == 1)

        for slot in 1..<4 { _ = winios_gamepad_get_state(Int32(slot), &out) }
        #expect(winios_gamepad_read_count() == 4, "a game asks even with no controller: empty slots count too")

        _ = winios_gamepad_get_state(-1, &out)
        _ = winios_gamepad_get_state(4, &out)
        #expect(winios_gamepad_read_count() == 4, "a slot that does not exist is not read")

        for i in 0..<1000 { _ = winios_gamepad_get_state(Int32(i & 3), nil) }
        #expect(winios_gamepad_read_count() == 1004)
    }
}
