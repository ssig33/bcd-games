// SPDX-License-Identifier: GPL-3.0-only
// Copyright 2026 thebcd69 (BCD)
// BCD Material: additional terms under GPL-3.0 section 7 apply; see LICENSE-BCD.md.

// The touch controls' look (app/Madeira/BCDTouchLook.swift): what a look's lines make, that BCD's own look is what a player who
// chose nothing has, and every choice's colours and symbols.
import Testing
@testable import MadeiraCore

private func look(_ lines: [String: String]) -> BCDTouchLook { BCDTouchLook.parse { lines[$0] } }
private func unit(_ c: BCDTouchRGB) -> Bool { (0...1).contains(c.r) && (0...1).contains(c.g) && (0...1).contains(c.b) }

@Suite("Touch look: the lines")
struct TouchLookLinesTests {
    @Test("no lines: BCD's own look, Night, BCD violet, Xbox letters, BCD light")
    func defaults() {
        #expect(look([:]) == BCDTouchLook())
        #expect(look([:]).isStandard)
        #expect(BCDTouchLook().body == .night)
        #expect(BCDTouchLook().accent == .violet)
        #expect(BCDTouchLook().icons == .xbox)
        #expect(BCDTouchLook().press == .glow)
    }

    @Test("look-body: any case, spaces around", arguments: [("Graphite", BCDTouchLook.Body.graphite), (" light ", .light), ("clear", .clear)])
    func body(line: String, expected: BCDTouchLook.Body) {
        #expect(look(["look-body": line]).body == expected)
    }

    @Test("look-accent", arguments: [("green", BCDTouchLook.Accent.green), ("AMBER", .amber)])
    func accent(line: String, expected: BCDTouchLook.Accent) {
        #expect(look(["look-accent": line]).accent == expected)
    }

    @Test("look-icons", arguments: ["playstation", "PlayStation"])
    func icons(line: String) {
        #expect(look(["look-icons": line]).icons == .playstation)
    }

    @Test("look-press", arguments: [("ring", BCDTouchLook.Press.ring), ("soft", .soft), ("solid", .solid)])
    func press(line: String, expected: BCDTouchLook.Press) {
        #expect(look(["look-press": line]).press == expected)
    }

    @Test("anything this build does not know is BCD's own")
    func unknown() {
        #expect(look(["look-body": "pink", "look-accent": "", "look-icons": "sega", "look-press": "?"]).isStandard)
    }

    @Test("a changed choice is not the standard look", arguments: [("look-body", "graphite"), ("look-press", "soft")])
    func changed(line: String, value: String) {
        #expect(!look([line: value]).isStandard)
    }

    @Test("four lines")
    func lineNames() {
        #expect(BCDTouchLook.lineNames == ["look-body", "look-accent", "look-icons", "look-press"])
    }
}

@Suite("Touch look: the choices")
struct TouchLookChoicesTests {
    @Test("the empty raw value is the default, raw values are unique")
    func rawValues() {
        #expect(BCDTouchLook.Body.allCases.count == 4)
        #expect(Set(BCDTouchLook.Body.allCases.map(\.rawValue)).count == 4)
        #expect(BCDTouchLook.Body.night.rawValue == "")
        #expect(BCDTouchLook.Accent.allCases.count == 6)
        #expect(Set(BCDTouchLook.Accent.allCases.map(\.rawValue)).count == 6)
        #expect(BCDTouchLook.Accent.violet.rawValue == "")
        #expect(BCDTouchLook.Icons.allCases.count == 2)
        #expect(BCDTouchLook.Icons.xbox.rawValue == "")
        #expect(BCDTouchLook.Press.allCases.count == 4)
        #expect(Set(BCDTouchLook.Press.allCases.map(\.rawValue)).count == 4)
        #expect(BCDTouchLook.Press.glow.rawValue == "")
    }

    @Test("a body has a title and reads back", arguments: BCDTouchLook.Body.allCases)
    func body(body: BCDTouchLook.Body) {
        #expect(!body.title.isEmpty)
        #expect(look(["look-body": body.rawValue]).body == body)
    }

    @Test("an accent has a title and reads back", arguments: BCDTouchLook.Accent.allCases)
    func accent(accent: BCDTouchLook.Accent) {
        #expect(!accent.title.isEmpty)
        #expect(look(["look-accent": accent.rawValue]).accent == accent)
    }

    @Test("a symbol set has a title and reads back", arguments: BCDTouchLook.Icons.allCases)
    func icons(icons: BCDTouchLook.Icons) {
        #expect(!icons.title.isEmpty)
        #expect(look(["look-icons": icons.rawValue]).icons == icons)
    }

    @Test("a press has a title and reads back", arguments: BCDTouchLook.Press.allCases)
    func press(press: BCDTouchLook.Press) {
        #expect(!press.title.isEmpty)
        #expect(look(["look-press": press.rawValue]).press == press)
    }
}

@Suite("Touch look: BCD's own")
struct TouchLookStandardTests {
    @Test("no colours of its own (the views use BCDStyle's), a button's fill 0.46 and a stick's 0.36")
    func colours() {
        #expect(BCDTouchLook().bodyColors == nil)
        #expect(BCDTouchLook().accent.ends == nil)
        #expect(BCDTouchLook().fillStrength == 0.46)
        #expect(BCDTouchLook().stickFillStrength == 0.36)
    }

    @Test("the Xbox set changes no face")
    func faces() {
        #expect(BCDTouchLook().glyph(pad: "A") == nil)
        #expect(BCDTouchLook().glyph(pad: "LB") == nil)
        #expect(BCDTouchLook().faceTint(pad: "A") == nil)
    }

    @Test("the summary says so")
    func summary() {
        #expect(BCDTouchLook().summary == "BCD's own")
    }
}

@Suite("Touch look: other looks")
struct TouchLookOtherTests {
    @Test("a body's colours are in range and its fills see-through", arguments: BCDTouchLook.Body.allCases.filter { $0 != .night })
    func body(body: BCDTouchLook.Body) throws {
        var l = BCDTouchLook()
        l.body = body
        let c = try #require(l.bodyColors)
        #expect(unit(c.fill))
        #expect(unit(c.rim))
        #expect(unit(c.label))
        #expect(l.fillStrength > 0 && l.fillStrength < 1)
        #expect(l.stickFillStrength > 0 && l.stickFillStrength < 1)
    }

    @Test("outline only: almost no fill")
    func clear() {
        #expect(look(["look-body": "clear"]).fillStrength < 0.1)
    }

    @Test("a light body has a dark label, a dark one a light label")
    func labels() throws {
        let light = try #require(look(["look-body": "light"]).bodyColors)
        let graphite = try #require(look(["look-body": "graphite"]).bodyColors)
        #expect(light.label.r < 0.3)
        #expect(graphite.label.r > 0.8)
    }

    @Test("an accent has two ends in range, the second the lighter", arguments: BCDTouchLook.Accent.allCases.filter { $0 != .violet })
    func accent(accent: BCDTouchLook.Accent) throws {
        let ends = try #require(accent.ends)
        #expect(unit(ends.0))
        #expect(unit(ends.1))
        #expect(ends.1.r + ends.1.g + ends.1.b >= ends.0.r + ends.0.g + ends.0.b)
    }

    @Test("PlayStation symbols: cross, circle, square, triangle, L1 R1 L2 R2, everything else keeps its face", arguments: [
        ("A", .symbol("xmark")), ("B", .symbol("circle")), ("X", .symbol("square")), ("Y", .symbol("triangle")),
        ("LB", .text("L1")), ("RB", .text("R1")), ("LT", .text("L2")), ("RT", .text("R2")),
        ("L3", nil), ("Menu", nil), ("D↑", nil), ("LS", nil),
    ] as [(String, BCDTouchLook.Glyph?)])
    func playStation(pad: String, glyph: BCDTouchLook.Glyph?) {
        #expect(look(["look-icons": "playstation"]).glyph(pad: pad) == glyph)
    }

    @Test("PlayStation symbols: the four get their own, different colours")
    func playStationTints() throws {
        let ps = look(["look-icons": "playstation"])
        let tints = try ["A", "B", "X", "Y"].map { "\(try #require(ps.faceTint(pad: $0)))" }
        #expect(Set(tints).count == 4)
        #expect(ps.faceTint(pad: "LB") == nil)
    }

    @Test("a chosen look has its own summary")
    func summary() {
        #expect(!look(["look-body": "graphite", "look-accent": "blue"]).summary.isEmpty)
        #expect(look(["look-body": "graphite"]).summary != "BCD's own")
    }
}
