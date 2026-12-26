// SPDX-License-Identifier: GPL-3.0-only
// Copyright 2026 thebcd69 (BCD)
// BCD Material: additional terms under GPL-3.0 section 7 apply; see LICENSE-BCD.md.
// Portions copyright 2026 sky9662: touch acceleration from bcd-games #72, GPL-3.0-only, adapted by BCD on 2026-12-02.

// Players (app/Madeira/BCDPlayers.swift): the key a controller is remembered by, which slot a connecting controller takes, how a
// choice is remembered when two controllers change places, the lines a person's choices make and where they are routed
// (BCDInputProfile.swift), and that with no choice every rule is the first free slot.
import Testing
@testable import MadeiraCore

private let xboxPad = "Xbox Wireless Controller|Xbox One|0"

@Suite("Players: the key a controller is remembered by")
struct PlayerDeviceKeyTests {
    @Test("name, kind and number among the same kind")
    func parts() {
        let key0 = BCDPlayerSlots.deviceKey(vendor: "Xbox Wireless Controller", category: "Xbox One", ordinal: 0)
        let key1 = BCDPlayerSlots.deviceKey(vendor: "Xbox Wireless Controller", category: "Xbox One", ordinal: 1)
        #expect(key0 == "Xbox Wireless Controller|Xbox One|0")
        #expect(key1 == "Xbox Wireless Controller|Xbox One|1")
        #expect(key0 != key1)
        #expect(BCDPlayerSlots.deviceKey(vendor: "DualSense Wireless Controller", category: "DualSense", ordinal: 0) != key0)
    }

    @Test("a bar in a name is replaced, spaces trimmed, a number below zero is zero")
    func cleaned() {
        #expect(BCDPlayerSlots.deviceKey(vendor: "A|B", category: " X ", ordinal: -3) == "A/B|X|0")
    }
}

@Suite("Players: which slot a connecting controller takes")
struct PlayerSlotChoiceTests {
    @Test("no choice: the first free slot, none when all four are taken", arguments: [
        ([false, false, false, false], 0), ([true, false, true, false], 1), ([true, true, true, true], nil), ([], nil),
    ] as [([Bool], Int?)])
    func noChoice(occupied: [Bool], slot: Int?) {
        #expect(BCDPlayerSlots.choose(preferred: [], occupied: occupied) == slot)
    }

    @Test("no choice, every set of taken slots: exactly the first free one", arguments: 0..<16)
    func everyMask(mask: Int) {
        let occupied = (0..<4).map { mask & (1 << $0) != 0 }
        #expect(BCDPlayerSlots.choose(preferred: [], occupied: occupied) == occupied.firstIndex(of: false))
    }

    @Test("a remembered slot is taken when it is free and exists, else the first free one", arguments: [
        ([2], [false, false, false, false], 2),
        ([2], [false, false, true, false], 0),
        ([3, 1], [false, false, false, true], 1),
        ([7, -1], [false, true, true, true], 0),
        ([1], [false], 0),
    ])
    func remembered(preferred: [Int], occupied: [Bool], slot: Int) {
        #expect(BCDPlayerSlots.choose(preferred: preferred, occupied: occupied) == slot)
    }
}

@Suite("Players: remembering a choice")
struct PlayerAssigningTests {
    private let a = "A|k|0", b = "B|k|0", c = "C|k|0"

    @Test("a controller put in a free slot is remembered there, and in one slot only")
    func freeSlot() {
        #expect(BCDPlayerSlots.assigning([:], key: a, to: 1, left: 0, displaced: nil) == [1: a])
        #expect(BCDPlayerSlots.assigning([0: a], key: a, to: 2, left: 0, displaced: nil) == [2: a])
        #expect(BCDPlayerSlots.assigning([0: a], key: a, to: 0, left: 0, displaced: nil) == [0: a])
    }

    @Test("two controllers change places: both are remembered")
    func swapped() {
        #expect(BCDPlayerSlots.assigning([0: a, 1: b], key: b, to: 0, left: 1, displaced: a) == [0: b, 1: a])
        #expect(BCDPlayerSlots.assigning([0: a, 2: c], key: b, to: 2, left: 1, displaced: c) == [0: a, 2: b, 1: c])
        #expect(BCDPlayerSlots.assigning([1: c], key: a, to: 1, left: 0, displaced: c) == [1: a, 0: c])
    }

    @Test("a slot remembered for an absent controller is taken")
    func absent() {
        #expect(BCDPlayerSlots.assigning([0: a, 1: b], key: c, to: 1, left: 2, displaced: nil) == [0: a, 1: c])
    }
}

@Suite("Players: the lines a person's choices make")
struct PlayerSettingsTests {
    private func players(_ lines: [String: String]) -> BCDPlayerSettings { BCDPlayerSettings.parse { lines[$0] } }

    @Test("no lines: nothing remembered, full rumble, the touch controls are Player 1")
    func defaults() {
        let s = players([:])
        #expect(s == BCDPlayerSettings())
        #expect(s.isStandard)
        #expect(s.rumblePercent(2) == 100)
        #expect(s.rumbleScale(0) == 1)
        #expect(s.touchLine == "")
        #expect(s.preferredSlots(for: xboxPad).isEmpty)
    }

    @Test("a remembered controller needs the shape of a key", arguments: [(xboxPad, [1: xboxPad]), ("no bar here", [:]), ("", [:])])
    func pad(line: String, assigned: [Int: String]) {
        #expect(players(["p2-pad": line]).assigned == assigned)
    }

    @Test("rumble: a choice other than full is kept, anything else is the default",
          arguments: [("50", [0: 50]), ("0", [0: 0]), ("100", [:]), ("33", [:]), ("x", [:])])
    func rumble(line: String, expected: [Int: Int]) {
        #expect(players(["p1-rumble": line]).rumble == expected)
    }

    @Test("the percentage and the factor on the motors")
    func rumbleScale() {
        #expect(players(["p3-rumble": "25"]).rumblePercent(2) == 25)
        #expect(players(["p3-rumble": "25"]).rumbleScale(2) == 0.25)
        #expect(players(["p1-rumble": "0"]).rumbleScale(0) == 0)
    }

    @Test("the touch controls' player", arguments: [("2", 1), ("4", 3), ("5", 0), ("0", 0), ("one", 0)])
    func touchPlayer(line: String, slot: Int) {
        #expect(players(["touch-player": line]).touchSlot == slot)
    }

    @Test("touchLine writes what parse reads")
    func touchLine() {
        #expect(players(["touch-player": "3"]).touchLine == "3")
    }

    @Test("the slots a controller was remembered for")
    func preferredSlots() {
        #expect(players(["p1-pad": xboxPad, "p3-pad": xboxPad]).preferredSlots(for: xboxPad) == [0, 2])
    }

    @Test("any choice makes it not the standard", arguments: [("touch-player", "2"), ("p1-rumble", "0"), ("p1-pad", xboxPad)])
    func notStandard(line: String, value: String) {
        #expect(!players([line: value]).isStandard)
    }

    @Test("nine different lines, and rumble choices from full to off")
    func choices() {
        #expect(BCDPlayerSettings.lineNames.count == 9)
        #expect(Set(BCDPlayerSettings.lineNames).count == 9)
        #expect(BCDPlayerSettings.rumbleChoices == [100, 75, 50, 25, 0])
    }

    @Test("words and titles")
    func words() {
        #expect(BCDPlayerWords.rumble(100) == "Full")
        #expect(BCDPlayerWords.rumble(0) == "Off")
        #expect(BCDPlayerWords.rumble(75) == "75%")
        #expect(BCDPlayerSlots.title(0) == "Player 1")
        #expect(BCDPlayerSlots.title(3) == "Player 4")
    }
}

@Suite("Players: routing and the snapshot")
struct PlayerRoutingTests {
    @Test("the lines belong to the players", arguments: ["p2-pad", "touch-player", "p4-rumble"])
    func feature(line: String) {
        #expect(BCDInputLines.feature(of: line) == "players")
    }

    @Test("players are for every game, turbo is for a game")
    func global() {
        #expect(BCDInputLines.global.contains("players"))
        #expect(!BCDInputLines.global.contains("turbo"))
    }

    @Test("full rumble and Player 1 are the absence of a line",
          arguments: [("p1-rumble", "100", ""), ("p1-rumble", "50", "50"), ("touch-player", "1", ""), ("touch-player", "2", "2")])
    func write(setting: String, value: String, line: String) {
        #expect(BCDInputLines.write(setting: setting, value: value) { _, _ in nil }?.value == line)
    }

    @Test("which settings are players' or another input feature's", arguments: [("p3-rumble", true), ("touch-player", true), ("resolution", false)])
    func handles(setting: String, expected: Bool) {
        #expect(BCDInputLines.handles(setting) == expected)
    }

    @Test("an empty snapshot, and one with a controller")
    func snapshot() {
        let empty = BCDPlayersSnapshot()
        #expect(empty.rows.count == 4)
        #expect(empty.connected == 0)
        #expect(empty.listening == nil)
        #expect(empty.touchSlot == 0)
        var one = BCDPlayersSnapshot()
        one.rows[1].name = "Pad"
        #expect(one.connected == 1)
        #expect(BCDPlayerRow(slot: 2).title == "Player 3")
    }
}
