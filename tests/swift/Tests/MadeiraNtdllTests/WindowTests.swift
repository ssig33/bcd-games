// SPDX-License-Identifier: GPL-3.0-only
// Copyright 2026 thebcd69 (BCD)
// BCD Material: additional terms under GPL-3.0 section 7 apply; see LICENSE-BCD.md.

// Decisions of win32u about a window (Sources/MadeiraNtdll).
import MadeiraNtdll
import Testing

/// WARRIORS OROCHI 4's fullscreen popup has a sunken edge: two bright lines at the bottom and the right of the picture. Only that layout
/// loses the edge; the screen is 1192 by 776.
struct FullscreenClientEdgeTests {
    private static let popup: UInt32 = 0x9408_0000   // WS_POPUP, visible, clips its siblings, a system menu
    private static let edge: UInt32 = 0x200

    private func dropped(_ style: UInt32 = popup, _ exStyle: UInt32 = edge, left: Int32 = 0, top: Int32 = 0, right: Int32 = 1192,
                         bottom: Int32 = 776) -> Bool {
        edge_on_fullscreen_popup(style, exStyle, left, top, right, bottom) == 1
    }

    @Test func aPopupOfTheScreensSizeLosesItsEdge() {
        #expect(dropped())
    }

    @Test(arguments: [0x4000_0000, 0x00c0_0000, 0x0004_0000, 0x0010_0000, 0x0020_0000] as [UInt32])
    func aChildAFrameOrAScrollBarKeepsIt(style: UInt32) {
        #expect(!dropped(Self.popup | style))
    }

    @Test func anOverlappedWindowKeepsIt() {
        #expect(!dropped(Self.popup & ~0x8000_0000))
    }

    @Test(arguments: [0, 0x280, 0x201] as [UInt32]) func onlyTheEdgeAloneCounts(exStyle: UInt32) {
        #expect(!dropped(Self.popup, exStyle))
    }

    @Test func anotherSizeOrPlaceKeepsIt() {
        #expect(!dropped(right: 800, bottom: 600))
        #expect(!dropped(right: 1191))
        #expect(!dropped(bottom: 777))
        #expect(!dropped(left: 1, right: 1193))
        #expect(!dropped(top: -1, bottom: 775))
    }
}
