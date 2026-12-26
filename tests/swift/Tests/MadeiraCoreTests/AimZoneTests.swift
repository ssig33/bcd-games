// SPDX-License-Identifier: GPL-3.0-only
// Copyright 2026 thebcd69 (BCD)
// BCD Material: additional terms under GPL-3.0 section 7 apply; see LICENSE-BCD.md.
// Portions copyright 2026 sky9662: touch acceleration from bcd-games #72, GPL-3.0-only, adapted by BCD on 2026-12-02.

// Aim mode (app/Madeira/BCDAimZone.swift, with BCDTouchAcceleration.swift): the settings a game's lines make, which touches are in
// the zone, how a finger's travel becomes whole mouse counts without losing the fractions or a push of the right stick, the optional
// swipe acceleration, and the one finger that aims.
import CoreGraphics
import Testing
@testable import MadeiraCore

private let screen = CGSize(width: 800, height: 400)

private func settings(_ change: (inout BCDAimSettings) -> Void = { _ in }) -> BCDAimSettings {
    var s = BCDAimSettings()
    s.zone = .all
    change(&s)
    return s
}

@Suite("Aim mode: settings")
struct AimSettingsTests {
    private func aim(_ lines: [String: String]) -> BCDAimSettings { BCDAimSettings.parse { lines[$0] } }

    @Test("no lines: off, with the default values")
    func defaults() {
        let s = aim([:])
        #expect(s == BCDAimSettings())
        #expect(!s.isOn)
        #expect(s.zone == .off)
        #expect(s.sensitivity == 1)
        #expect(s.vertical == 100)
        #expect(!s.invertY)
        #expect(!s.tapClicks)
        #expect(!s.mouseAcceleration)
        #expect(s.output == .mouse)
    }

    @Test("aim-zone: any case, anything else is off", arguments: [
        ("right", BCDAimSettings.Zone.right), (" LEFT ", .left), ("all", .all), ("middle", .off), ("1", .off),
    ])
    func zone(line: String, expected: BCDAimSettings.Zone) {
        #expect(aim(["aim-zone": line]).zone == expected)
    }

    @Test("a zone is on, an unknown word is not", arguments: [("all", true), ("on", false)])
    func isOn(line: String, on: Bool) {
        #expect(aim(["aim-zone": line]).isOn == on)
    }

    @Test("aim-sens is kept in range, a bad one is the default",
          arguments: [("2", 2.0), ("99", 8), ("0", 0.1), ("x", 1), ("nan", 1), ("inf", 1)])
    func sensitivity(line: String, expected: Double) {
        #expect(aim(["aim-sens": line]).sensitivity == expected)
    }

    @Test("aim-vertical is kept in range, a bad one is the default", arguments: [("150", 150), ("5", 25), ("900", 200), ("?", 100)])
    func vertical(line: String, expected: Int) {
        #expect(aim(["aim-vertical": line]).vertical == expected)
    }

    @Test("invert, tap and acceleration: only 1 is on")
    func switches() {
        #expect(aim(["aim-invert": "1"]).invertY)
        #expect(!aim(["aim-invert": "0"]).invertY)
        #expect(aim(["aim-tap": "1"]).tapClicks)
        #expect(!aim(["aim-tap": ""]).tapClicks)
        #expect(aim(["aim-accel": "1"]).mouseAcceleration)
        #expect(!aim(["aim-accel": "0"]).mouseAcceleration)
    }

    @Test("aim-as: the stick in any case, else the mouse", arguments: [
        ("", BCDAimSettings.Output.mouse), ("mouse", .mouse), ("x", .mouse), ("stick", .stick), (" Stick ", .stick),
    ])
    func output(line: String, expected: BCDAimSettings.Output) {
        #expect(aim(["aim-as": line]).output == expected)
    }

    @Test("the stick output needs a zone like the mouse")
    func stickNeedsAZone() {
        #expect(aim(["aim-zone": "right", "aim-as": "stick"]).isOn)
        #expect(!aim(["aim-as": "stick"]).isOn)
    }

    @Test("seven different lines, every offered value in range, four zones and two outputs with words")
    func choices() {
        #expect(BCDAimSettings.lineNames.count == 7)
        #expect(Set(BCDAimSettings.lineNames).count == 7)
        #expect(BCDAimSettings.lineNames.contains("aim-accel"))
        #expect(BCDAimSettings.sensitivityChoices.allSatisfy(BCDAimSettings.sensitivityRange.contains))
        #expect(BCDAimSettings.verticalChoices.allSatisfy(BCDAimSettings.verticalRange.contains))
        #expect(BCDAimSettings.Zone.allCases.count == 4)
        #expect(BCDAimSettings.Zone.allCases.allSatisfy { !$0.title.isEmpty })
        #expect(BCDAimSettings.Output.allCases.count == 2)
        #expect(BCDAimSettings.Output.allCases.allSatisfy { !$0.title.isEmpty })
        #expect(BCDAimSettings.Output.mouse.rawValue == "")
    }
}

@Suite("Aim mode: the zone")
struct AimZoneTests {
    @Test("the right half, the left half, anywhere, nowhere", arguments: [
        (CGPoint(x: 401, y: 10), BCDAimSettings.Zone.right, true), (CGPoint(x: 399, y: 10), .right, false),
        (CGPoint(x: 399, y: 390), .left, true), (CGPoint(x: 400, y: 390), .left, false),
        (CGPoint(x: 0, y: 0), .all, true), (CGPoint(x: 799, y: 399), .all, true),
        (CGPoint(x: 600, y: 200), .off, false),
    ])
    func contains(point: CGPoint, zone: BCDAimSettings.Zone, inside: Bool) {
        #expect(BCDAimMath.contains(point, bounds: screen, zone: zone) == inside)
    }
}

@Suite("Aim mode: mouse counts")
struct AimCountsTests {
    @Test("sensitivity 1: two counts for each point, right is plus, down is plus")
    func plain() {
        var carry = BCDAimMath.Carry()
        #expect(BCDAimMath.counts(dx: 10, dy: -5, settings(), carry: &carry) == (20, -10))
    }

    @Test("sensitivity 2 doubles it")
    func sensitivity() {
        var carry = BCDAimMath.Carry()
        #expect(BCDAimMath.counts(dx: 10, dy: 10, settings { $0.sensitivity = 2 }, carry: &carry) == (40, 40))
    }

    @Test("a vertical share of 50 % halves up and down only")
    func vertical() {
        var carry = BCDAimMath.Carry()
        #expect(BCDAimMath.counts(dx: 10, dy: 10, settings { $0.vertical = 50 }, carry: &carry) == (20, 10))
    }

    @Test("invert turns the vertical")
    func invert() {
        var carry = BCDAimMath.Carry()
        #expect(BCDAimMath.counts(dx: 10, dy: 10, settings { $0.invertY = true }, carry: &carry) == (20, -20))
    }

    @Test("slow drags lose nothing: the fraction is carried (2 of 2.1 counts sent, 0.1 kept)")
    func carried() {
        var carry = BCDAimMath.Carry(), total = 0
        for _ in 0..<7 { total += Int(BCDAimMath.counts(dx: 0.3, dy: 0, settings { $0.sensitivity = 0.5 }, carry: &carry).dx) }
        #expect(total == 2)
        #expect(abs(carry.x - 0.1) < 1e-9)
    }

    @Test("the same to the left, rounding toward zero")
    func carriedLeft() {
        var carry = BCDAimMath.Carry(), total = 0
        for _ in 0..<7 { total += Int(BCDAimMath.counts(dx: -0.3, dy: 0, settings { $0.sensitivity = 0.5 }, carry: &carry).dx) }
        #expect(total == -2)
    }

    @Test("a huge move is clamped, and then a number that is no number is nothing")
    func extremes() {
        var carry = BCDAimMath.Carry()
        let s = settings { $0.sensitivity = 0.5 }
        #expect(BCDAimMath.counts(dx: 1e9, dy: -1e9, s, carry: &carry) == (30000, -30000))
        #expect(BCDAimMath.counts(dx: .nan, dy: .infinity, s, carry: &carry) == (0, 0))
    }
}

@Suite("Aim mode: swipe acceleration")
struct AimAccelerationTests {
    @Test("off is 1x at any speed, slow swipes stay 1x, fast ones reach 2.5x, invalid samples are 1x", arguments: [
        (10.0, 0.0, 0.01, false, 1.0), (2, 0, 0.02, true, 1), (12, 0, 0.01, true, 2.5), (12, 0, 0, true, 1), (.nan, 1, 0.01, true, 1),
    ])
    func multiplier(dx: Double, dy: Double, elapsed: Double, enabled: Bool, expected: Double) {
        #expect(BCDTouchAcceleration.multiplier(dx: dx, dy: dy, elapsed: elapsed, enabled: enabled) == expected)
    }

    @Test("the gain is based on speed, not on how often touch events come")
    func speed() {
        #expect(BCDTouchAcceleration.multiplier(dx: 6, dy: 0, elapsed: 0.01, enabled: true)
                == BCDTouchAcceleration.multiplier(dx: 12, dy: 0, elapsed: 0.02, enabled: true))
    }

    @Test("it multiplies the mouse sensitivity, and the right stick never uses it")
    func outputs() {
        var carry = BCDAimMath.Carry()
        #expect(BCDAimMath.counts(dx: 12, dy: 0, settings { $0.mouseAcceleration = true }, elapsed: 0.01, carry: &carry).dx == 60)
        let stick = settings { $0.mouseAcceleration = true; $0.output = .stick }
        #expect(BCDAimMath.stickPush(dx: 1, dy: 0, stick).x == 0.4)
    }

    @Test("a finger's elapsed time is measured from touch-down")
    func finger() {
        var touch = BCDAimTouch()
        let s = settings { $0.mouseAcceleration = true }
        let began = touch.began(id: 20, at: CGPoint(x: 10, y: 10), time: 1, bounds: screen, s)
        #expect(began)
        let move = touch.moved(id: 20, to: CGPoint(x: 22, y: 10), s, time: 1.01)
        #expect(move?.dx == 60)
        let tap = touch.ended(id: 20, time: 1.02)
        #expect(tap == false)
    }
}

@Suite("Aim mode: the aiming finger")
struct AimFingerTests {
    private let right = settings { $0.zone = .right }
    private let start = CGPoint(x: 500, y: 100)

    @Test("only a touch in the zone aims, one at a time, and its travel since the last event becomes counts")
    func drag() {
        var touch = BCDAimTouch()
        let outside = touch.began(id: 1, at: CGPoint(x: 100, y: 100), time: 0, bounds: screen, right)
        #expect(!outside)
        #expect(!touch.isAiming)
        let inside = touch.began(id: 2, at: CGPoint(x: 600, y: 100), time: 0, bounds: screen, right)
        #expect(inside)
        #expect(touch.isAiming)
        let second = touch.began(id: 3, at: CGPoint(x: 700, y: 300), time: 0.1, bounds: screen, right)
        #expect(!second)
        let secondMoved = touch.moved(id: 3, to: CGPoint(x: 710, y: 310), right, time: 0.2)
        #expect(secondMoved == nil)
        let secondEnded = touch.ended(id: 3, time: 0.2)
        #expect(secondEnded == nil)
        let move = touch.moved(id: 2, to: CGPoint(x: 610, y: 105), right, time: 0.1)
        #expect(move?.dx == 20)
        #expect(move?.dy == 10)
        let move2 = touch.moved(id: 2, to: CGPoint(x: 612, y: 105), right, time: 0.2)
        #expect(move2?.dx == 4)
        #expect(move2?.dy == 0)
        let tap = touch.ended(id: 2, time: 1.0)    // lifting after a drag is no tap
        #expect(tap == false)
        #expect(!touch.isAiming)
        let next = touch.began(id: 4, at: start, time: 5, bounds: screen, right)
        #expect(next)
    }

    @Test("a short, still touch is a tap; one held half a second is not", arguments: [(5.0, 5.1, true), (6, 6.5, false)])
    func tap(down: Double, up: Double, expected: Bool) {
        var touch = BCDAimTouch()
        _ = touch.began(id: 4, at: start, time: down, bounds: screen, right)
        let tap = touch.ended(id: 4, time: up)
        #expect(tap == expected)
    }

    @Test("a quick touch that went far and came back is no tap")
    func thereAndBack() {
        var touch = BCDAimTouch()
        _ = touch.began(id: 6, at: start, time: 7, bounds: screen, right)
        _ = touch.moved(id: 6, to: CGPoint(x: 530, y: 100), right, time: 7.02)
        _ = touch.moved(id: 6, to: start, right, time: 7.04)
        let tap = touch.ended(id: 6, time: 7.1)
        #expect(tap == false)
    }

    @Test("taken away: it stops aiming, once")
    func cancelled() {
        var touch = BCDAimTouch()
        _ = touch.began(id: 7, at: start, time: 8, bounds: screen, right)
        let first = touch.cancelled(id: 7)
        #expect(first)
        #expect(!touch.isAiming)
        let second = touch.cancelled(id: 7)
        #expect(!second)
    }

    @Test("reset forgets the finger")
    func reset() {
        var touch = BCDAimTouch()
        _ = touch.began(id: 8, at: start, time: 9, bounds: screen, right)
        touch.reset()
        #expect(!touch.isAiming)
        let move = touch.moved(id: 8, to: CGPoint(x: 1, y: 1), right, time: 9.02)
        #expect(move == nil)
    }

    @Test("with the zone off no finger aims, with it on anywhere a corner does")
    func zoneOffAndAll() {
        var touch = BCDAimTouch()
        let off = touch.began(id: 9, at: start, time: 9, bounds: screen, BCDAimSettings())
        #expect(!off)
        _ = touch.began(id: 10, at: CGPoint(x: 5, y: 5), time: 9, bounds: screen, settings())
        let move = touch.moved(id: 10, to: CGPoint(x: 6, y: 5), settings(), time: 9.02)
        #expect(move?.dx == 2)
    }

    @Test("movedPoints: the travel since the last event, for the aiming finger only")
    func movedPoints() {
        var touch = BCDAimTouch()
        let none = touch.movedPoints(id: 1, to: CGPoint(x: 5, y: 5))
        #expect(none == nil)
        _ = touch.began(id: 1, at: CGPoint(x: 600, y: 100), time: 0, bounds: screen, settings { $0.output = .stick })
        let travel = touch.movedPoints(id: 1, to: CGPoint(x: 603, y: 98))
        #expect(travel?.dx == 3)
        #expect(travel?.dy == -2)
        let other = touch.movedPoints(id: 2, to: CGPoint(x: 0, y: 0))
        #expect(other == nil)
    }
}

@Suite("Aim mode: the right stick")
struct AimStickTests {
    private func push(_ dx: Double, _ dy: Double, _ change: (inout BCDAimSettings) -> Void = { _ in }) -> (x: Double, y: Double) {
        BCDAimMath.stickPush(dx: dx, dy: dy, settings { $0.output = .stick; change(&$0) })
    }

    @Test("a drag of 1 point an event is 40 % of the stick; dragging down pushes it down (negative)")
    func slow() {
        #expect(abs(push(1, 0).x - 0.4) < 1e-9)
        #expect(push(1, 0).y == 0)
        #expect(push(0, 1).x == 0)
        #expect(abs(push(0, 1).y + 0.4) < 1e-9)
    }

    @Test("inverted: dragging down looks up")
    func inverted() {
        #expect(abs(push(0, 1) { $0.invertY = true }.y - 0.4) < 1e-9)
    }

    @Test("sensitivity 2 and 50 % up and down: 0.4 across, 0.2 down")
    func sensitivity() {
        let both = push(0.5, 0.5) { $0.sensitivity = 2; $0.vertical = 50 }
        #expect(abs(both.x - 0.4) < 1e-9)
        #expect(abs(both.y + 0.2) < 1e-9)
    }

    @Test("a long swipe is a full push in its direction, never more")
    func long() {
        let big = push(30, 40)
        #expect(abs(big.x * big.x + big.y * big.y - 1) < 1e-9)
        #expect(big.x > 0)
        #expect(big.y < 0)
        #expect(abs(big.x / big.y + 0.75) < 1e-9)
    }

    @Test("a bad number is no push", arguments: [(Double.nan, 1.0), (1, .infinity)])
    func bad(dx: Double, dy: Double) {
        #expect(push(dx, dy) == (0, 0))
    }

    @Test("50 ms hold, 2.5 points for a full push")
    func constants() {
        #expect(BCDAimMath.stickHoldSeconds == 0.05)
        #expect(BCDAimMath.pointsPerFullPush == 2.5)
    }
}
