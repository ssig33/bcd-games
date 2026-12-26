// SPDX-License-Identifier: GPL-3.0-only
// Copyright 2026 thebcd69 (BCD)
// BCD Material: additional terms under GPL-3.0 section 7 apply; see LICENSE-BCD.md.

// The Apple Pencil as a mouse (app/Madeira/BCDPencil.swift): the settings a game's lines make, and the pointer events a Pencil's
// touches, hovers, squeezes and double taps make.
import Testing
@testable import MadeiraCore

@Suite("Apple Pencil: settings")
struct PencilSettingsTests {
    private func pencil(_ lines: [String: String]) -> BCDPencilSettings { BCDPencilSettings.parse { lines[$0] } }

    @Test("no lines: off, a squeeze is a right click")
    func defaults() {
        #expect(pencil([:]) == BCDPencilSettings())
        #expect(!pencil([:]).isOn)
        #expect(pencil([:]).tap == .right)
    }

    @Test("pencil: only 1 is on", arguments: [("1", true), ("0", false), ("yes", false)])
    func isOn(line: String, on: Bool) {
        #expect(pencil(["pencil": line]).isOn == on)
    }

    @Test("pencil-tap: the squeeze's choices", arguments: [("middle", BCDPencilSettings.Tap.middle), ("none", .none), ("x", .right)])
    func tap(line: String, expected: BCDPencilSettings.Tap) {
        #expect(pencil(["pencil-tap": line]).tap == expected)
    }

    @Test("two lines, words for each choice")
    func choices() {
        #expect(BCDPencilSettings.lineNames == ["pencil", "pencil-tap"])
        #expect(BCDPencilSettings.Tap.allCases.allSatisfy { !$0.title.isEmpty })
    }
}

@Suite("Apple Pencil: the pointer")
struct PencilPointerTests {
    @Test("hovering moves the pointer, the nib on the glass drags with the left button, each place once")
    func hoverAndDrag() {
        var p = BCDPencilPointer()
        var ops = p.hovered(x: 10, y: 20)
        #expect(ops == [.move(10, 20)])
        ops = p.hovered(x: 10, y: 20)
        #expect(ops == [])
        ops = p.hovered(x: 11, y: 20)
        #expect(ops == [.move(11, 20)])
        ops = p.touchBegan(x: 50, y: 60)
        #expect(ops == [.move(50, 60), .leftDown(50, 60)])
        #expect(p.down)
        ops = p.touchMoved(x: 51, y: 61)
        #expect(ops == [.move(51, 61)])
        ops = p.touchMoved(x: 51, y: 61)
        #expect(ops == [])
        ops = p.hovered(x: 99, y: 99)       // a hover while it touches is nothing
        #expect(ops == [])
        ops = p.touchEnded(x: 52, y: 62)    // the button comes up where the nib is
        #expect(ops == [.leftUp(52, 62)])
        #expect(!p.down)
        ops = p.touchEnded(x: 52, y: 62)
        #expect(ops == [])
        ops = p.touchMoved(x: 70, y: 70)    // a move with no touch is nothing
        #expect(ops == [])
        ops = p.hovered(x: 70, y: 70)
        #expect(ops == [.move(70, 70)])
    }

    @Test("taken away: the button comes up, once")
    func cancelled() {
        var p = BCDPencilPointer()
        _ = p.touchBegan(x: 5, y: 5)
        var ops = p.touchCancelled()
        #expect(ops == [.leftUp(5, 5)])
        #expect(!p.down)
        ops = p.touchCancelled()
        #expect(ops == [])
    }

    @Test("switching the feature off lets the button go")
    func reset() {
        var p = BCDPencilPointer()
        _ = p.touchBegan(x: 8, y: 9)
        let ops = p.reset()
        #expect(ops == [.leftUp(8, 9)])
        #expect(!p.down)
    }

    @Test("a squeeze clicks where the Pencil says, else where it last was, and nowhere when no place is known")
    func squeeze() {
        var p = BCDPencilPointer()
        _ = p.touchBegan(x: 3, y: 3)
        _ = p.touchEnded(x: 3, y: 3)
        #expect(p.tapped(.right, at: (40, 41)) == [.click(.right, 40, 41)])
        #expect(p.tapped(.right, at: nil) == [.click(.right, 3, 3)])
        #expect(p.tapped(.middle, at: (1, 2)) == [.click(.middle, 1, 2)])
        #expect(p.tapped(.none, at: (1, 2)) == [])
        #expect(BCDPencilPointer().tapped(.right, at: nil) == [])
    }
}
