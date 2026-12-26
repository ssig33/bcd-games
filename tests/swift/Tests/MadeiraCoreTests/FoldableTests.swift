// SPDX-License-Identifier: GPL-3.0-only
// Copyright 2026 thebcd69 (BCD)
// BCD Material: additional terms under GPL-3.0 section 7 apply; see LICENSE-BCD.md.
// Portions copyright 2026 Paulo Eduardo Correa (pauloec): the native iPhone Duo interface (Liquid Glass, system tabs, controller navigation, Windows desktop on Home), from thebcd69/bcd-games pull request #43; GPL-3.0-only, modified for BCD in November 2026. See THIRD-PARTY-NOTICES.md.
// Portions copyright 2026 Henrique Rocha (iqui27): the iPhone Duo tabletop pose, from thebcd69/bcd-games pull request #31; GPL-3.0-only, modified for BCD in November 2026. See THIRD-PARTY-NOTICES.md.

// Experimental support for the foldable iPhone, iPhone Duo (app/Madeira/BCDFoldable.swift): the gate (the model's identifier and a
// switch that is off by default), the tabletop pose, the inner display's shape with the Resolution choices made from it
// (app/Madeira/GuestDisplay.swift), the iPad layout's minimum width and the scene-size tracker.
import CoreGraphics
import Foundation
import Testing
@testable import MadeiraCore

private let foldable = "iPhone19,4"

@Suite("Foldable iPhone: the gate")
struct FoldableGateTests {
    /// Other devices' identifiers, and near misses of the foldable model's.
    private static let others: [String] =
        (1...5).map { "iPhone18,\($0)" }                                  // iPhone 17 family and Air
        + (1...9).filter { $0 != 4 }.map { "iPhone19,\($0)" }             // the rest of the iPhone 18 generation
        + (1...16).map { "iPhone17,\($0)" }
        + ["iPhone19,40", "iPhone19,", "iPhone19", "iPhone19,4 ", " iPhone19,4", "iphone19,4", "iPhone20,4", "iPhone119,4", "iPad19,4",
           "iPad16,3", "iPad16,5", "iPad17,1", "iPad17,3", "iPad13,8", "iPhone11,2", "iPhone13,1", "iPhone14,2", "iPhone15,2", "iPhone16,2",
           "arm64", "arm64e", "x86_64", "iPhone", "", "Watch7,1", "RealityDevice14,1", "Mac16,1"]

    @Test("the foldable model is iPhone19,4 and no other")
    func model() {
        #expect(BCDFoldableDevice.identifiers == [foldable])
        #expect(BCDFoldableDevice.isFoldable(machine: foldable))
    }

    @Test("only 1 turns the switch on; nothing stored, 0 and any other answer leave it off")
    func resolve() {
        #expect(!BCDFoldableSwitch.defaultOn)
        for on in ["1", " 1 "] { #expect(BCDFoldableSwitch.resolve(on)) }
        for off in [nil, "0", " 0\n", "", "true", "yes", "on", "2", "-1", "01", "1.0", "\u{FF11}"] {
            #expect(!BCDFoldableSwitch.resolve(off), "\(off ?? "nil")")
        }
    }

    @Test("the foldable model's gate opens with its switch on, and stays shut with it off, unset or garbled")
    func gate() {
        #expect(BCDFoldableSwitch.gate(machine: foldable, stored: "1"))
        for stored in ["0", nil, "", "maybe", "true"] {
            #expect(!BCDFoldableSwitch.gate(machine: foldable, stored: stored), "\(stored ?? "nil")")
        }
    }

    @Test("the Duo interface is off on the Duo until its switch is 1 (white space around it ignored)")
    func duoInterface() {
        for on in ["1", " 1\n"] { #expect(BCDDuoFeatures.enabled(machine: foldable, stored: on)) }
        for off in [nil, "", "0", " 0\n", "true", "yes", "maybe"] {
            #expect(!BCDDuoFeatures.enabled(machine: foldable, stored: off), "\(off ?? "nil")")
        }
    }

    @Test("with any other model identifier nothing is on, whatever the switches hold", arguments: others)
    func otherModel(machine: String) {
        #expect(!BCDFoldableDevice.isFoldable(machine: machine))
        for stored in ["1", "0", nil, "true", ""] {
            #expect(!BCDFoldableSwitch.gate(machine: machine, stored: stored), "\(stored ?? "nil")")
            #expect(!BCDDuoFeatures.enabled(machine: machine, stored: stored), "\(stored ?? "nil")")
        }
    }

    @Test("this Mac is not the foldable model, so its gate is shut")
    func thisMac() {
        #expect(!BCDFoldableDevice.isThisDevice)
        #expect(!BCDFoldable.active)
    }

    @Test("the native pages: claiming a page cleans up the outgoing one, whose late cleanup cannot release the new page")
    @MainActor func pageOwner() {
        let first = UUID(), next = UUID()
        var closed: [String] = []
        BCDDuoPageOwner.claim(first) { closed.append("first") }
        BCDDuoPageOwner.claim(next) { closed.append("next") }
        #expect(closed == ["first"])
        BCDDuoPageOwner.release(first)
        #expect(closed == ["first"])
        BCDDuoPageOwner.release(next)
        BCDDuoPageOwner.end()
        #expect(closed == ["first", "next"], "the active page cleans up exactly once")
    }
}

@Suite("Foldable iPhone: the tabletop pose")
struct FoldableTabletopTests {
    private let window = CGRect(x: 0, y: 0, width: 440, height: 956)
    private let fold = CGRect(x: 0, y: 470, width: 440, height: 16)

    private func isTabletop(_ division: CGRect) -> Bool { BCDTabletop.regions(bounds: window, division: division) != nil }

    @Test("a fold across the window splits it into the part above and the part below, each at its full width")
    func split() throws {
        let split = try #require(BCDTabletop.regions(bounds: window, division: fold))
        #expect(split.top == CGRect(x: 0, y: 0, width: 440, height: 470))
        #expect(split.bottom == CGRect(x: 0, y: 486, width: 440, height: 470))
    }

    @Test("the regions follow a window that does not start at the origin")
    func offset() {
        let split = BCDTabletop.regions(bounds: window.offsetBy(dx: 10, dy: 20), division: fold.offsetBy(dx: 10, dy: 20))
        #expect(split?.top == CGRect(x: 10, y: 20, width: 440, height: 470))
    }

    @Test("a fold like a book's spine (taller than wide), or narrower than half the window, is not a tabletop")
    func width() {
        #expect(!isTabletop(CGRect(x: 214, y: 0, width: 12, height: 956)))
        #expect(!isTabletop(CGRect(x: 0, y: 470, width: 219, height: 16)))
        #expect(isTabletop(CGRect(x: 0, y: 470, width: 220, height: 16)))
    }

    @Test("a part under 120 points on either side keeps the whole screen (nearly flat, nearly closed); 120 points is enough", arguments: [
        (119, false), (120, true), (820, true), (821, false),
    ])
    func height(y: Double, tabletop: Bool) {
        #expect(isTabletop(CGRect(x: 0, y: y, width: 440, height: 16)) == tabletop)
    }

    @Test("a fold outside the window (below its bottom edge or above its top edge) is no tabletop: a negative part is not a big one")
    func outside() {
        #expect(!isTabletop(CGRect(x: 0, y: 1300, width: 440, height: 16)))
        #expect(!isTabletop(CGRect(x: 0, y: -400, width: 440, height: 16)))
        #expect(BCDTabletop.regions(bounds: CGRect(x: 0, y: 0, width: 375, height: 667), division: CGRect(x: 0, y: 900, width: 375, height: 16)) == nil)
    }

    @Test("an empty division or an empty window gives nothing")
    func empty() {
        #expect(!isTabletop(.zero))
        #expect(BCDTabletop.regions(bounds: .zero, division: fold) == nil)
    }

    @Test("the touchpad below the fold is on unless the stored answer is 0")
    func touchpadSwitch() {
        for on in [nil, "1", " 1 ", "yes"] { #expect(BCDTabletopTouchpad.resolve(on), "\(on ?? "nil")") }
        for off in ["0", " 0"] { #expect(!BCDTabletopTouchpad.resolve(off)) }
    }

    @Test("a gesture starting below the fold is the touchpad's; above the fold, on the fold, with no pose or turned off it is not")
    func touchpad() throws {
        let below = try #require(BCDTabletop.regions(bounds: window, division: fold)).bottom
        let inside = CGPoint(x: 220, y: 700)
        #expect(BCDTabletopTouchpad.owns(inside, below: below, on: true))
        #expect(BCDTabletopTouchpad.owns(CGPoint(x: 0, y: 486), below: below, on: true))
        #expect(!BCDTabletopTouchpad.owns(CGPoint(x: 220, y: 300), below: below, on: true))
        #expect(!BCDTabletopTouchpad.owns(CGPoint(x: 220, y: 478), below: below, on: true))
        #expect(!BCDTabletopTouchpad.owns(inside, below: nil, on: true))
        #expect(!BCDTabletopTouchpad.owns(inside, below: .zero, on: true))
        #expect(!BCDTabletopTouchpad.owns(inside, below: below, on: false))
    }
}

@Suite("Foldable iPhone: the display's shape")
struct FoldableDisplayTests {
    private let outer = ResolutionChoices.Screen(points: CGSize(width: 678, height: 466), pixels: CGSize(width: 2034, height: 1398))

    private func inner() throws -> ResolutionChoices.Screen {
        let open = try #require(BCDFoldable.screen(active: true))
        return ResolutionChoices.Screen(points: open.points, pixels: open.pixels)
    }

    @Test("a shut gate returns no screen, so the existing reading of the screen stays")
    func shut() {
        #expect(BCDFoldable.screen(active: false) == nil)
        #expect(BCDFoldable.innerScreen == nil)
    }

    @Test("an open gate returns the inner display, 2670x1878 px landscape")
    func open() throws {
        let inner = try inner()
        #expect(inner.pixels == CGSize(width: 2670, height: 1878))
        #expect(inner.points.width > inner.points.height)
    }

    @Test("the two displays have nearly one shape (1.422 and 1.455: 2.3% apart)")
    func shape() throws {
        #expect(abs(ResolutionChoices.aspect(try inner()) / ResolutionChoices.aspect(outer) - 1) < 0.025)
    }

    @Test("a new entry's default Resolution is 1280x720 on both displays and on an 11-inch iPad, and a 19.5:9 iPhone's own shape")
    func defaultSize() throws {
        let ipad = ResolutionChoices.Screen(points: CGSize(width: 1180, height: 820), pixels: CGSize(width: 2360, height: 1640))
        let phone = ResolutionChoices.Screen(points: CGSize(width: 956, height: 440), pixels: CGSize(width: 2868, height: 1320))
        for (screen, width, height) in [(try inner(), 1280, 720), (outer, 1280, 720), (ipad, 1280, 720), (phone, 1408, 648)] {
            let size = ResolutionChoices.defaultSize(for: screen)
            #expect(size == (width, height), "\(screen.pixels)")
        }
    }

    @Test("the screen-shaped choices are light, about 720p, about 1080p and native")
    func ownShape() throws {
        #expect(ResolutionChoices.groups(for: try inner()).first?.choices.map(\.value) == ["936x656", "1152x808", "1720x1208", "2670x1878"])
    }

    @Test("the 16:9 sizes say bars above and below, the 4:3 sizes bars at the sides")
    func bars() throws {
        let titles = ResolutionChoices.groups(for: try inner()).map(\.title)
        #expect(titles.contains { $0.contains("16:9") && $0.contains("bars above and below") })
        #expect(titles.contains { $0.contains("4:3") && $0.contains("bars at the sides") })
    }

    @Test("no 720-lines special case: the default already has 720 lines")
    func screen720() throws {
        #expect(ResolutionChoices.screen720(for: try inner()) == nil)
    }

    @Test("the iPad layout needs 700 pt: both displays in portrait, the outer one and a Split View half are compact", arguments: [
        626, 669, 466, 678, 445, 313, 699.9,
    ])
    func compact(width: Double) {
        #expect(BCDFoldableLayout.compact(forWidth: width))
    }

    @Test("the inner display in landscape, an iPad mini and an 11-inch iPad are not compact, nor is a window without a width", arguments: [
        700, 744, 820, 890, 1133, 1180, 1376, 0, -5,
    ])
    func notCompact(width: Double) {
        #expect(!BCDFoldableLayout.compact(forWidth: width))
    }
}

@Suite("Foldable iPhone: the scene-size tracker")
struct FoldableTrackerTests {
    private func snap(_ w: Double, _ h: Double, _ t: Double = 0, _ l: Double = 0, _ b: Double = 0, _ r: Double = 0) -> BCDFoldableSnapshot {
        BCDFoldableSnapshot(width: w, height: h, top: t, left: l, bottom: b, right: r)
    }

    /// A tracker that has seen the first pass of a session at this size.
    private func tracker(at first: BCDFoldableSnapshot) -> BCDFoldableTracker {
        var tracker = BCDFoldableTracker()
        _ = tracker.note(first)
        return tracker
    }

    @Test("the first pass of a session changes nothing; the same size again and sub-point noise are unchanged")
    func first() {
        var tracker = BCDFoldableTracker()
        let first = tracker.note(snap(678, 466))
        #expect(first == .first)
        #expect(tracker.previous == nil)
        let same = tracker.note(snap(678, 466))
        #expect(same == .unchanged)
        let noise = tracker.note(snap(678.4, 465.6))
        #expect(noise == .unchanged)
        #expect(tracker.changes == 0)
    }

    @Test("an unfold and a rotation are resizes; the tracker remembers where it came from")
    func resized() {
        var tracker = tracker(at: snap(678, 466))
        let unfold = tracker.note(snap(890, 626))
        #expect(unfold == .resized)
        #expect(tracker.changes == 1)
        #expect(tracker.previous == snap(678, 466))
        #expect(tracker.last == snap(890, 626))
        let rotation = tracker.note(snap(626, 890))
        #expect(rotation == .resized)
        #expect(tracker.changes == 2)
    }

    @Test("a move of the safe area alone, each side by itself, is .insets; together with the window's size it is .resized")
    func insets() {
        var tracker = tracker(at: snap(626, 890))
        for (n, moved) in [snap(626, 890, 0, 0, 0, 60), snap(626, 890, 10, 0, 0, 60), snap(626, 890, 10, 5, 0, 60), snap(626, 890, 10, 5, 7, 60)].enumerated() {
            let change = tracker.note(moved)
            #expect(change == .insets, "\(moved)")
            #expect(tracker.changes == n + 1)
        }
        let both = tracker.note(snap(466, 678))
        #expect(both == .resized)
    }

    @Test("a new session starts from .first again")
    func reset() {
        var tracker = tracker(at: snap(890, 626))
        _ = tracker.note(snap(466, 678))
        tracker.reset()
        let first = tracker.note(snap(466, 678))
        #expect(first == .first)
        #expect(tracker.changes == 0)
    }

    @Test("the aspect is the long side over the short one, 0 without a size")
    func aspect() {
        #expect(abs(snap(890, 626).aspect - 1.4217) < 0.001)
        #expect(abs(snap(626, 890).aspect - 1.4217) < 0.001)
        #expect(snap(0, 0).aspect == 0)
    }

    @Test("the log line starts with [foldable], names both sizes, the aspect and the extra facts; the first one says session start")
    func line() {
        let line = BCDFoldableTracker.line(.resized, now: snap(890, 626), was: snap(678, 466), changes: 1, extra: "scene=890x626")
        #expect(line.hasPrefix("[foldable] resized from 678x466 pt"))
        for part in ["now 890x626 pt", "aspect 1.42", "change=1"] { #expect(line.contains(part), "\(part)") }
        #expect(line.hasSuffix("scene=890x626"))
        #expect(BCDFoldableTracker.line(.first, now: snap(1, 1), was: nil, changes: 0, extra: "").hasPrefix("[foldable] session start:"))
    }
}
