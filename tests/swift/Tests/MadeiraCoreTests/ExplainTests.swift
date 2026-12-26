// SPDX-License-Identifier: GPL-3.0-only
// Copyright 2026 thebcd69 (BCD)
// BCD Material: additional terms under GPL-3.0 section 7 apply; see LICENSE-BCD.md.

// The in-app "What does this mean?" (app/Madeira/BCDExplain.swift): which explanation a message the app shows gets.
import Testing
@testable import MadeiraCore

@Suite("In-app explanations")
struct ExplainTests {
    @Test("each message finds its explanation", arguments: [
        ("jit-needed", "JIT has to be enabled before a game can start."),
        ("jit-then-play", "JIT is now enabled, but the game didn't start. Tap Play once more."),
        ("one-session", "Another session is still running."),
        ("desktop-running", "Windows is still running. On Home, choose Open under Windows desktop to return to it, or Stop before starting a game."),
        ("memory-limit", "This install lacks the increased memory limit"),
        ("drive-missing", "The external drive is not connected. Plug it in, then try again."),
        ("steam-signin", "Steam no longer accepts your sign-in. Sign out of Steam in Settings, then sign in again."),
        ("free-space", "Not enough free space: "),
        ("command-line", "The program path or its launch arguments are longer than BCD allows."),
    ])
    func explained(id: String, message: String) {
        #expect(BCDExplain.explanation(for: message)?.id == id)
    }

    @Test("a message without an entry, and no message, get nothing", arguments: ["Saving the library failed: disk", "", nil])
    func unexplained(message: String?) {
        #expect(BCDExplain.explanation(for: message) == nil)
    }

    @Test("the entries: ids are unique, the pieces to look for are lower case, the texts are not empty")
    func entries() {
        #expect(Set(BCDExplain.entries.map(\.explanation.id)).count == BCDExplain.entries.count)
        for entry in BCDExplain.entries {
            #expect(entry.match == entry.match.lowercased())
            #expect(!entry.explanation.text.isEmpty, "\(entry.explanation.id)")
        }
    }
}
