// SPDX-License-Identifier: GPL-3.0-only
// Copyright 2026 thebcd69 (BCD)
// BCD Material: additional terms under GPL-3.0 section 7 apply; see LICENSE-BCD.md.

// The radial menu (app/Madeira/BCDRadial.swift) and the things BCD can do for a game (BCDInputActions.swift): the actions' names (a
// key, a combination, a click, the wheel, BCD's menu, a button of the controller), the menu's settings, where its button and ring
// go, which slot a finger is over, and what one finger's touch does.
import CoreGraphics
import Testing
@testable import MadeiraCore

private func action(_ id: String) -> BCDInputAction? { BCDInputAction.parse(id) }

@Suite("Input actions")
struct InputActionTests {
    @Test("a name and its action; anything else is nothing", arguments: [
        ("esc", .key(0x1B)), (" F5 ", .key(0x74)), ("A", .key(0x41)), ("7", .key(0x37)),
        ("alt+tab", .chord([0x12], 0x09)), ("Ctrl+S", .chord([0x11], 0x53)),
        ("ctrl+alt+del", .chord([0x11, 0x12], 0x2E)), ("alt+ctrl+del", .chord([0x12, 0x11], 0x2E)), ("ctrl+ctrl+s", .chord([0x11], 0x53)),
        ("alt+alt", nil), ("alt+", nil), ("+tab", nil), ("tab+alt", nil), ("foo+tab", nil), ("alt+foo", nil), ("a+b+c+d+e", nil),
        ("mouse-left", .click(.left)), ("mouse-right", .click(.right)), ("mouse-middle", .click(.middle)), ("mouse-x", nil),
        ("wheel-up", .wheel(1)), ("wheel-down", .wheel(-1)), ("wheel", nil),
        ("menu", .menu), ("keyboard", .keyboard), ("keybar", .keyBar),
        ("pad-y", .pad(.y)), ("pad-start", .pad(.start)), ("pad-up", .pad(.up)), ("pad-nope", nil), ("pad-", nil),
        ("", nil), ("   ", nil), ("nonsense", nil), ("none", nil),
    ] as [(String, BCDInputAction?)])
    func parse(id: String, expected: BCDInputAction?) {
        #expect(action(id) == expected)
    }

    @Test("a choice reads back, has a title and a group", arguments: BCDInputAction.choices.map(\.id))
    func choice(id: String) throws {
        let choice = try #require(BCDInputAction.choices.first { $0.id == id })
        #expect(try #require(action(choice.id)).id == choice.id)
        #expect(!choice.title.isEmpty)
        #expect(!choice.group.isEmpty)
    }

    @Test("the list: 19 keys, 12 function keys, 26 letters, 10 numbers, 9 combinations, 5 mouse, 3 BCD, 16 controller, none twice")
    func choices() {
        #expect(BCDInputAction.choices.count == 19 + 12 + 26 + 10 + 9 + 5 + 3 + 16)
        #expect(Set(BCDInputAction.choices.map(\.id)).count == BCDInputAction.choices.count)
        #expect(Set(BCDInputAction.choices.map(\.group)).count == 8)
        #expect(BCDInputAction.choices.first?.group == "Keys")
        #expect(BCDInputAction.choices.last?.group == "Controller")
    }

    @Test("titles", arguments: [
        ("esc", "Esc"), ("alt+tab", "Alt+Tab"), ("ctrl+alt+del", "Ctrl+Alt+Delete"), ("mouse-right", "Right click"),
        ("pad-lb", "Controller LB"), ("wheel-down", "Wheel down"), ("keybar", "Key bar"),
    ])
    func title(id: String, expected: String) {
        #expect(action(id)?.title == expected)
    }

    @Test("key caps", arguments: [("esc", "Esc"), ("up", "↑"), ("alt+tab", "A+Tab"), ("mouse-left", "LMB"), ("menu", "Menu"), ("pad-y", "Y")])
    func cap(id: String, expected: String) {
        #expect(action(id)?.cap == expected)
    }

    @Test("a key or combination goes out as the key bar's steps, the rest has none")
    func keySteps() throws {
        #expect(try #require(action("space")).keySteps == BCDExtraKeys.steps(.tap(0x20)))
        #expect(try #require(action("alt+tab")).keySteps == BCDExtraKeys.steps(.chord([0x12], 0x09)))
        #expect(try #require(action("menu")).keySteps == nil)
        #expect(try #require(action("mouse-left")).keySteps == nil)
    }

    @Test("a right click: down, then up after the tap time")
    func rightClick() throws {
        let click = try #require(action("mouse-right")?.mouseSteps)
        try #require(click.count == 2)
        #expect(click[0].delay == 0)
        #expect(click[0].flags == 0x8)
        #expect(click[1].delay == BCDExtraKeys.tapHold)
        #expect(click[1].flags == 0x10)
    }

    @Test("left and middle clicks, a notch of the wheel; a key has no mouse steps")
    func mouseSteps() {
        #expect(action("mouse-left")?.mouseSteps?.map(\.flags) == [0x2, 0x4])
        #expect(action("mouse-middle")?.mouseSteps?.map(\.flags) == [0x20, 0x40])
        #expect(action("wheel-up")?.mouseSteps?.map(\.data) == [120])
        #expect(action("wheel-down")?.mouseSteps?.map(\.data) == [-120])
        #expect(action("wheel-up")?.mouseSteps?.first?.flags == 0x800)
        #expect(action("esc") != nil)
        #expect(action("esc")?.mouseSteps == nil)
    }
}

@Suite("Radial menu: settings")
struct RadialSettingsTests {
    private func radial(_ lines: [String: String]) -> BCDRadialSettings { BCDRadialSettings.parse { lines[$0] } }

    @Test("no lines: off, the button low on the right, the default eight slots")
    func defaults() {
        #expect(!radial([:]).isOn)
        #expect(radial([:]).place == .rightLow)
        #expect(radial([:]).slots.map { $0?.id ?? "" } == ["esc", "tab", "enter", "space", "i", "m", "f5", "f9"])
        #expect(radial([:]).slots.count == 8)
        #expect(BCDRadialSettings.defaultSlots.allSatisfy { $0 != nil })
    }

    @Test("radial: only 1 is on", arguments: [("1", true), ("0", false), ("on", false)])
    func isOn(line: String, on: Bool) {
        #expect(radial(["radial": line]).isOn == on)
    }

    @Test("a slot's own action, none for empty; an unknown name or no line is the default slot")
    func slots() {
        let custom = radial(["radial-1": "f1", "radial-3": "none", "radial-8": "alt+tab", "radial-5": "garbage"])
        #expect(custom.slots[0] == .key(0x70))
        #expect(custom.slots[2] == nil)
        #expect(custom.slots[7] == .chord([0x12], 0x09))
        #expect(custom.slots[4] == BCDRadialSettings.defaultSlots[4])
        #expect(custom.slots[1] == BCDRadialSettings.defaultSlots[1])
        #expect(custom.filled.map(\.position) == [0, 1, 3, 4, 5, 6, 7])    // filled slots keep their places on the ring
    }

    @Test("radial-place", arguments: [("left", BCDRadialSettings.Place.leftMiddle), ("left-top", .leftHigh), ("x", .rightLow)])
    func place(line: String, expected: BCDRadialSettings.Place) {
        #expect(radial(["radial-place": line]).place == expected)
    }

    @Test("six places, each with words and a height in range")
    func places() {
        #expect(BCDRadialSettings.Place.allCases.count == 6)
        #expect(Set(BCDRadialSettings.Place.allCases.map(\.rawValue)).count == 6)
        #expect(BCDRadialSettings.Place.allCases.allSatisfy { !$0.title.isEmpty && (0...1).contains($0.height) })
        #expect(BCDRadialSettings.Place.rightLow.onRight)
        #expect(!BCDRadialSettings.Place.leftHigh.onRight)
    }

    @Test("ten different lines")
    func lineNames() {
        #expect(BCDRadialSettings.lineNames.count == 10)
        #expect(Set(BCDRadialSettings.lineNames).count == 10)
    }
}

@Suite("Radial menu: geometry")
struct RadialGeometryTests {
    private static let phone = CGSize(width: 852, height: 393), pad = CGSize(width: 1194, height: 834)
    private let phone = Self.phone
    private let noInsets = (left: CGFloat(0), right: CGFloat(0), top: CGFloat(0), bottom: CGFloat(0))
    private let notch = (left: CGFloat(59), right: CGFloat(59), top: CGFloat(0), bottom: CGFloat(21))
    private let ring = CGPoint(x: 400, y: 200)

    @Test("a roomier ring on an iPad")
    func radius() {
        #expect(BCDRadialGeometry.radius(screen: Self.phone) == 94)
        #expect(BCDRadialGeometry.radius(screen: Self.pad) == 118)
    }

    @Test("the button is on its side inside the safe area, low, high or in the middle of the room there is")
    func handle() {
        let right = BCDRadialGeometry.handleCenter(.rightLow, screen: phone, insets: notch)
        let left = BCDRadialGeometry.handleCenter(.leftLow, screen: phone, insets: notch)
        #expect(right.x > phone.width / 2)
        #expect(left.x < phone.width / 2)
        #expect(right.x + 27 <= phone.width - 59)
        #expect(left.x - 27 >= 59)
        #expect(right.y > phone.height / 2)
        #expect(BCDRadialGeometry.handleCenter(.rightHigh, screen: phone, insets: notch).y < phone.height / 2)
        let middle = BCDRadialGeometry.handleCenter(.rightMiddle, screen: phone, insets: noInsets)
        #expect(abs(middle.y - (27 + (phone.height - 54) * 0.5)) < 0.5)
    }

    @Test("every slot is on the screen", arguments: BCDRadialSettings.Place.allCases,
          [Self.phone, Self.pad, CGSize(width: 390, height: 844), CGSize(width: 667, height: 375)])
    func onScreen(place: BCDRadialSettings.Place, screen: CGSize) {
        let handle = BCDRadialGeometry.handleCenter(place, screen: screen, insets: notch)
        let r = BCDRadialGeometry.radius(screen: screen)
        let ring = BCDRadialGeometry.ringCenter(handle: handle, screen: screen, radius: r, insets: notch)
        let h = BCDRadialGeometry.slot / 2
        for position in 0..<8 {
            let c = BCDRadialGeometry.slotCenter(position: position, ring: ring, radius: r)
            #expect(c.x - h >= notch.left - 0.01)
            #expect(c.x + h <= screen.width - notch.right + 0.01)
            #expect(c.y - h >= notch.top - 0.01)
            #expect(c.y + h <= screen.height - notch.bottom + 0.01)
        }
    }

    @Test("slot 0 is straight up, 2 to the right, 4 down")
    func slotCenters() {
        #expect(BCDRadialGeometry.slotCenter(position: 0, ring: ring, radius: 94) == CGPoint(x: 400, y: 106))
        let two = BCDRadialGeometry.slotCenter(position: 2, ring: ring, radius: 94)
        #expect(abs(two.x - 494) < 0.001)
        #expect(abs(two.y - 200) < 0.001)
        let four = BCDRadialGeometry.slotCenter(position: 4, ring: ring, radius: 94)
        #expect(abs(four.x - 400) < 0.001)
        #expect(abs(four.y - 294) < 0.001)
    }

    @Test("a finger on a slot is over that slot", arguments: 0..<8)
    func overSlot(position: Int) {
        let at = BCDRadialGeometry.slotCenter(position: position, ring: ring, radius: 94)
        #expect(BCDRadialGeometry.position(of: at, ring: ring, radius: 94) == position)
    }

    @Test("none in the dead zone (0.38 of the radius) or far out; the sectors are 45 degrees wide", arguments: [
        (1, 1, nil), (30, 0, nil), (40, 0, 2), (300, 0, nil), (200, 0, 2), (50, -50, 1), (-50, -50, 7), (25, -72, 0),
    ] as [(CGFloat, CGFloat, Int?)])
    func position(dx: CGFloat, dy: CGFloat, expected: Int?) {
        #expect(BCDRadialGeometry.position(of: CGPoint(x: ring.x + dx, y: ring.y + dy), ring: ring, radius: 94) == expected)
    }
}

@Suite("Radial menu: what a touch does")
struct RadialTouchTests {
    private let all = Set(0..<8)
    private let handle = CGPoint(x: 100, y: 100)

    /// A ring left open by a tap on the button.
    private func waiting() -> BCDRadialTouch {
        var t = BCDRadialTouch()
        _ = t.began(at: handle, onHandle: true, position: nil, filled: all)
        _ = t.ended(filled: all)
        return t
    }

    @Test("a touch elsewhere does nothing while the ring is closed")
    func elsewhere() {
        var t = BCDRadialTouch()
        let began = t.began(at: CGPoint(x: 10, y: 10), onHandle: false, position: nil, filled: all)
        #expect(began == .none)
        #expect(!t.isOpen)
        let ended = t.ended(filled: all)
        #expect(ended == .none)
    }

    @Test("a slide: the ring opens, the slot under a finger that has moved lights, lifting chooses it")
    func slide() {
        var t = BCDRadialTouch()
        let began = t.began(at: handle, onHandle: true, position: nil, filled: all)
        #expect(began == .open)
        #expect(t.isOpen)
        #expect(t.highlighted == nil)
        t.moved(to: CGPoint(x: 105, y: 100), position: 2, filled: all)    // hardly moved: not choosing
        #expect(t.highlighted == nil)
        t.moved(to: CGPoint(x: 160, y: 100), position: 2, filled: all)
        #expect(t.highlighted == 2)
        t.moved(to: CGPoint(x: 160, y: 140), position: 3, filled: all)
        #expect(t.highlighted == 3)
        let ended = t.ended(filled: all)
        #expect(ended == .choose(3))
        #expect(!t.isOpen)
        #expect(t.highlighted == nil)
    }

    @Test("lifting over no slot closes the ring and chooses nothing")
    func slideToNowhere() {
        var t = BCDRadialTouch()
        _ = t.began(at: handle, onHandle: true, position: nil, filled: all)
        t.moved(to: CGPoint(x: 160, y: 100), position: nil, filled: all)
        let ended = t.ended(filled: all)
        #expect(ended == .close)
        #expect(!t.isOpen)
    }

    @Test("an empty slot is not a choice")
    func emptySlot() {
        var t = BCDRadialTouch()
        _ = t.began(at: handle, onHandle: true, position: nil, filled: [0, 1])
        t.moved(to: CGPoint(x: 160, y: 100), position: 5, filled: [0, 1])
        #expect(t.highlighted == nil)
        let ended = t.ended(filled: [0, 1])
        #expect(ended == .close)
    }

    @Test("a tap on the button leaves the ring open, and a tap on a slot chooses it")
    func tapThenSlot() {
        var t = BCDRadialTouch()
        let opened = t.began(at: handle, onHandle: true, position: nil, filled: all)
        #expect(opened == .open)
        let lifted = t.ended(filled: all)
        #expect(lifted == .none)
        #expect(t.isOpen)
        #expect(t.sticky)
        let second = t.began(at: CGPoint(x: 200, y: 100), onHandle: false, position: 1, filled: all)
        #expect(second == .none)
        #expect(t.highlighted == 1)
        let chosen = t.ended(filled: all)
        #expect(chosen == .choose(1))
        #expect(!t.isOpen)
        #expect(!t.sticky)
    }

    @Test("while the ring waits, a tap anywhere else closes it")
    func tapElsewhere() {
        var t = waiting()
        _ = t.began(at: CGPoint(x: 5, y: 5), onHandle: false, position: nil, filled: all)
        let ended = t.ended(filled: all)
        #expect(ended == .close)
        #expect(!t.isOpen)
    }

    @Test("while the ring waits, a tap on the button closes it")
    func tapButtonAgain() {
        var t = waiting()
        _ = t.began(at: handle, onHandle: true, position: nil, filled: all)
        let ended = t.ended(filled: all)
        #expect(ended == .close)
    }

    @Test("taken away: closed, nothing chosen")
    func cancelled() {
        var t = BCDRadialTouch()
        _ = t.began(at: handle, onHandle: true, position: nil, filled: all)
        t.moved(to: CGPoint(x: 160, y: 100), position: 2, filled: all)
        t.cancelled()
        #expect(!t.isOpen)
        #expect(t.highlighted == nil)
        let ended = t.ended(filled: all)
        #expect(ended == .none)
    }

    @Test("the preview's samples")
    func sample() {
        #expect(BCDRadialTouch.sample(open: true, highlighted: 2).isOpen)
        #expect(BCDRadialTouch.sample(open: true, highlighted: 2).highlighted == 2)
        #expect(!BCDRadialTouch.sample(open: false, highlighted: 2).isOpen)
    }
}
