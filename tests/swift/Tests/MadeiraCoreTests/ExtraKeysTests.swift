// SPDX-License-Identifier: GPL-3.0-only
// Copyright 2026 thebcd69 (BCD)
// BCD Material: additional terms under GPL-3.0 section 7 apply; see LICENSE-BCD.md.

// The extra keys (app/Madeira/BCDExtraKeys.swift): which key code every extra key sends, in which order and how long it is
// held, and how a latched modifier behaves.
import Testing
@testable import MadeiraCore

/// "0ms v12 70ms ^12": each step's time, down (v) or up (^), and key code.
private func codes(_ steps: [BCDKeyStep]) -> String {
    steps.map { "\($0.delay)ms \($0.down ? "v" : "^")\(String($0.vk, radix: 16))" }.joined(separator: " ")
}

@Suite("Extra keys: the keys")
struct ExtraKeysTableTests {
    @Test("every key has its own id")
    func ids() {
        #expect(Set(BCDExtraKeys.all.map(\.id)).count == BCDExtraKeys.all.count)
    }

    @Test("the floating bar and the keyboard bar's second page: each id is a key, none twice",
          arguments: [BCDExtraKeys.barIDs, BCDExtraKeys.keyboardPageIDs])
    func bars(ids: [String]) {
        #expect(ids.allSatisfy { BCDExtraKeys.key($0) != nil })
        #expect(Set(ids).count == ids.count)
    }

    @Test("both bars have the keys a game needs (Esc is on the keyboard bar's first page)",
          arguments: ["ctrl", "alt", "shift", "esc", "alt-tab", "alt-enter", "win", "del"] + (1...12).map { "f\($0)" })
    func needed(id: String) {
        #expect(BCDExtraKeys.barIDs.contains(id))
        #expect(BCDExtraKeys.keyboardPageIDs.contains(id) || id == "esc")
    }

    @Test("virtual-key codes", arguments: [
        ("esc", Int32(0x1B)), ("tab", 0x09), ("enter", 0x0D), ("space", 0x20), ("del", 0x2E), ("ins", 0x2D), ("win", 0x5B),
        ("home", 0x24), ("end", 0x23), ("pgup", 0x21), ("pgdn", 0x22), ("left", 0x25), ("up", 0x26), ("right", 0x27), ("down", 0x28),
    ])
    func code(id: String, vk: Int32) {
        #expect(BCDExtraKeys.key(id)?.action == .tap(vk))
    }

    @Test("F1 to F12 are 0x70 to 0x7B", arguments: 1...12)
    func functionKey(n: Int) {
        #expect(BCDExtraKeys.key("f\(n)")?.action == .tap(0x6F + Int32(n)))
    }

    @Test("Ctrl, Alt and Shift are the modifiers, no more")
    func modifiers() {
        #expect(BCDExtraKeys.key("ctrl")?.action == .modifier(0x11))
        #expect(BCDExtraKeys.key("alt")?.action == .modifier(0x12))
        #expect(BCDExtraKeys.key("shift")?.action == .modifier(0x10))
        #expect(BCDExtraKeys.all.filter(\.isModifier).count == 3)
    }

    @Test("Alt+Tab and Alt+Enter are Alt with a key")
    func combinations() {
        #expect(BCDExtraKeys.key("alt-tab")?.action == .chord([0x12], 0x09))
        #expect(BCDExtraKeys.key("alt-enter")?.action == .chord([0x12], 0x0D))
    }
}

@Suite("Extra keys: how a key reaches the game")
struct ExtraKeysStepsTests {
    @Test("a tap: down, held 70 ms, up")
    func tap() {
        let steps = BCDExtraKeys.steps(.tap(0x74))
        #expect(codes(steps) == "0ms v74 70ms ^74")
        #expect(BCDModifierLatches.duration(steps) == 70)
    }

    @Test("Alt+Tab: Alt down, Tab after 30 ms, held 70 ms, Alt up 30 ms later")
    func altTab() {
        #expect(codes(BCDExtraKeys.steps(.chord([0x12], 0x09))) == "0ms v12 30ms v9 100ms ^9 130ms ^12")
    }

    @Test("Alt+Tab with Alt already held leaves Alt alone")
    func altTabHeld() {
        #expect(codes(BCDExtraKeys.steps(.chord([0x12], 0x09), held: [0x12])) == "0ms v9 70ms ^9")
    }

    @Test("a two-modifier chord lets go in reverse")
    func twoModifiers() {
        #expect(codes(BCDExtraKeys.steps(.chord([0x11, 0x12], 0x2E))) == "0ms v11 0ms v12 30ms v2e 100ms ^2e 130ms ^12 130ms ^11")
    }

    @Test("a modifier has no steps of its own")
    func modifier() {
        #expect(BCDExtraKeys.steps(.modifier(0x11)).isEmpty)
    }

    @Test("every down has its up, steps are in time order, and a held modifier is not pressed again",
          arguments: BCDExtraKeys.all.filter { !$0.isModifier }.map(\.id), [Set<Int32>(), [0x11], [0x12], [0x10, 0x11]])
    func balanced(id: String, held: Set<Int32>) throws {
        let steps = BCDExtraKeys.steps(try #require(BCDExtraKeys.key(id)).action, held: held)
        var down: [Int32: Int] = [:]
        for s in steps { down[s.vk, default: 0] += s.down ? 1 : -1 }
        #expect(down.values.allSatisfy { $0 == 0 })
        #expect(zip(steps, steps.dropFirst()).allSatisfy { $0.delay <= $1.delay })
        #expect(!steps.contains { held.contains($0.vk) })
    }
}

@Suite("Extra keys: the latches")
struct ExtraKeysLatchTests {
    @Test("no latch at the start")
    func start() {
        let latches = BCDModifierLatches()
        #expect(latches.isEmpty)
        #expect(latches.held.isEmpty)
    }

    @Test("a tap holds Ctrl for one key, a second tap lets it go")
    func tap() {
        var latches = BCDModifierLatches()
        let first = latches.tap(0x11)
        #expect(codes(first) == "0ms v11")
        #expect(latches.states[0x11] == .once)
        let second = latches.tap(0x11)
        #expect(codes(second) == "0ms ^11")
        #expect(latches.isEmpty)
    }

    @Test("a long press locks Alt, a second long press lets it go")
    func longPress() {
        var latches = BCDModifierLatches()
        let first = latches.longPress(0x12)
        #expect(codes(first) == "0ms v12")
        #expect(latches.states[0x12] == .locked)
        let second = latches.longPress(0x12)
        #expect(codes(second) == "0ms ^12")
        #expect(latches.isEmpty)
    }

    @Test("a long press on a held one locks it without a second down, and a tap on a locked one lets it go")
    func lockHeld() {
        var latches = BCDModifierLatches()
        _ = latches.tap(0x11)
        let lock = latches.longPress(0x11)
        #expect(lock.isEmpty)
        #expect(latches.states[0x11] == .locked)
        let tap = latches.tap(0x11)
        #expect(codes(tap) == "0ms ^11")
        #expect(latches.isEmpty)
    }

    @Test("after a key the one-key Ctrl goes up when the key's steps end, the locked Shift stays until release all")
    func afterAKey() {
        var latches = BCDModifierLatches()
        _ = latches.tap(0x11)          // once
        _ = latches.longPress(0x10)    // locked
        let after = latches.keyPressed(after: 100)
        #expect(codes(after) == "100ms ^11")
        #expect(latches.states == [0x10: .locked])
        let nothingHeld = latches.keyPressed(after: 10)
        #expect(nothingHeld.isEmpty)
        let all = latches.releaseAll()
        #expect(codes(all) == "0ms ^10")
        #expect(latches.isEmpty)
        let twice = latches.releaseAll()
        #expect(twice.isEmpty)
    }

    @Test("Ctrl held for one key, then F5: Ctrl is down before F5 and up after it")
    func ctrlF5() {
        var latches = BCDModifierLatches()
        var posts = latches.tap(0x11)
        let f5 = BCDExtraKeys.steps(.tap(0x74), held: latches.held)
        posts += f5 + latches.keyPressed(after: BCDModifierLatches.duration(f5) + BCDExtraKeys.modifierTail)
        #expect(codes(posts) == "0ms v11 0ms v74 70ms ^74 100ms ^11")
        #expect(BCDModifierLatches.duration(f5) == 70)
    }
}
