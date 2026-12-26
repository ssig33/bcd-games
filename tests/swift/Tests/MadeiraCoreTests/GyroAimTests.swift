// SPDX-License-Identifier: GPL-3.0-only
// Copyright 2026 thebcd69 (BCD)
// BCD Material: additional terms under GPL-3.0 section 7 apply; see LICENSE-BCD.md.

// Gyro aim (app/Madeira/BCDGyroAim.swift): the settings a game's lines make, the hold gate, which way a turn of the phone
// aims in each way of holding it, and the mouse counts and the stick it makes.
import Testing
@testable import MadeiraCore

private func near(_ a: Double, _ b: Double, _ eps: Double = 1e-9) -> Bool { abs(a - b) < eps }
private let degrees = BCDGyroMath.degreesPerRadian

@Suite("Gyro aim: settings")
struct GyroSettingsTests {
    private func parse(_ lines: [String: String]) -> BCDGyroSettings { BCDGyroSettings.parse { lines[$0] } }

    @Test("no lines: off, with the default values")
    func defaults() {
        let s = parse([:])
        #expect(s == BCDGyroSettings())
        #expect(!s.isOn)
        #expect(s.turn == .world)
        #expect(s.hold == "")
        #expect(!s.invertX && !s.invertY)
    }

    @Test("gyro-aim: mouse or stick, any case; anything else is off", arguments: [
        ("mouse", BCDGyroSettings.Target.mouse), (" Stick ", .stick), ("on", .off), ("1", .off), ("", .off),
    ])
    func target(line: String, expected: BCDGyroSettings.Target) {
        #expect(parse(["gyro-aim": line]).target == expected)
    }

    @Test("gyro-sens is kept in range, a bad one is the default",
          arguments: [("2.5", 2.5), ("100", 8), ("0", 0.1), ("x", 1), ("nan", 1)])
    func sensitivity(line: String, expected: Double) {
        #expect(near(parse(["gyro-sens": line]).sensitivity, expected))
    }

    @Test("gyro-deadzone is kept in range, a bad one is the default",
          arguments: [("2", 2.0), ("-4", 0), ("99", 10), ("inf", 0.5)])
    func deadzone(line: String, expected: Double) {
        #expect(near(parse(["gyro-deadzone": line]).deadzone, expected))
    }

    @Test("gyro-invert", arguments: [
        ("x", true, false), ("y", false, true), ("xy", true, true), ("both", true, true), ("no", false, false),
    ])
    func invert(line: String, x: Bool, y: Bool) {
        let s = parse(["gyro-invert": line])
        #expect(s.invertX == x)
        #expect(s.invertY == y)
    }

    @Test("invertWord writes what parse reads", arguments: [("", false, false), ("x", true, false), ("y", false, true), ("xy", true, true)])
    func invertWord(word: String, x: Bool, y: Bool) {
        var s = BCDGyroSettings()
        s.invertX = x
        s.invertY = y
        #expect(s.invertWord == word)
        #expect(parse(["gyro-invert": s.invertWord]) == s)
    }

    @Test("gyro-turn", arguments: [("screen", BCDGyroSettings.Turn.screen), ("world", .world)])
    func turn(line: String, expected: BCDGyroSettings.Turn) {
        #expect(parse(["gyro-turn": line]).turn == expected)
    }

    @Test("gyro-hold: a known input, else always", arguments: [("LT", "lt"), ("a", "a"), ("start", "")])
    func hold(line: String, expected: String) {
        #expect(parse(["gyro-hold": line]).hold == expected)
    }

    @Test("six different lines, and every offered value is in range")
    func choices() {
        #expect(BCDGyroSettings.keys.count == 6)
        #expect(Set(BCDGyroSettings.keys).count == 6)
        #expect(BCDGyroSettings.sensitivityChoices.allSatisfy(BCDGyroSettings.sensitivityRange.contains))
        #expect(BCDGyroSettings.deadzoneChoices.allSatisfy(BCDGyroSettings.deadzoneRange.contains))
    }
}

@Suite("Gyro aim: only while a button is held")
struct GyroHoldTests {
    @Test("always, and an unknown input, never shut the gyro", arguments: ["", "nonsense"])
    func open(hold: String) {
        #expect(BCDGyroHold.isOpen(hold, buttons: 0, lt: 0, rt: 0))
    }

    @Test("a trigger counts from a quarter of its travel, and only its own")
    func triggers() {
        #expect(!BCDGyroHold.isOpen("lt", buttons: 0xFFFF, lt: 63, rt: 255))
        #expect(BCDGyroHold.isOpen("lt", buttons: 0, lt: 64, rt: 0))
        #expect(BCDGyroHold.isOpen("rt", buttons: 0, lt: 0, rt: 200))
        #expect(!BCDGyroHold.isOpen("rt", buttons: 0xFFFF, lt: 255, rt: 0))
    }

    @Test("a button: that one only", arguments: [
        ("lb", UInt16(0x0100)), ("rb", 0x0200), ("l3", 0x0040), ("r3", 0x0080), ("a", 0x1000), ("b", 0x2000), ("x", 0x4000), ("y", 0x8000),
    ])
    func button(name: String, mask: UInt16) {
        #expect(BCDGyroHold.isOpen(name, buttons: mask, lt: 0, rt: 0))
        #expect(!BCDGyroHold.isOpen(name, buttons: ~mask, lt: 255, rt: 255))
    }

    @Test("ten inputs, and always first")
    func choices() {
        #expect(BCDGyroHold.inputs.count == 10)
        #expect(BCDGyroHold.choices.count == 11)
        #expect(BCDGyroHold.choices[0].0 == "")
    }
}

@Suite("Gyro aim: which way a turn aims")
struct GyroDirectionTests {
    /// Gravity in the phone's own axes when it is held upright.
    static func gravity(_ screen: BCDGyroScreen) -> BCDGyroVec {
        switch screen {
        case .portrait: return BCDGyroVec(y: -1)
        case .portraitUpsideDown: return BCDGyroVec(y: 1)
        case .landscapeLeft: return BCDGyroVec(x: 1)     // screen-up is -x, so down is +x
        case .landscapeRight: return BCDGyroVec(x: -1)   // screen-up is +x, so down is -x
        }
    }
    private func clockwise(about v: BCDGyroVec) -> BCDGyroVec { BCDGyroVec(x: -v.x, y: -v.y, z: -v.z) }   // 1 rad/s

    @Test("the screen's axes: up is against gravity, right x up is out of the screen", arguments: BCDGyroScreen.allCases)
    func axes(screen: BCDGyroScreen) {
        let a = BCDGyroMath.screenAxes(screen)
        #expect(near(a.up.dot(Self.gravity(screen)), -1))
        #expect(near(a.right.y * a.up.z - a.right.z * a.up.y, 0))
        #expect(near(a.right.z * a.up.x - a.right.x * a.up.z, 0))
        #expect(near(a.right.x * a.up.y - a.right.y * a.up.x, 1))
    }

    @Test("upright: turning right looks right, tilting forward looks down",
          arguments: BCDGyroScreen.allCases, [BCDGyroSettings.Turn.world, .screen])
    func upright(screen: BCDGyroScreen, turn: BCDGyroSettings.Turn) {
        let a = BCDGyroMath.screenAxes(screen)
        let r = BCDGyroMath.lookRates(rotation: clockwise(about: a.up), gravity: Self.gravity(screen), screen: screen, turn: turn)
        #expect(near(r.right, degrees))
        #expect(near(r.down, 0))
        let d = BCDGyroMath.lookRates(rotation: clockwise(about: a.right), gravity: Self.gravity(screen), screen: screen, turn: turn)
        #expect(near(d.down, degrees))
        #expect(near(d.right, 0))
    }

    @Test("portrait, in numbers: negative about y is right, negative about x is down")
    func portrait() {
        let r = BCDGyroMath.lookRates(rotation: BCDGyroVec(y: -1), gravity: BCDGyroVec(y: -1), screen: .portrait, turn: .world)
        #expect(r.right > 0)
        #expect(near(r.down, 0))
        let d = BCDGyroMath.lookRates(rotation: BCDGyroVec(x: -1), gravity: BCDGyroVec(y: -1), screen: .portrait, turn: .world)
        #expect(d.down > 0)
        #expect(near(d.right, 0))
    }

    /// The phone in landscape, tilted back until its screen faces up at 45 degrees: the world's vertical is half along the
    /// screen's up and half out of the screen.
    @Test("tilted back 45 degrees: world mode follows gravity, screen mode the screen")
    func tilted() {
        let c = 0.5.squareRoot()
        let gravity = BCDGyroVec(x: -c, z: -c)
        func rates(_ rotation: BCDGyroVec, _ turn: BCDGyroSettings.Turn) -> (right: Double, down: Double) {
            BCDGyroMath.lookRates(rotation: rotation, gravity: gravity, screen: .landscapeRight, turn: turn)
        }
        let arms = BCDGyroVec(x: -c, z: -c)    // the arms turn right: clockwise about the world's up
        #expect(near(rates(arms, .world).right, degrees))
        #expect(near(rates(arms, .world).down, 0))
        #expect(near(rates(arms, .screen).right, degrees * c))
        #expect(near(rates(arms, .screen).down, 0))
        let spin = BCDGyroVec(z: -1)           // about the screen's normal only
        #expect(near(rates(spin, .screen).right, 0))
        #expect(near(rates(spin, .screen).down, 0))
        #expect(near(rates(spin, .world).right, degrees * c))
    }

    @Test("without a gravity reading the world's turn falls back to the screen's")
    func noGravity() {
        let r = BCDGyroMath.lookRates(rotation: BCDGyroVec(y: -1), gravity: BCDGyroVec(), screen: .portrait, turn: .world)
        #expect(r.right > 0)
    }
}

@Suite("Gyro aim: dead zone and inversion")
struct GyroShapingTests {
    private func settings(deadzone: Double = 1, invertX: Bool = false, invertY: Bool = false) -> BCDGyroSettings {
        var s = BCDGyroSettings()
        s.deadzone = deadzone
        s.invertX = invertX
        s.invertY = invertY
        return s
    }

    @Test("the dead zone is radial and starts from nothing at its edge")
    func deadzone() {
        #expect(BCDGyroMath.shaped((0.5, 0.5), settings()) == (0, 0))
        let edge = BCDGyroMath.shaped((1.0001, 0), settings())
        #expect(edge.right > 0 && edge.right < 0.001)
        #expect(near(BCDGyroMath.shaped((11, 0), settings()).right, 10))
        let radial = BCDGyroMath.shaped((3, 4), settings())    // length 5, less 1: the direction stays
        #expect(near(radial.right, 2.4))
        #expect(near(radial.down, 3.2))
        #expect(BCDGyroMath.shaped((0, 0), settings(deadzone: 0)) == (0, 0))
    }

    @Test("inversion")
    func invert() {
        #expect(BCDGyroMath.shaped((11, 0), settings(invertX: true)).right < 0)
        #expect(BCDGyroMath.shaped((0, 11), settings(invertY: true)).down < 0)
    }

    @Test("a bad sample gives nothing", arguments: [Double.nan, .infinity])
    func badSample(value: Double) {
        #expect(BCDGyroMath.shaped((value, 1), settings()) == (0, 0))
    }
}

@Suite("Gyro aim: mouse counts")
struct GyroMouseTests {
    @Test("a second of 10 degrees a second is 80 counts at sensitivity 1, none lost to rounding", arguments: [(1.0, Int32(80)), (2, 160)])
    func aSecond(sensitivity: Double, counts: Int32) {
        var s = BCDGyroSettings(), carry = BCDGyroMath.Carry(), total: Int32 = 0
        s.sensitivity = sensitivity
        for _ in 0..<100 { total += BCDGyroMath.mouse((10, 0), dt: 0.01, s, carry: &carry).dx }
        #expect(total == counts)
    }

    @Test("a tenth of a degree is less than a count")
    func lessThanACount() {
        var carry = BCDGyroMath.Carry()
        #expect(BCDGyroMath.mouse((10, 0), dt: 0.01, BCDGyroSettings(), carry: &carry) == (0, 0))
    }

    @Test("looking down is positive y, turning left is negative x")
    func directions() {
        var s = BCDGyroSettings(), carry = BCDGyroMath.Carry()
        s.sensitivity = 2
        #expect(BCDGyroMath.mouse((0, 100), dt: 0.01, s, carry: &carry) == (0, 16))
        #expect(BCDGyroMath.mouse((-100, 0), dt: 0.01, s, carry: &carry).dx == -16)
    }

    @Test("a long gap counts as 100 ms, a backwards clock as nothing")
    func clock() {
        var s = BCDGyroSettings(), carry = BCDGyroMath.Carry()
        s.sensitivity = 2
        #expect(BCDGyroMath.mouse((100, 0), dt: 5, s, carry: &carry).dx == 160)
        #expect(BCDGyroMath.mouse((100, 0), dt: -1, s, carry: &carry) == (0, 0))
    }

    @Test("a bad sample leaves the carry alone")
    func badSample() {
        var carry = BCDGyroMath.Carry()
        #expect(BCDGyroMath.mouse((.nan, 0), dt: 0.01, BCDGyroSettings(), carry: &carry) == (0, 0))
        #expect(carry == BCDGyroMath.Carry())
    }
}

@Suite("Gyro aim: the right stick")
struct GyroStickTests {
    @Test("90 degrees a second is a full push, up is positive y", arguments: [
        (0.0, 0.0, Int16(0), Int16(0)), (90, 0, 32767, 0), (900, 0, 32767, 0), (-90, 0, -32768, 0), (0, -90, 0, 32767), (0, 90, 0, -32768),
        (.nan, 1, 0, 0),
    ])
    func push(right: Double, down: Double, rx: Int16, ry: Int16) {
        #expect(BCDGyroMath.stick((right, down), BCDGyroSettings()) == (rx, ry))
    }

    @Test("a slow turn is past the game's dead zone (XInput's 8689)")
    func slow() {
        let slow = BCDGyroMath.stick((1, 0), BCDGyroSettings())
        #expect(slow.rx > 8689)
        #expect(slow.ry == 0)
        #expect(near(Double(slow.rx) / 32767, 0.27 + 0.73 / 90, 0.002))
    }

    @Test("diagonal: both axes alike, a full push at most")
    func diagonal() {
        let d = BCDGyroMath.stick((90, 90), BCDGyroSettings())
        #expect(d.rx > 0 && d.ry < 0)
        #expect(abs(Int(d.rx) + Int(d.ry)) <= 1)
        let x = Double(d.rx), y = Double(d.ry)
        #expect((x * x + y * y).squareRoot() <= 32768 * 1.0001)
    }

    @Test("sensitivity 2 pushes all the way at 45 degrees a second")
    func sensitivity() {
        var s = BCDGyroSettings()
        s.sensitivity = 2
        #expect(BCDGyroMath.stick((45, 0), s) == (32767, 0))
    }

    @Test("an axis stays in XInput's range", arguments: [(2.0, Int16(32767)), (-2, -32768), (0, 0), (.nan, 0)])
    func axis(value: Double, expected: Int16) {
        #expect(BCDGyroMath.axis(value) == expected)
    }

    @Test("a stick pushed past its dead zone wins over the gyro")
    func merged() {
        #expect(BCDGyroMath.merged(physical: (0, 0), gyro: (100, -200)) == (100, -200))
        #expect(BCDGyroMath.merged(physical: (5000, 3000), gyro: (100, -200)) == (100, -200))
        #expect(BCDGyroMath.merged(physical: (20000, 0), gyro: (100, -200)) == (20000, 0))
        #expect(BCDGyroMath.merged(physical: (5000, 3000), gyro: (0, 0)) == (5000, 3000))
    }
}
