// SPDX-License-Identifier: GPL-3.0-only
// Copyright 2026 thebcd69 (BCD)
// BCD Material: additional terms under GPL-3.0 section 7 apply; see LICENSE-BCD.md.

// The screen orientation lock (app/Madeira/BCDOrientation.swift; its UIKit part is left out on the Mac): the choice, the rule that picks
// it, the game page's list, the log lines, and which orientations a lock allows.
import Foundation
import Testing
@testable import MadeiraCore

@Suite("Orientation lock: the choice")
struct OrientationChoiceTests {
    @Test("no setting, an empty one, an unknown word and off follow the device", arguments: [nil, "", "sideways", "off"] as [String?])
    func free(setting: String?) {
        #expect(BCDOrientationChoice(setting: setting) == .free)
    }

    @Test("landscape in any case and with spaces, and the two sides", arguments: [
        ("  Landscape ", BCDOrientationChoice.landscape), ("landscape-camera-left", .landscapeCameraLeft), ("landscape-camera-right", .landscapeCameraRight),
    ])
    func landscape(setting: String, expected: BCDOrientationChoice) {
        #expect(BCDOrientationChoice(setting: setting) == expected)
    }

    @Test("free is not locked, the rest are")
    func locked() {
        #expect(!BCDOrientationChoice.free.locked)
        #expect(BCDOrientationChoice.allCases.filter(\.locked).count == 3)
    }

    @Test("free is the key removed; the others are their words")
    func setting() {
        #expect(BCDOrientationChoice.free.setting == nil)
        #expect(BCDOrientationChoice.landscape.setting == "landscape")
        #expect(BCDOrientationChoice.landscapeCameraLeft.setting == "landscape-camera-left")
    }

    @Test("a setting round-trips", arguments: BCDOrientationChoice.allCases)
    func roundTrip(choice: BCDOrientationChoice) {
        #expect(BCDOrientationChoice(setting: choice.setting) == choice)
    }

    @Test("the choices offered are the four, follow-the-device first")
    func offered() {
        #expect(BCDOrientationChoice.offered == [.free, .landscape, .landscapeCameraLeft, .landscapeCameraRight])
        #expect(Set(BCDOrientationChoice.offered) == Set(BCDOrientationChoice.allCases))
    }

    @Test("the labels are short plain English and all different")
    func labels() {
        let labels = BCDOrientationChoice.allCases.map(\.label)
        #expect(Set(labels).count == 4)
        #expect(labels.allSatisfy { $0.count <= 32 && !$0.contains("  ") })
        #expect(BCDOrientationChoice.free.label == "Follow the device")
        #expect(BCDOrientationChoice.landscape.label == "Landscape")
    }
}

@Suite("Orientation lock: the game's own choice first, else Settings', else the device's")
struct OrientationRuleTests {
    @Test("the rule", arguments: [
        (nil, nil, .free),                                                  // no choice anywhere
        ("landscape", nil, .landscape), ("landscape", "", .landscape),      // no game choice takes Settings'
        ("landscape", "landscape-camera-right", .landscapeCameraRight),     // a game's own beats Settings'
        (nil, "landscape", .landscape),
        ("landscape", "off", .free),                                        // its own off beats a Settings landscape
        ("landscape", "tilted", .landscape), (nil, "tilted", .free),        // an unknown game word falls back to Settings
    ] as [(String?, String?, BCDOrientationChoice)])
    func effective(global: String?, game: String?, expected: BCDOrientationChoice) {
        #expect(BCDOrientationRules.effective(global: global, game: game) == expected)
    }

    private static let words: [String?] = [nil, "", "off", "landscape", "landscape-camera-left", "landscape-camera-right", "junk"]

    @Test("every pair of words", arguments: words, words)
    func pairs(global: String?, game: String?) {
        let want: BCDOrientationChoice
        if let game, !game.isEmpty, let own = BCDOrientationChoice(rawValue: game) { want = own } else { want = BCDOrientationChoice(setting: global) }
        #expect(BCDOrientationRules.effective(global: global, game: game) == want)
    }

    @Test("the page's first choice follows Settings and says what Settings has", arguments: [
        (nil, "As in Settings: follow the device"), ("landscape", "As in Settings: landscape"),
        ("landscape-camera-left", "As in Settings: landscape, camera on the left"),
    ] as [(String?, String)])
    func pageFirst(global: String?, label: String) {
        #expect(BCDOrientationRules.gameChoices(global: global).first?.label == label)
    }

    @Test("the page's values: as in Settings, then the four choices by their words, all distinct")
    func pageValues() {
        let values = BCDOrientationRules.gameChoices(global: nil).map { $0.value }
        #expect(values.first == "")
        #expect(values.dropFirst() == ["off", "landscape", "landscape-camera-left", "landscape-camera-right"])
        #expect(Set(values).count == values.count)
    }
}

@Suite("Orientation lock: the [device] window: line")
struct OrientationWindowLineTests {
    private func line(scene: (Double, Double) = (1180, 820), screen: (Double, Double) = (1180, 820), fullScreen: Bool? = true, restrictions: Bool? = false,
                      scenes: Int = 1, screens: Int = 1, idiom: String = "pad", plist: Int = 3, requires: Bool = false, delegate: Int = 3) -> String {
        BCDWindowReport.line(BCDWindowReport.Facts(
            scene: scene, screen: screen, fullScreen: fullScreen, restrictions: restrictions, scenes: scenes, screens: screens, idiom: idiom,
            plistOrientations: plist, requiresFullScreen: requires, delegateOrientations: delegate))
    }

    @Test("a full-screen iPad: the scene fills the screen, three orientations, no full-screen key")
    func fullScreen() {
        #expect(line() == "[device] window: scene=1180x820 pt screen=1180x820 pt (full size) full-screen=1 size-restrictions=0 scenes=1 screens=1 idiom=pad plist-orientations=3 requires-full-screen=0 delegate-orientations=3")
    }

    @Test("a scene smaller than the screen is a window")
    func window() {
        #expect(line(scene: (900, 640), fullScreen: false, restrictions: true).contains("(a window) full-screen=0 size-restrictions=1"))
    }

    @Test("a scene that is the screen turned is full size")
    func turned() {
        #expect(line(scene: (820, 1180)).contains("(full size)"))
    }

    @Test("no scene says so and keeps the other facts")
    func noScene() {
        #expect(line(scene: (0, 0), screen: (0, 0), fullScreen: nil, restrictions: nil, scenes: 0, screens: 0)
                == "[device] window: no scene full-screen=unknown size-restrictions=unknown scenes=0 screens=0 idiom=pad plist-orientations=3 requires-full-screen=0 delegate-orientations=3")
    }

    @Test("an external display is a second screen")
    func external() {
        #expect(line(scenes: 2, screens: 2).contains("scenes=2 screens=2"))
    }

    @Test("the full-screen key and a locked delegate show")
    func locked() {
        #expect(line(requires: true, delegate: 2).hasSuffix("requires-full-screen=1 delegate-orientations=2"))
    }

    @Test("no name, path or identifier: digits, flags and the idiom only")
    func plain() {
        #expect(line().range(of: "^\\[device\\] window: [a-z0-9=\\- ().]+$", options: .regularExpression) != nil)
    }
}

// UIKit's raw values: mask portrait 2, upside down 4, right 8, left 16 (landscape 24); interface orientation portrait 1, upside down 2,
// right 3, left 4.
@Suite("Orientation lock: whether a scene fits the lock")
struct OrientationFitTests {
    @Test("allows", arguments: [
        (UInt(8), 3, true), (8, 1, false), (8, 4, false),                   // camera on the left: the interface's landscapeRight only
        (24, 3, true), (24, 4, true), (24, 1, false), (24, 2, false),       // landscape on either side
        (30, 0, false), (30, 9, false), (UInt.max, -1, false),              // an unknown orientation fits nothing
    ])
    func allows(mask: UInt, interface: Int, expected: Bool) {
        #expect(BCDOrientationRules.allows(mask: mask, interfaceRaw: interface) == expected)
    }

    @Test("the check line: a matching scene, and a portrait scene under a landscape lock (402x874)")
    func checkLine() {
        #expect(BCDOrientationRules.checkLine(lock: "landscape-camera-left", reason: "start", sceneW: 874, sceneH: 402, interfaceRaw: 3, fits: true)
                == "[orientation] check: lock=landscape-camera-left reason=start scene=874x402 interface=3 matches")
        #expect(BCDOrientationRules.checkLine(lock: "landscape-camera-left", reason: "activate", sceneW: 402, sceneH: 874, interfaceRaw: 1, fits: false)
                == "[orientation] check: lock=landscape-camera-left reason=activate scene=402x874 interface=1 turns again")
    }
}
