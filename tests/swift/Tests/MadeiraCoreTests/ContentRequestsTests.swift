// SPDX-License-Identifier: GPL-3.0-only

// What the player asked of an installed game (BCDContentRequests in app/Madeira/BCDContent/BCDContentQueue.swift), over a restart of BCD:
// a second value made from the same file stands for the restarted app.
import Foundation
import Testing
@testable import MadeiraCore

@Suite("What was asked of an installed game")
@MainActor struct ContentRequestsTests {
    @Test("a repair is still a repair after a restart, and each game keeps its own")
    func kept() throws {
        let folder = try TemporaryFolder(), file = folder.url.appendingPathComponent("Epic/requested.json")
        var asked = BCDContentRequests<BCDGOGJobKind>(file: file)
        asked["a"] = .repair
        asked["b"] = .update
        let restarted = BCDContentRequests<BCDGOGJobKind>(file: file)
        #expect(restarted["a"] == .repair)
        #expect(restarted["b"] == .update)
        #expect(restarted["c"] == nil)
    }

    @Test("a job that is done or cancelled leaves nothing for the next start")
    func cleared() throws {
        let folder = try TemporaryFolder(), file = folder.url.appendingPathComponent("requested.json")
        var asked = BCDContentRequests<BCDGOGJobKind>(file: file)
        asked["a"] = .repair
        asked["a"] = nil
        #expect(BCDContentRequests<BCDGOGJobKind>(file: file)["a"] == nil)
    }

    @Test("a file that cannot be read counts as nothing asked, and is written anew")
    func unreadable() throws {
        let folder = try TemporaryFolder(), file = try folder.write("{\"a\":", to: "requested.json")
        var asked = BCDContentRequests<BCDGOGJobKind>(file: file)
        #expect(asked["a"] == nil)
        asked["a"] = .repair
        #expect(BCDContentRequests<BCDGOGJobKind>(file: file)["a"] == .repair)
    }
}
