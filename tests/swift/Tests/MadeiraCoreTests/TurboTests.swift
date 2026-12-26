// SPDX-License-Identifier: GPL-3.0-only
// Copyright 2026 thebcd69 (BCD)
// BCD Material: additional terms under GPL-3.0 section 7 apply; see LICENSE-BCD.md.

// Turbo and macros (app/Madeira/BCDTurbo.swift, with BCDKeyNames.swift and BCDInputPrefs.swift): the lines a game's turbo and
// macros make, the clock that decides when a held input is down, the controller gate, the macro player's three modes, the presses
// BCD itself makes, and the repeat of a touch control's key or mouse button.
import Foundation
import Testing
@testable import MadeiraCore

private func turbo(_ lines: [String: String]) -> BCDTurboSettings { BCDTurboSettings.parse { lines[$0] } }
private func macros(_ lines: [String: String]) -> BCDMacroSettings { BCDMacroSettings.parse { lines[$0] } }
private func pad(_ inputs: BCDPadInput...) -> BCDPadBits {
    var bits = BCDPadBits()
    inputs.forEach { bits.press($0) }
    return bits
}

@Suite("Turbo: key names")
struct TurboKeyNamesTests {
    @Test("a key's name, any case, spaces around; an unknown one is nothing", arguments: [
        ("space", 0x20), (" E ", 0x45), ("F5", 0x74), ("7", 0x37), ("nonsense", nil), ("", nil),
    ] as [(String, Int32?)])
    func vk(name: String, code: Int32?) {
        #expect(BCDKeyNames.vk(name) == code)
    }

    @Test("a list drops unknown names and repeats, and has eight at most")
    func list() {
        #expect(BCDKeyNames.parseList("space, e, E, f, nope, 9") == [0x20, 0x45, 0x46, 0x39])
        #expect(BCDKeyNames.parseList((1...20).map { _ in "a" }.joined(separator: ",")) == [0x41])
        #expect(BCDKeyNames.parseList("a,b,c,d,e,f,g,h,i,j").count == 8)
    }

    @Test("listText reads back")
    func listText() {
        #expect(BCDKeyNames.listText([0x20, 0x45, 0x74]) == "space, e, f5")
        #expect(BCDKeyNames.parseList(BCDKeyNames.listText([0x20, 0x45, 0x74])) == [0x20, 0x45, 0x74])
    }

    @Test("19 named keys, 26 letters, 10 digits, 12 function keys, each with its own name and code")
    func table() {
        #expect(BCDKeyNames.table.count == 19 + 26 + 10 + 12)
        #expect(Set(BCDKeyNames.table.map(\.name)).count == BCDKeyNames.table.count)
        #expect(Set(BCDKeyNames.table.map(\.vk)).count == BCDKeyNames.table.count)
    }
}

@Suite("Turbo: the preferences store")
struct TurboPrefsTests {
    @Test("lines are kept by the game's path and the feature, and leave nothing behind when emptied")
    func store() throws {
        let suite = "bcd.turbo.test.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let prefs = BCDInputPrefs(defaults: defaults)
        let game = "C:\\g.exe"
        #expect(prefs.lines("turbo", game: game).isEmpty)
        prefs.set("turbo", game: game, line: "turbo", value: "a,rt")
        prefs.set("turbo", game: game, line: "turbo-rate", value: "15")
        #expect(prefs.lines("turbo", game: game) == ["turbo": "a,rt", "turbo-rate": "15"])
        #expect(prefs.lines("turbo", game: "C:\\other.exe").isEmpty)
        #expect(prefs.lines("look", game: game).isEmpty)
        prefs.set("turbo", game: game, line: "turbo-rate", value: "")
        #expect(prefs.lines("turbo", game: game) == ["turbo": "a,rt"])
        prefs.set("turbo", game: game, line: "turbo", value: "")
        #expect(defaults.dictionary(forKey: "bcd.input.turbo") == nil)
    }
}

@Suite("Turbo: settings")
struct TurboSettingsTests {
    private let list = turbo(["turbo": "rt, A ,mouse-left", "turbo-keys": "space,e", "turbo-rate": "15"])

    @Test("no lines: off, ten a second")
    func defaults() {
        #expect(turbo([:]) == BCDTurboSettings())
        #expect(!turbo([:]).isOn)
        #expect(turbo([:]).rate == 10)
    }

    @Test("a list of names, in the order of the buttons; pad, mouse and keys count")
    func names() {
        #expect(list.pad == [.a, .rt])
        #expect(list.mouseLeft)
        #expect(!list.mouseRight)
        #expect(list.keys == [0x20, 0x45])
        #expect(list.rate == 15)
        #expect(list.padOn)
        #expect(list.touchOn)
        #expect(list.isOn)
    }

    @Test("holds(name:)", arguments: [("a", true), ("mouse-left", true), ("b", false), ("mouse-right", false)])
    func holds(name: String, expected: Bool) {
        #expect(list.holds(name: name) == expected)
    }

    @Test("only the main ten inputs can repeat, and a name twice is one")
    func padNames() {
        #expect(turbo(["turbo": "start,up,nope"]).pad.isEmpty)
        #expect(turbo(["turbo": "a,a,a"]).pad == [.a])
    }

    @Test("the rate is kept in range, a bad one is the default", arguments: [("1", 2), ("99", 30), ("x", 10)])
    func rate(line: String, expected: Int) {
        #expect(turbo(["turbo-rate": line]).rate == expected)
    }

    @Test("a key alone is for the touch controls")
    func keyAlone() {
        #expect(turbo(["turbo-keys": "space"]).touchOn)
        #expect(!turbo(["turbo-keys": "space"]).padOn)
    }

    @Test("switching a name on or off keeps the order of the buttons; one that cannot repeat is not added", arguments: [
        ("", "x", true, "x"), ("x", "a", true, "a,x"), ("a,x", "a", false, "x"),
        ("x", "mouse-left", true, "x,mouse-left"), ("", "mouse-right", true, "mouse-right"),
        ("mouse-left,mouse-right", "mouse-left", false, "mouse-right"), ("", "start", true, ""),
    ])
    func toggled(line: String, name: String, on: Bool, expected: String) {
        #expect(BCDTurboSettings.toggled(line, name: name, on: on) == expected)
    }

    @Test("a toggled line reads back")
    func toggledReadsBack() {
        #expect(turbo(["turbo": BCDTurboSettings.toggled("a,rt", name: "b", on: true)]).pad == [.a, .b, .rt])
    }

    @Test("every offered rate is in range")
    func choices() {
        #expect(BCDTurboSettings.rateChoices.allSatisfy(BCDTurboSettings.rateRange.contains))
    }
}

@Suite("Turbo: the clock")
struct TurboClockTests {
    @Test("periods in milliseconds", arguments: [(10, 100), (30, 33), (5, 200)])
    func period(rate: Int, millis: Int) {
        #expect(BCDTurboClock.period(rate: rate) == millis)
    }

    @Test("down at once for half a period, up, and down again at the next; a clock that ran backwards holds it down",
          arguments: [(0, true), (49, true), (50, false), (99, false), (100, true), (-5, true)])
    func isDown(elapsed: Int, down: Bool) {
        #expect(BCDTurboClock.isDown(elapsed: elapsed, rate: 10) == down)
    }

    @Test("ten a second is down half the time")
    func half() {
        #expect((0..<1000).filter { BCDTurboClock.isDown(elapsed: $0, rate: 10) }.count == 500)
    }

    @Test("twenty a second gives twenty presses")
    func presses() {
        var edges = 0
        var last = true
        for e in 0..<1000 {
            let down = BCDTurboClock.isDown(elapsed: e, rate: 20)
            if down && !last { edges += 1 }
            last = down
        }
        #expect((19...20).contains(edges))    // the first press is not an edge
    }
}

@Suite("Turbo: the controller gate")
struct TurboGateTests {
    private let settings = turbo(["turbo": "a,rt"])

    @Test("A held: down at once, up in the second half of the period, down at the next; let go and held again, a fresh period")
    func button() {
        var gate = BCDTurboGate()
        var bits = pad(.a)
        var again = gate.apply(settings, &bits, now: 1000)
        #expect(again)
        #expect(bits.holds(.a))
        bits = pad(.a)
        _ = gate.apply(settings, &bits, now: 1060)
        #expect(!bits.holds(.a))
        bits = pad(.a)
        _ = gate.apply(settings, &bits, now: 1100)
        #expect(bits.holds(.a))
        bits = BCDPadBits()
        again = gate.apply(settings, &bits, now: 1110)
        #expect(!again)
        #expect(bits.isEmpty)
        bits = pad(.a)
        _ = gate.apply(settings, &bits, now: 5000)
        #expect(bits.holds(.a))
        bits = pad(.b)    // not on the list: untouched
        again = gate.apply(settings, &bits, now: 5010)
        #expect(!again)
        #expect(bits.holds(.b))
    }

    @Test("a trigger keeps its own value in the down half and is let go in the up half; under a quarter it is not held")
    func trigger() {
        var gate = BCDTurboGate()
        var bits = BCDPadBits(rt: 200)
        _ = gate.apply(settings, &bits, now: 6000)
        #expect(bits.rt == 200)
        bits = BCDPadBits(rt: 200)
        _ = gate.apply(settings, &bits, now: 6060)
        #expect(bits.rt == 0)
        bits = BCDPadBits(rt: 30)
        let again = gate.apply(settings, &bits, now: 7000)
        #expect(!again)
        #expect(bits.rt == 30)
    }

    @Test("each input is gated on its own")
    func separate() {
        var gate = BCDTurboGate()
        var bits = pad(.a, .b)
        _ = gate.apply(settings, &bits, now: 0)
        bits = pad(.a, .b)
        _ = gate.apply(settings, &bits, now: 60)
        #expect(!bits.holds(.a))
        #expect(bits.holds(.b))
    }
}

@Suite("Macros: the lines")
struct MacroSettingsTests {
    @Test("a button and its steps")
    func one() throws {
        let m = macros(["macro1-button": "r3", "macro1-steps": "a, a, lb+a, -, b"]).macros
        #expect(m.count == 1)
        let macro = try #require(m.first)
        #expect(macro.trigger == .r3)
        #expect(macro.mode == .once)
        #expect(macro.steps == [[.a], [.a], [.lb, .a], [], [.b]])
    }

    @Test("no macro without a button of the main ten and a step that presses something", arguments: [
        [:], ["macro1-button": "r3"], ["macro1-steps": "a"], ["macro1-button": "start", "macro1-steps": "a"],
        ["macro1-button": "r3", "macro1-steps": "-, -"],
    ])
    func none(lines: [String: String]) {
        #expect(macros(lines).macros.isEmpty)
        #expect(!macros(lines).isOn)
    }

    @Test("three modes, anything else is once", arguments: [("repeat", BCDMacro.Mode.repeating), ("hold", .hold), ("wat", .once)])
    func mode(line: String, expected: BCDMacro.Mode) throws {
        let macro = try #require(macros(["macro2-button": "l3", "macro2-steps": "x", "macro2-mode": line]).macros.first)
        #expect(macro.mode == expected)
    }

    @Test("slots one and three")
    func slots() {
        #expect(macros(["macro1-button": "r3", "macro1-steps": "a", "macro3-button": "l3", "macro3-steps": "b"]).macros.map(\.trigger) == [.r3, .l3])
    }

    @Test("the step time is kept in range, and reaches the macro")
    func stepTime() throws {
        #expect(macros(["macro-step": "10"]).stepMillis == 20)
        #expect(macros(["macro-step": "9999"]).stepMillis == 500)
        #expect(macros([:]).stepMillis == 60)
        let macro = try #require(macros(["macro1-button": "r3", "macro1-steps": "a", "macro-step": "100"]).macros.first)
        #expect(macro.stepMillis == 100)
    }

    @Test("steps: any case, comma, semicolon or new line between; a step with an unknown name is dropped whole; a name twice is one",
          arguments: [
              ("a, nope, b", [[.a], [.b]]), ("a+nope, b", [[.b]]), ("a+a+b", [[.a, .b]]), ("A; B\nLB+X", [[.a], [.b], [.lb, .x]]),
          ] as [(String, [[BCDPadInput]])])
    func steps(text: String, expected: [[BCDPadInput]]) {
        #expect(BCDMacroSettings.parseSteps(text) == expected)
    }

    @Test("no more than twelve steps")
    func twelve() {
        #expect(BCDMacroSettings.parseSteps((1...30).map { _ in "a" }.joined(separator: ",")).count == 12)
    }

    @Test("stepsText reads back")
    func stepsText() {
        let text = BCDMacroSettings.stepsText([[.a], [], [.lb, .x]])
        #expect(text == "a, -, lb+x")
        #expect(BCDMacroSettings.parseSteps(text) == [[.a], [], [.lb, .x]])
    }

    @Test("ten different lines")
    func lineNames() {
        #expect(BCDMacroSettings.lineNames.count == 10)
        #expect(Set(BCDMacroSettings.lineNames).count == 10)
    }
}

@Suite("Macros: playing")
struct MacroPlayerTests {
    private let once = BCDMacro(trigger: .r3, mode: .once, steps: [[.a], [.a], [.b]], stepMillis: 50)
    private let idle = BCDPadBits()

    @Test("three steps of 50 ms and 50 ms between them: each is pressed for the step time, then let go; nothing before or after")
    func output() {
        #expect(once.total == 300)
        #expect(once.output(at: 0).holds(.a))
        #expect(once.output(at: 49).holds(.a))
        #expect(once.output(at: 50).isEmpty)
        #expect(once.output(at: 99).isEmpty)
        #expect(once.output(at: 100).holds(.a))
        #expect(once.output(at: 200).holds(.b))
        #expect(once.output(at: 250).isEmpty)
        #expect(once.output(at: 300).isEmpty)
        #expect(once.output(at: -1).isEmpty)
    }

    @Test("once: a press plays the run to its end, and another run needs another press")
    func playOnce() {
        var player = BCDMacroPlayer()
        let r3 = pad(.r3)
        var r = player.process([once], raw: idle, now: 0)
        #expect(r.swallowed == [.r3])
        #expect(r.add.isEmpty)
        #expect(!r.active)
        r = player.process([once], raw: r3, now: 1000)      // the first step starts at once
        #expect(r.add.holds(.a))
        #expect(r.active)
        r = player.process([once], raw: r3, now: 1060)      // held: the run goes on by itself
        #expect(r.add.isEmpty)
        #expect(r.active)
        r = player.process([once], raw: idle, now: 1110)    // released: it plays to the end
        #expect(r.add.holds(.a))
        #expect(r.active)
        r = player.process([once], raw: idle, now: 1210)
        #expect(r.add.holds(.b))
        r = player.process([once], raw: idle, now: 1300)
        #expect(r.add.isEmpty)
        #expect(!r.active)
        r = player.process([once], raw: r3, now: 1310)      // pressed again: a new run
        #expect(r.add.holds(.a))
        r = player.process([once], raw: r3, now: 1700)      // still held after the end: no other run
        #expect(r.add.isEmpty)
        #expect(!r.active)
        _ = player.process([once], raw: idle, now: 1710)
        r = player.process([once], raw: r3, now: 1720)      // let go and pressed again
        #expect(r.add.holds(.a))
        _ = player.process([once], raw: r3, now: 1750)
        r = player.process([once], raw: r3, now: 1760)      // pressing during a run changes nothing
        #expect(r.active)
    }

    @Test("repeat: the steps play again and again while the button is held, from the first one at each press")
    func playRepeat() {
        let macro = BCDMacro(trigger: .l3, mode: .repeating, steps: [[.x]], stepMillis: 40)
        var player = BCDMacroPlayer()
        let l3 = pad(.l3)
        var r = player.process([macro], raw: l3, now: 0)
        #expect(r.add.holds(.x))
        #expect(r.active)
        r = player.process([macro], raw: l3, now: 40)       // the gap
        #expect(r.add.isEmpty)
        r = player.process([macro], raw: l3, now: 80)
        #expect(r.add.holds(.x))
        r = player.process([macro], raw: idle, now: 85)     // released: it stops at once
        #expect(r.add.isEmpty)
        #expect(!r.active)
        r = player.process([macro], raw: l3, now: 500)
        #expect(r.add.holds(.x))
    }

    @Test("hold: a press holds every input of the steps, the next lets them go; reset forgets a hold")
    func playHold() {
        let macro = BCDMacro(trigger: .r3, mode: .hold, steps: [[.l3], [.lb]], stepMillis: 50)
        var player = BCDMacroPlayer()
        let r3 = pad(.r3)
        var r = player.process([macro], raw: idle, now: 0)
        #expect(r.add.isEmpty)
        r = player.process([macro], raw: r3, now: 10)
        #expect(r.add.holds(.l3))
        #expect(r.add.holds(.lb))
        #expect(r.swallowed == [.r3])
        r = player.process([macro], raw: idle, now: 20)     // the button is let go: still held
        #expect(r.add.holds(.l3))
        r = player.process([macro], raw: r3, now: 30)
        #expect(r.add.isEmpty)
        _ = player.process([macro], raw: idle, now: 40)
        r = player.process([macro], raw: r3, now: 50)
        #expect(r.add.holds(.l3))
        player.reset()
        r = player.process([macro], raw: idle, now: 60)
        #expect(r.add.isEmpty)
    }
}

@Suite("Turbo and macros: everything in one pass")
struct PadExtrasTests {
    @Test("nothing configured: the hook has no work and changes nothing")
    func plain() {
        var extras = BCDPadExtras()
        #expect(!extras.needsSample)
        #expect(!extras.configured)
        var bits = BCDPadBits(buttons: 0xFFFF, lt: 12, rt: 255)
        let before = bits
        let more = extras.process(&bits, now: 99)
        #expect(bits == before)
        #expect(!more)
    }

    @Test("turbo on A, a macro on R3 and an injected press together, then cleared")
    func together() {
        var extras = BCDPadExtras()
        extras.configure(turbo: turbo(["turbo": "a"]), macros: macros(["macro1-button": "r3", "macro1-steps": "b, b", "macro-step": "50"]))
        #expect(extras.needsSample)
        #expect(extras.configured)

        var bits = pad(.a, .r3, .y)    // turbo A, the macro plays B, Y untouched, R3 not seen by the game
        var more = extras.process(&bits, now: 0)
        #expect(bits.holds(.a))
        #expect(bits.holds(.b))
        #expect(bits.holds(.y))
        #expect(!bits.holds(.r3))
        #expect(more)

        bits = pad(.a, .r3)            // A in its up half, the macro in its gap
        more = extras.process(&bits, now: 70)
        #expect(!bits.holds(.a))
        #expect(!bits.holds(.b))
        #expect(!bits.holds(.r3))
        #expect(more)

        extras.inject(pad(.x), now: 100, millis: 70)
        bits = BCDPadBits()
        more = extras.process(&bits, now: 110)
        #expect(bits.holds(.x))
        #expect(more)
        bits = BCDPadBits()            // the injected press ends on time
        _ = extras.process(&bits, now: 171)
        #expect(!bits.holds(.x))

        extras.reset()
        extras.configure(turbo: BCDTurboSettings(), macros: BCDMacroSettings())
        bits = pad(.a, .r3)            // cleared: untouched, no work
        more = extras.process(&bits, now: 5000)
        #expect(bits.holds(.a))
        #expect(bits.holds(.r3))
        #expect(!more)
        #expect(!extras.needsSample)
    }

    @Test("the same settings again keep the clock running, other settings start it again")
    func reconfigured() {
        var extras = BCDPadExtras()
        extras.configure(turbo: turbo(["turbo": "a"]), macros: macros([:]))
        var held = pad(.a)
        _ = extras.process(&held, now: 0)
        extras.configure(turbo: turbo(["turbo": "a"]), macros: macros([:]))
        held = pad(.a)
        _ = extras.process(&held, now: 60)
        #expect(!held.holds(.a))
        extras.configure(turbo: turbo(["turbo": "a", "turbo-rate": "5"]), macros: macros([:]))
        held = pad(.a)
        _ = extras.process(&held, now: 70)
        #expect(held.holds(.a))
    }
}

@Suite("Turbo: a touch control's key or mouse button")
struct KeyTurboTests {
    @Test("a key goes down with the finger, up after half a period, and down again at the next")
    func key() {
        var turbo = BCDKeyTurbo()
        #expect(!turbo.isActive)
        turbo.press(.key(0x20), now: 0)
        #expect(turbo.isActive)
        var ops = turbo.tick(now: 10, rate: 10)
        #expect(ops.isEmpty)
        ops = turbo.tick(now: 50, rate: 10)
        #expect(ops == [BCDKeyTurbo.Op(target: .key(0x20), down: false)])
        ops = turbo.tick(now: 60, rate: 10)
        #expect(ops.isEmpty)
        ops = turbo.tick(now: 100, rate: 10)
        #expect(ops == [BCDKeyTurbo.Op(target: .key(0x20), down: true)])
        let goesOn = turbo.release(.key(0x20))    // lifted while it is down: the game must see it come up
        #expect(goesOn)
        #expect(!turbo.isActive)
    }

    @Test("lifting while it is up sends nothing more; a release of something never held passes on")
    func releaseWhileUp() {
        var turbo = BCDKeyTurbo()
        turbo.press(.mouseLeft, now: 1000)
        _ = turbo.tick(now: 1050, rate: 10)
        let left = turbo.release(.mouseLeft)
        #expect(!left)
        let right = turbo.release(.mouseRight)
        #expect(right)
    }

    @Test("two fingers on one target: the first lift keeps it, the second lets it go")
    func twoFingers() {
        var turbo = BCDKeyTurbo()
        turbo.press(.mouseLeft, now: 0)
        turbo.press(.mouseLeft, now: 5)
        let first = turbo.release(.mouseLeft)
        #expect(!first)
        #expect(turbo.isActive)
        let second = turbo.release(.mouseLeft)
        #expect(second)
        #expect(!turbo.isActive)
    }

    @Test("ending the session lifts what is down, and only that")
    func releaseAll() {
        var turbo = BCDKeyTurbo()
        turbo.press(.key(0x45), now: 0)
        turbo.press(.mouseRight, now: 0)
        _ = turbo.tick(now: 50, rate: 10)
        var all = turbo.releaseAll()
        #expect(all.isEmpty)
        #expect(!turbo.isActive)
        turbo.press(.key(0x45), now: 0)
        turbo.press(.mouseRight, now: 0)
        all = turbo.releaseAll()
        #expect(all.count == 2)
        #expect(all.allSatisfy { !$0.down })
        #expect(!turbo.isActive)
    }
}
