// SPDX-License-Identifier: GPL-3.0-only
// Copyright 2026 thebcd69 (BCD)
// BCD Material: additional terms under GPL-3.0 section 7 apply; see LICENSE-BCD.md.

// The touch gestures (app/Madeira/BCDGestureMap.swift): the bindings a game's lines make, which gesture a set of fingers made (taps
// with two to four, swipes with two or three, a pinch in or out), and which touches are no gesture at all.
import CoreGraphics
import Testing
@testable import MadeiraCore

@Suite("Touch gestures: the bindings")
struct GestureBindingTests {
    private func map(_ lines: [String: String]) -> BCDGestureSettings { BCDGestureSettings.parse { lines[$0] } }

    @Test("no lines: nothing bound")
    func defaults() {
        #expect(map([:]) == BCDGestureSettings())
        #expect(!map([:]).isOn)
    }

    @Test("a gesture and its action")
    func bound() {
        let s = map(["gesture-tap2": "esc", "gesture-swipe3-up": "menu", "gesture-pinch-out": "wheel-up", "gesture-tap4": "alt+tab"])
        #expect(s.isOn)
        #expect(s.bindings[.tap2] == .key(0x1B))
        #expect(s.bindings[.swipe3Up] == .menu)
        #expect(s.bindings[.pinchOut] == .wheel(1))
        #expect(s.bindings[.tap4] == .chord([0x12], 0x09))
    }

    @Test("an action or a gesture this build does not know binds nothing",
          arguments: [("gesture-tap2", "nonsense"), ("gesture-tap2", ""), ("gesture-tap2", "none"), ("gesture-tap9", "esc")])
    func unknown(line: String, value: String) {
        #expect(map([line: value]).bindings.isEmpty)
    }

    @Test("thirteen gestures, thirteen lines, each with words and its line")
    func gestures() {
        #expect(BCDGesture.allCases.count == 13)
        #expect(BCDGestureSettings.lineNames.count == 13)
        #expect(Set(BCDGestureSettings.lineNames).count == 13)
        #expect(BCDGesture.allCases.allSatisfy { !$0.title.isEmpty && $0.line == "gesture-" + $0.rawValue })
    }
}

@Suite("Touch gestures: recognising")
struct GestureRecognitionTests {
    /// Fingers land one after another (`spread` seconds apart), optionally move, and lift together.
    private func gesture(_ fingers: [(from: CGPoint, to: CGPoint)], spread: Double = 0.02, liftAt: Double = 0.2) -> BCDGesture? {
        var tracker = BCDGestureTracker()
        for (i, f) in fingers.enumerated() { tracker.down(id: i, at: f.from, time: Double(i) * spread) }
        for (i, f) in fingers.enumerated() { tracker.move(id: i, to: f.to) }
        var result: BCDGesture?
        for (i, f) in fingers.enumerated() { if let g = tracker.up(id: i, at: f.to, time: liftAt + Double(i) * 0.01) { result = g } }
        return result
    }

    /// `n` fingers 60 points apart that all move by (`dx`, `dy`).
    private func moving(_ n: Int, _ dx: CGFloat, _ dy: CGFloat) -> [(from: CGPoint, to: CGPoint)] {
        (0..<n).map { i in
            let x = CGFloat(300 + i * 60)
            return (CGPoint(x: x, y: 200), CGPoint(x: x + dx, y: 200 + dy))
        }
    }
    private func still(_ n: Int) -> [(from: CGPoint, to: CGPoint)] { moving(n, 2, 1) }

    /// Two fingers whose distance changes from `from` to `to` points.
    private func pinch(from: Double, to: Double) -> BCDGesture? {
        gesture([(CGPoint(x: 400 - from / 2, y: 200), CGPoint(x: 400 - to / 2, y: 200)),
                 (CGPoint(x: 400 + from / 2, y: 200), CGPoint(x: 400 + to / 2, y: 200))])
    }

    @Test("a tap with two, three and four fingers; one or five are none",
          arguments: [(1, nil), (2, .tap2), (3, .tap3), (4, .tap4), (5, nil)] as [(Int, BCDGesture?)])
    func taps(fingers: Int, expected: BCDGesture?) {
        #expect(gesture(still(fingers)) == expected)
    }

    @Test("a tap is quick: 0.45 seconds", arguments: [(0.5, nil), (0.44, .tap2)] as [(Double, BCDGesture?)])
    func tapDuration(liftAt: Double, expected: BCDGesture?) {
        #expect(gesture(still(2), liftAt: liftAt) == expected)
    }

    @Test("fingers that land within 0.3 seconds of the first are together, one that lands long after is not",
          arguments: [(0.12, 0.4, .tap3), (0.4, 0.9, nil)] as [(Double, Double, BCDGesture?)])
    func landing(spread: Double, liftAt: Double, expected: BCDGesture?) {
        #expect(gesture(still(3), spread: spread, liftAt: liftAt) == expected)
    }

    @Test("swipes: two or three fingers, 70 points, one direction winning by half again", arguments: [
        (2, -120, 0, .swipe2Left), (2, 120, 0, .swipe2Right), (2, 0, -120, .swipe2Up), (2, 0, 120, .swipe2Down),
        (3, -120, 0, .swipe3Left), (3, 120, 0, .swipe3Right), (3, 0, -120, .swipe3Up), (3, 0, 120, .swipe3Down),
        (4, 120, 0, nil),
        (2, 20, 0, nil),        // no tap and no swipe
        (2, 50, 0, nil),
        (2, 90, 80, nil),       // slanted
        (2, 100, 40, .swipe2Right),
    ] as [(Int, CGFloat, CGFloat, BCDGesture?)])
    func swipes(fingers: Int, dx: CGFloat, dy: CGFloat, expected: BCDGesture?) {
        #expect(gesture(moving(fingers, dx, dy)) == expected)
    }

    @Test("a swipe is not slow: one second")
    func slowSwipe() {
        #expect(gesture(moving(2, 120, 0), liftAt: 1.2) == nil)
    }

    @Test("two fingers moving apart or together, by 1.35 times", arguments: [
        (100, 200, .pinchOut), (200, 100, .pinchIn), (100, 135, .pinchOut), (135, 100, .pinchIn),
    ] as [(Double, Double, BCDGesture)])
    func pinches(from: Double, to: Double, expected: BCDGesture) {
        #expect(pinch(from: from, to: to) == expected)
    }

    @Test("a small change in spread is not a pinch")
    func smallPinch() {
        let small = pinch(from: 100, to: 110)
        #expect(small == .tap2 || small == nil)
        let larger = pinch(from: 100, to: 120)
        #expect(larger != .pinchOut)
        #expect(larger != .pinchIn)
    }

    @Test("fingers that swipe and spread at once make none")
    func drifting() {
        #expect(gesture([(CGPoint(x: 300, y: 200), CGPoint(x: 160, y: 200)), (CGPoint(x: 360, y: 200), CGPoint(x: 360, y: 200))]) == nil)
    }
}

@Suite("Touch gestures: one after another")
struct GestureSequenceTests {
    private let left = CGPoint(x: 100, y: 100), right = CGPoint(x: 160, y: 100)

    @Test("the gesture comes with the last finger up, and nothing leaks into the next one")
    func sequence() {
        var tracker = BCDGestureTracker()
        tracker.down(id: 1, at: left, time: 0)
        tracker.down(id: 2, at: right, time: 0.05)
        let first = tracker.up(id: 1, at: CGPoint(x: 101, y: 100), time: 0.15)
        #expect(first == nil)
        #expect(tracker.isTracking)
        let last = tracker.up(id: 2, at: CGPoint(x: 161, y: 100), time: 0.2)
        #expect(last == .tap2)
        #expect(!tracker.isTracking)
        let neverDown = tracker.up(id: 9, at: .zero, time: 1)
        #expect(neverDown == nil)

        tracker.down(id: 1, at: left, time: 2)
        let single = tracker.up(id: 1, at: left, time: 2.1)
        #expect(single == nil)

        tracker.down(id: 1, at: left, time: 3)
        tracker.down(id: 2, at: right, time: 3.02)
        tracker.cancel()
        #expect(!tracker.isTracking)

        tracker.down(id: 1, at: left, time: 4)
        tracker.down(id: 2, at: right, time: 4.02)
        _ = tracker.up(id: 1, at: left, time: 4.1)
        let again = tracker.up(id: 2, at: right, time: 4.12)
        #expect(again == .tap2)
    }

    @Test("two fingers after a lone tap are a tap of two")
    func afterALoneTap() {
        var tracker = BCDGestureTracker()
        tracker.down(id: 1, at: left, time: 0)
        _ = tracker.up(id: 1, at: left, time: 0.05)
        tracker.down(id: 2, at: CGPoint(x: 200, y: 100), time: 0.1)
        tracker.down(id: 3, at: CGPoint(x: 260, y: 100), time: 0.12)
        _ = tracker.up(id: 2, at: CGPoint(x: 200, y: 100), time: 0.2)
        let tap = tracker.up(id: 3, at: CGPoint(x: 260, y: 100), time: 0.22)
        #expect(tap == .tap2)
    }
}
