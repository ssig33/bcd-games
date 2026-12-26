// SPDX-License-Identifier: GPL-3.0-only
// Copyright 2026 thebcd69 (BCD)
// BCD Material: additional terms under GPL-3.0 section 7 apply; see LICENSE-BCD.md.

// "End the game now" (app/Madeira/SessionForceEnd.swift), for a game that ignores Close: 45 s after the player's Close the session is
// still up, BCD says so and the menu's quit row ends the session.
import Foundation
import Testing
@testable import MadeiraCore

private typealias F = SessionForceEnd

@Suite("End the game now: when it is offered")
struct SessionForceEndPhaseTests {
    @Test("45 s after Close it is offered; 10 s after the player chose it, the session still up is said")
    func times() {
        #expect(F.offerAfter == 45)
        #expect(F.recoverAfter == 10)
    }

    @Test("the phase of a session that is up", arguments: [
        (nil, nil, SessionForceEnd.Phase.none),       // no Close, nothing offered
        (0, nil, .none), (44.99, nil, .none),         // a game that is saving is left alone
        (45, nil, .offered), (600, nil, .offered),    // offered, and stays offered
        (50, 0, .ending), (59, 9.99, .ending),        // the player chose it: the engine is ending the session
        (60, 10, .stuck), (900, 800, .stuck),         // still up 10 s after: only closing BCD is left
        (nil, 20, .none),                             // choosing it without having asked to close is no state
    ] as [(Double?, Double?, SessionForceEnd.Phase)])
    func phase(sinceClose: Double?, sinceEnd: Double?, expected: SessionForceEnd.Phase) {
        #expect(F.phase(sinceClose: sinceClose, sinceEnd: sinceEnd, sessionUp: true) == expected)
    }

    @Test("a session that is over offers and says nothing, in every state",
          arguments: [nil, 0, 45, 1000] as [Double?], [nil, 0, 20] as [Double?])
    func over(sinceClose: Double?, sinceEnd: Double?) {
        #expect(F.phase(sinceClose: sinceClose, sinceEnd: sinceEnd, sessionUp: false) == .none)
    }

    /// Tick by tick, as the library's poll walks it (every 0.5 s): the phases come once each and in order.
    @Test("a run of 80 s: nothing, offered at 45, ending when chosen, stuck 10 s later")
    func run() {
        var seen: [F.Phase] = []
        var chosenAt: Double?
        var t = 0.0
        while t <= 80 {
            let phase = F.phase(sinceClose: t, sinceEnd: chosenAt.map { t - $0 }, sessionUp: true)
            if phase != seen.last { seen.append(phase) }
            if phase == .offered, t >= 52, chosenAt == nil { chosenAt = t }   // the player takes a few seconds to choose
            t += 0.5
        }
        #expect(seen == [.none, .offered, .ending, .stuck])
    }

    @Test("only a game that is showing: not the Windows desktop, not a start under way",
          arguments: [(false, false, true), (true, false, false), (false, true, false), (true, true, false)])
    func applies(desktop: Bool, launching: Bool, expected: Bool) {
        #expect(F.applies(desktop: desktop, launching: launching) == expected)
    }
}

@Suite("End the game now: the words")
struct SessionForceEndWordsTests {
    @Test("the session line says what to do")
    func offer() {
        #expect(F.offerWords == "The game did not close. Open the menu and choose End the game now. Unsaved progress is lost.")
    }

    @Test("the menu's row, its question and its answer are called End the game now")
    func titles() {
        #expect(F.menuTitle == "End the game now")
        #expect(F.answerTitle == F.menuTitle)
        #expect(F.confirmTitle == "End the game now?")
        #expect(F.endingWords == "Ending the game…")
    }

    @Test("the last words are the Windows desktop's own wording")
    func stuck() {
        #expect(F.stuckWords == "The game could not be ended. Restart BCD to recover.")
    }

    @Test("both say that what is not saved is lost")
    func unsaved() {
        #expect(F.confirmMessage.contains("without waiting"))
        #expect(F.confirmMessage.contains("haven't saved"))
        #expect(F.menuDetail.contains("haven't saved"))
    }

    @Test("the log line says how long after Close and what was still running")
    func logLine() {
        #expect(F.logLine(secondsAfterClose: 47, running: 0, names: "")
                == "[force-end] player ended the game 47 s after Close: no process of its own was left")
        #expect(F.logLine(secondsAfterClose: 61, running: 2, names: "hollow_knight.exe steam.exe")
                == "[force-end] player ended the game 61 s after Close: 2 process(es) still run (hollow_knight.exe steam.exe)")
    }

    @Test("no old name, no address, no person in any of the words", arguments: [
        F.offerWords, F.endingWords, F.stuckWords, F.menuTitle, F.menuDetail, F.confirmTitle, F.confirmMessage, F.answerTitle,
    ])
    func clean(words: String) {
        #expect(!words.localizedCaseInsensitiveContains("madeira"))
        #expect(!words.contains("@"))
        #expect(!words.contains("http"))
    }
}
