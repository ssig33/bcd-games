// SPDX-License-Identifier: GPL-3.0-only
// Copyright 2026 thebcd69 (BCD)
// BCD Material: additional terms under GPL-3.0 section 7 apply; see LICENSE-BCD.md.

// Settings > Feedback > "Attach my last game's log" (app/Madeira/BCDFeedbackAttach.swift): a bug report carries the newest game log
// unless the person turns that off, another message only when the person turns the switch on for it, and the words say so.
import Foundation
import Testing
@testable import MadeiraCore

private typealias A = BCDFeedbackAttach

@Suite("Attach my last game's log: the choice")
struct FeedbackAttachChoiceTests {
    /// Runs `body` with a defaults database of its own.
    private func withDefaults(_ body: (_ defaults: UserDefaults, _ suite: String) throws -> Void) throws {
        let suite = "bcd-feedback-attach-test-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        try body(defaults, suite)
    }

    @Test("the key")
    func key() {
        #expect(A.key == "bcd.feedback.attachLogToBugs")
    }

    @Test("on by default with nothing stored; off is kept; on again removes the key")
    func stored() throws {
        try withDefaults { defaults, _ in
            #expect(A.bugChoice(defaults) == true)
            #expect(defaults.object(forKey: A.key) == nil)
            A.setBugChoice(false, defaults)
            #expect(A.bugChoice(defaults) == false)
            #expect(defaults.object(forKey: A.key) as? Bool == false)
            A.setBugChoice(true, defaults)
            #expect(A.bugChoice(defaults) == true)
            #expect(defaults.object(forKey: A.key) == nil)
        }
    }

    @Test("the choice survives a new reader of the same defaults (the next launch)")
    func nextLaunch() throws {
        try withDefaults { defaults, suite in
            A.setBugChoice(false, defaults)
            let again = try #require(UserDefaults(suiteName: suite))
            #expect(A.bugChoice(again) == false)
        }
    }

    @Test("a bug report follows its stored choice, any other message the switch turned for it, and nothing goes without a log", arguments: [
        // isBug, bugChoice, otherChoice, hasLog, attached
        (true, true, true, true, true), (true, true, true, false, false),        // no log, whatever the choices
        (true, true, false, true, true), (true, true, false, false, false),      // by default a bug report carries the log
        (true, false, true, true, false), (true, false, true, false, false),
        (true, false, false, true, false), (true, false, false, false, false),
        (false, true, true, true, true), (false, true, true, false, false),
        (false, true, false, true, false), (false, true, false, false, false),   // by default another message does not
        (false, false, true, true, true), (false, false, true, false, false),
        (false, false, false, true, false), (false, false, false, false, false),
    ])
    func attaches(isBug: Bool, bugChoice: Bool, otherChoice: Bool, hasLog: Bool, expected: Bool) {
        #expect(A.attaches(isBug: isBug, bugChoice: bugChoice, otherChoice: otherChoice, hasLog: hasLog) == expected)
    }
}

@Suite("Attach my last game's log: the words")
struct FeedbackAttachWordsTests {
    private static let game = A.Shown(name: "hollow_knight.exe-2026-11-21_20-14-05.txt", when: "21 Nov, 20:14", size: "3.2 MB", hasGame: true)
    private static let own = A.Shown(name: "bcd-log.txt", when: "22 Nov, 09:00", size: "120 KB", hasGame: false)
    private static let bugOn = A.note(isBug: true, on: true, log: game)
    private static let bugOff = A.note(isBug: true, on: false, log: game)
    private static let otherOn = A.note(isBug: false, on: true, log: game)
    private static let otherOff = A.note(isBug: false, on: false, log: game)

    @Test("the game a log is named after", arguments: [
        ("hollow_knight.exe-2026-11-21_20-14-05.txt", "hollow_knight.exe"), ("war3.exe-2026-10-19_09-12-40.txt", "war3.exe"),
        ("bcd-log.txt", "bcd-log"), ("weird", "weird"), ("a-b.exe-2026-01-02_03-04-05.txt", "a-b.exe"),
    ])
    func gameName(log: String, expected: String) {
        #expect(A.game(of: log) == expected)
    }

    @Test("BCD's own two logs are told apart",
          arguments: [("bcd-log.txt", true), ("bcd-log.prev.txt", true), ("war3.exe-2026-10-19_09-12-40.txt", false)])
    func appLog(name: String, expected: Bool) {
        #expect(A.isAppLog(name) == expected)
    }

    @Test("the row names the game, the day and the size; BCD's own log says no game ran in it")
    func detail() {
        #expect(A.detail(Self.game) == "Game: hollow_knight.exe · 21 Nov, 20:14 · 3.2 MB")
        #expect(A.detail(Self.own) == "BCD's own log · 22 Nov, 09:00 · 120 KB · no game ran in it")
    }

    @Test("four states, four notes, each names what would be attached")
    func notes() {
        let notes = [Self.bugOn, Self.bugOff, Self.otherOn, Self.otherOff]
        #expect(Set(notes).count == 4)
        for note in notes { #expect(note.hasPrefix("Game: hollow_knight.exe · 21 Nov, 20:14 · 3.2 MB.")) }
    }

    @Test("a bug report with the switch on: it goes with every one, how to turn it off, and that it is cleaned")
    func bugReportOn() {
        #expect(Self.bugOn.contains("every bug report"))
        #expect(Self.bugOn.contains("Turn this off"))
        #expect(Self.bugOn.contains("cleaned on this device"))
    }

    @Test("off for bugs, on for another message, off for another message: each says what happens")
    func otherStates() {
        #expect(Self.bugOff.contains("Bug reports go without it"))
        #expect(Self.otherOn.contains("goes with this message"))
        #expect(Self.otherOff.contains("Bug reports carry it unless you turn that off"))
    }

    @Test("no log: one plain sentence")
    func noLog() {
        #expect(A.note(isBug: true, on: true, log: nil) == "No log yet. One appears once a game has run.")
        #expect(A.note(isBug: false, on: false, log: nil) == A.note(isBug: true, on: false, log: nil))
    }

    @Test("the row's title")
    func title() {
        #expect(A.title == "Attach my last game's log")
    }

    @Test("when the log cannot go, the words stay and the row to turn off is named by its own title")
    func logFailed() {
        #expect(A.logFailed("Offline.") == "Your log was not sent: Offline. Your message is still here. "
                + "Turn off \u{201C}Attach my last game's log\u{201D} to send it alone.")
    }

    @Test("the privacy line for the log says what is taken out and where",
          arguments: ["user names", "e-mail addresses", "IP addresses", "on this device"])
    func privacy(words: String) {
        #expect(A.privacyWithLog.contains(words))
    }

    @Test("no old name, no address, no person in any of the words", arguments: [
        bugOn, bugOff, otherOn, otherOff, A.title, A.privacyWithLog, A.detail(own), A.logFailed("x"),
    ])
    func clean(words: String) {
        #expect(!words.localizedCaseInsensitiveContains("madeira"))
        #expect(!words.contains("@"))
        #expect(!words.contains("http"))
    }
}
