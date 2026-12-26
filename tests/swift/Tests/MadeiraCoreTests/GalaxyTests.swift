// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright 2026 the Playport authors
// This file was taken from Playport's GOGClientKit tests, GalaxyTests.swift
// (https://github.com/playportdev/playport/tree/412de5f8c0bdd26d84e0127eb5776ba992e3b152/app), as Madeira carries it
// (https://github.com/willfaust/Madeira branch playport/gog, commit 9d6dad8 by intraducine:
// app/Packages/GOGClient/Tests/GOGClientKitTests/GalaxyTests.swift). GPL-3.0-or-later with the Madeira Converter Exception, version 1,
// as adopted by Playport (app/Madeira/legal/PLAYPORT.txt). See THIRD-PARTY-NOTICES.md.
// Modified by BCD (thebcd69), 2026-11-14: ContentKit's Secret, Logger and ClientError are BCD's GalaxySecret, GalaxyLog and GalaxyError
// (a refusal is `.refused`, and the "any other failure" case uses `.protocolChanged`, since BCD's GalaxyError has no transport case);
// GOG's desktop client ID is BCDGOGAuth's; the redaction the token lines go through is BCD's (BCDContentLog.redact) instead of Playport's
// Redactor.
// Modified for bcd-games, 2026-12-26: Swift Testing instead of XCTest; the socket tests wait on threads of their own.
import Foundation
import Testing
#if canImport(Glibc)
import Glibc
#elseif canImport(Darwin)
import Darwin
#endif
@testable import MadeiraCore

/// The local Galaxy service (decision 0063): the wire, the service against fakes, the socket.
@Suite("GOG Galaxy: Playport's tests of the wire, the service and the socket")
struct GalaxyTests {
    static let secret = String(repeating: "ab", count: 32)
    static let client = GOGGalaxyClient(clientID: "51234567890123456", clientSecret: GalaxySecret(secret))
    static let refreshToken = "game-refresh-" + String(repeating: "7", count: 40)
    static let accessToken = "game-access-" + String(repeating: "5", count: 40)
    static let userID: UInt64 = 48_123_456_789_012_345

    final class Tokens: GalaxyTokenSource, @unchecked Sendable {
        var minted = 0, refreshed = 0
        var fail: GalaxyError?
        var expiresIn: TimeInterval = 3600
        func gameToken(for client: GOGGalaxyClient) async throws -> GOGGameToken {
            if let fail { throw fail }
            minted += 1
            return GOGGameToken(accessToken: GalaxySecret(GalaxyTests.accessToken), refreshToken: GalaxySecret(GalaxyTests.refreshToken),
                                expiresAt: Date().addingTimeInterval(expiresIn), userID: String(GalaxyTests.userID))
        }
        func refreshGameToken(_ refreshToken: GalaxySecret, for client: GOGGalaxyClient) async throws -> GOGGameToken {
            refreshed += 1
            return GOGGameToken(accessToken: GalaxySecret("refreshed-access"), refreshToken: refreshToken,
                                expiresAt: Date().addingTimeInterval(3600), userID: String(GalaxyTests.userID))
        }
    }

    final class HTTP: GalaxyHTTP, @unchecked Sendable {
        struct Call { var method: String; var url: URL; var bearer: String?; var json: [String: Any]? }
        var calls: [Call] = []
        var replies: [String: (Int, String)] = [:]
        func send(_ method: String, _ url: URL, bearer: GalaxySecret?, json: [UInt8]?, language: String?) async throws -> (status: Int, body: [UInt8]) {
            calls.append(Call(method: method, url: url, bearer: bearer?.value,
                              json: json.flatMap { try? JSONSerialization.jsonObject(with: Data($0)) as? [String: Any] }))
            let r = replies[method + " " + url.path] ?? (200, "{}")
            return (r.0, Array(r.1.utf8))
        }
    }

    final class Lines: @unchecked Sendable {
        private let lock = NSLock()
        private var all: [String] = []
        var logger: GalaxyLog { GalaxyLog { line in self.lock.withLock { self.all.append(line) } } }
        var text: String { lock.withLock { all.joined(separator: "\n") } }
    }

    func authRequest(id: String = GalaxyTests.client.clientID, secret: String = GalaxyTests.secret, oseq: UInt32 = 1) -> GalaxyFrame {
        var w = GalaxyProto.Writer()
        w.string(1, id)
        w.string(2, secret)
        w.uint(5, 4242)
        return GalaxyFrame(sort: 1, type: 3, oseq: oseq, payload: w.bytes)
    }

    func service(_ tokens: Tokens = Tokens(), _ http: HTTP = HTTP(), _ lines: Lines = Lines()) -> GalaxyService {
        GalaxyService(client: Self.client, tokens: tokens, http: http, log: lines.logger)
    }

    // MARK: wire

    @Test("a frame round-trips and waits for its whole bytes")
    func aFrameRoundTripsAndWaitsForItsWholeBytes() throws {
        let f = GalaxyFrame(sort: 1, type: 3, oseq: 77, payload: [1, 2, 3])
        let bytes = f.encoded
        #expect(try GalaxyFrame.parse(Array(bytes.prefix(1))) == nil)
        #expect(try GalaxyFrame.parse(Array(bytes.dropLast())) == nil, "a frame short of its payload waits")
        let (back, used) = try #require(try GalaxyFrame.parse(bytes + [9, 9]))
        #expect(back == f)
        #expect(used == bytes.count)
        let r = f.reply(type: 4, status: .forbidden)
        let (rb, _) = try #require(try GalaxyFrame.parse(r.encoded))
        #expect(rb.rseq == 77)
        #expect(rb.status == 403)
        #expect(f.reply(type: 4).status == nil, "an OK reply leaves the status out")
    }

    @Test("a malformed or oversized frame is refused")
    func aMalformedOrOversizedFrameIsRefused() {
        #expect(throws: GalaxyFrame.ParseError.malformedHeader) { try GalaxyFrame.parse([0, 0]) }
        #expect(throws: (any Error).self) { try GalaxyFrame.parse([0, 2, 0xFF, 0xFF]) }
        var h = GalaxyProto.Writer()
        h.uint(1, 1)
        h.uint(2, 3)
        h.uint(3, UInt64(GalaxyFrame.maxPayload + 1))
        #expect(throws: GalaxyFrame.ParseError.tooLarge(GalaxyFrame.maxPayload + 1)) { try GalaxyFrame.parse([0, UInt8(h.bytes.count)] + h.bytes) }
        #expect(throws: (any Error).self, "a length past the end") { try GalaxyProto.decode([0x0A, 0x05, 1]) }
    }

    @Test("fields round-trip, including a negative int32 and fixed widths")
    func fieldsRoundTripIncludingNegativeInt32AndFixedWidths() throws {
        var w = GalaxyProto.Writer()
        w.int(1, -5)
        w.fixed64(2, 0x0102_0304_0506_0708)
        w.float(3, 1.5)
        w.string(4, "a")
        w.string(4, "b")
        let f = try GalaxyFields(w.bytes)
        #expect(f.int32(1) == -5)
        #expect(f.fixed64(2) == 0x0102_0304_0506_0708)
        #expect(f.float(3) == 1.5)
        #expect(f.strings(4) == ["a", "b"])
        #expect(f.string(4) == "b")
    }

    // MARK: the service

    @Test("AUTH_INFO for the build's client mints once and replies with the token")
    func authInfoForTheBuildsClientMintsOnceAndRepliesWithTheToken() async throws {
        let tokens = Tokens(), http = HTTP(), lines = Lines()
        http.replies["GET /users/\(Self.userID)"] = (200, #"{"id":"\#(Self.userID)","username":"Player"}"#)
        let s = service(tokens, http, lines)
        let out = await s.handle(authRequest())
        #expect(out.count == 2)
        #expect(out[0].type == 58, "the overlay state first")
        #expect(try GalaxyFields(out[0].payload).uint(1) == 0, "not supported")
        #expect(out[0].rseq == nil)
        #expect(out[1].type == 4)
        #expect(out[1].rseq == 1)
        #expect(out[1].status == nil)
        let reply = try GalaxyFields(out[1].payload)
        #expect(reply.string(1) == Self.refreshToken)
        #expect(reply.fixed64(3) == 2 << 56 | Self.userID)
        #expect(reply.string(4) == "Player")
        #expect(http.calls.first?.bearer == nil, "the user name is public: no token sent")
        _ = await s.handle(authRequest(oseq: 2))
        #expect(tokens.minted == 1, "one token per play")
        let minted = await s.minted
        #expect(minted)
        #expect(!lines.text.contains(Self.refreshToken))
        #expect(!lines.text.contains(Self.secret))
        #expect(lines.text.contains("AUTH_INFO"))
    }

    @Test("AUTH_INFO for another client or GOG's own is refused without minting")
    func authInfoForAnotherClientOrGOGsOwnIsRefusedWithoutMinting() async throws {
        let tokens = Tokens()
        let s = service(tokens)
        for f in [authRequest(id: "999"), authRequest(secret: String(repeating: "cd", count: 32)), authRequest(id: BCDGOGAuth.clientID)] {
            let out = await s.handle(f)
            #expect(out.map(\.status) == [403])
            #expect(!out[0].payload.contains(Array(Self.refreshToken.utf8)[0]))
        }
        #expect(tokens.minted == 0)
    }

    @Test("AUTH_INFO when GOG refuses or is signed out")
    func authInfoWhenGOGRefusesOrIsSignedOut() async throws {
        let tokens = Tokens()
        tokens.fail = .refused("GOG game token: HTTP 403")
        let out = await service(tokens).handle(authRequest())
        #expect(out.map(\.status) == [403])
        tokens.fail = .notLoggedOn
        let out2 = await service(tokens).handle(authRequest())
        #expect(out2.map(\.status) == [401])
        tokens.fail = .protocolChanged("offline")
        let out3 = await service(tokens).handle(authRequest())
        #expect(out3.map(\.status) == [503])
    }

    @Test("requests before the sign-in are refused")
    func requestsBeforeTheSignInAreRefused() async {
        var w = GalaxyProto.Writer()
        w.fixed64(1, 2 << 56 | Self.userID)
        let out = await service().handle(GalaxyFrame(sort: 1, type: 23, oseq: 5, payload: w.bytes))
        #expect(out.map(\.status) == [401])
        #expect(out.first?.type == 24)
    }

    @Test("achievements come from gameplay.gog.com with the game's access token")
    func achievementsComeFromGameplayWithTheGameAccessToken() async throws {
        let http = HTTP()
        http.replies["GET /clients/\(Self.client.clientID)/users/\(Self.userID)/achievements"] = (200, #"""
        {"total_count":2,"limit":1000,"page_token":"","achievements_mode":"all_visible","items":[
         {"achievement_id":"58123","achievement_key":"FIRST","name":"First","description":"d","visible":true,
          "image_url_locked":"https://l","image_url_unlocked":"https://u","date_unlocked":null,"rarity":12.5,
          "rarity_level_description":"Rare","rarity_level_slug":"rare"},
         {"achievement_id":"58124","achievement_key":"SECOND","name":"Second","description":"","visible":false,
          "image_url_locked":"","image_url_unlocked":"","date_unlocked":"2026-10-07T12:00:00+0000","rarity":1}]}
        """#)
        let s = service(Tokens(), http)
        _ = await s.handle(authRequest())
        var w = GalaxyProto.Writer()
        w.fixed64(1, 2 << 56 | Self.userID)
        let out = await s.handle(GalaxyFrame(sort: 1, type: 23, oseq: 6, payload: w.bytes))
        #expect(out.count == 1)
        #expect(out[0].type == 24)
        #expect(out[0].status == nil)
        let call = try #require(http.calls.last)
        #expect(call.method == "GET")
        #expect(call.bearer == Self.accessToken, "the game's access token, never the host's")
        let f = try GalaxyFields(out[0].payload)
        let items = try f.fields.filter { $0.0 == 1 }.map { (_, v) -> GalaxyFields in
            guard case let .bytes(b) = v else { throw GalaxyProto.Malformed() }
            return try GalaxyFields(b)
        }
        #expect(items.count == 2)
        #expect(items[0].fixed64(1) == 58123)
        #expect(items[0].string(2) == "FIRST")
        #expect(items[0].fixed32(8) == nil, "locked: no unlock time")
        #expect(items[1].fixed32(8) == 1_791_374_400)
        #expect(items[1].bool(7) == false)
        #expect(f.string(3) == "all_visible")
    }

    @Test("statistics, unlocks and time played call GOG as its client does")
    func statsUnlocksAndTimePlayedCallGOGAsItsClientDoes() async throws {
        let http = HTTP()
        let base = "/clients/\(Self.client.clientID)/users/\(Self.userID)"
        http.replies["GET \(base)/stats"] = (200, #"{"total_count":1,"items":[{"stat_id":"7","stat_key":"KILLS","type":"int","value":3,"min_value":0,"max_value":100,"increment_only":true,"window":null}]}"#)
        http.replies["GET \(base)/sessions"] = (200, #"{"time_sum":3600}"#)
        let s = service(Tokens(), http)
        _ = await s.handle(authRequest())
        let stats = await s.handle(GalaxyFrame(sort: 1, type: 15, oseq: 7))
        let stat = try GalaxyFields(try #require(try GalaxyFields(stats[0].payload).data(1)))
        #expect(stat.fixed64(1) == 7)
        #expect(stat.uint(3) == 1, "int")
        #expect(stat.int32(5) == 3)
        #expect(stat.int32(12) == 100)
        #expect(stat.bool(15) == true)

        var u = GalaxyProto.Writer()
        u.fixed64(1, 7)
        u.uint(2, 1)
        u.int(4, 4)
        let upd = await s.handle(GalaxyFrame(sort: 1, type: 17, oseq: 8, payload: u.bytes))
        #expect(upd.map(\.type) == [18])
        #expect(http.calls.last?.url.path == "\(base)/stats/7")
        #expect((http.calls.last?.json?["value"] as? Int) == 4)

        var a = GalaxyProto.Writer()
        a.fixed64(1, 58123)
        a.fixed32(2, 1_791_374_400)
        let unlock = await s.handle(GalaxyFrame(sort: 1, type: 25, oseq: 9, payload: a.bytes))
        #expect(unlock.map(\.type) == [26])
        #expect(unlock[0].status == nil)
        #expect(http.calls.last?.method == "POST")
        #expect(http.calls.last?.url.path == "\(base)/achievements/58123")
        #expect((http.calls.last?.json?["date_unlocked"] as? String) == "2026-10-07T12:00:00+00:00")

        var t = GalaxyProto.Writer()
        t.uint(1, Self.userID)
        let time = await s.handle(GalaxyFrame(sort: 1, type: 43, oseq: 10, payload: t.bytes))
        #expect(try GalaxyFields(time[0].payload).uint(1) == 3600)
        let summary = await s.summary
        #expect(summary.contains("UNLOCK_USER_ACHIEVEMENT 1"), "\(summary)")
    }

    @Test("leaderboards, and a score that does not improve")
    func leaderboardsAndAScoreThatDoesNotImprove() async throws {
        let http = HTTP()
        let c = "/clients/\(Self.client.clientID)"
        http.replies["GET \(c)/leaderboards"] = (200, #"{"items":[{"id":"11","key":"TIME","name":"Best time","sort_method":"asc","display_type":"milliseconds"}]}"#)
        http.replies["GET \(c)/leaderboards/11/entries"] = (200, #"{"items":[{"user_id":"\#(Self.userID)","rank":1,"score":900,"details":"AQI"}],"leaderboard_entry_total_count":5}"#)
        http.replies["POST \(c)/users/\(Self.userID)/leaderboards/11"] = (409, "{}")
        let s = service(Tokens(), http)
        _ = await s.handle(authRequest())
        let boards = await s.handle(GalaxyFrame(sort: 1, type: 31, oseq: 2))
        let b = try GalaxyFields(try #require(try GalaxyFields(boards[0].payload).data(1)))
        #expect(b.fixed64(1) == 11)
        #expect(b.uint(4) == 1)
        #expect(b.uint(5) == 3)
        var g = GalaxyProto.Writer()
        g.fixed64(1, 11)
        g.uint(2, 0)
        g.uint(3, 10)
        let entries = await s.handle(GalaxyFrame(sort: 1, type: 33, oseq: 3, payload: g.bytes))
        #expect(entries[0].type == 36)
        #expect(http.calls.last?.url.query == "range_start=0&range_end=10")
        let ef = try GalaxyFields(entries[0].payload)
        let e = try GalaxyFields(try #require(ef.data(1)))
        #expect(e.fixed64(3) == 2 << 56 | Self.userID)
        #expect(e.data(4) == [1, 2])
        #expect(ef.uint(2) == 5)
        var sc = GalaxyProto.Writer()
        sc.fixed64(1, 11)
        sc.int(2, 800)
        sc.bool(3, false)
        let set = await s.handle(GalaxyFrame(sort: 1, type: 37, oseq: 4, payload: sc.bytes))
        #expect(set.map(\.status) == [409])
    }

    @Test("an expiring access token is refreshed at the game's client")
    func anExpiringAccessTokenIsRefreshedAtTheGamesClient() async throws {
        let tokens = Tokens(), http = HTTP()
        tokens.expiresIn = 60
        let s = service(tokens, http)
        _ = await s.handle(authRequest())
        _ = await s.handle(GalaxyFrame(sort: 1, type: 15, oseq: 2))
        #expect(tokens.refreshed == 1)
        #expect(http.calls.last?.bearer == "refreshed-access")
    }

    @Test("unknown messages get NOT_IMPLEMENTED and notifications nothing")
    func unknownMessagesGetNotImplementedAndNotificationsNothing() async {
        let s = service()
        let out = await s.handle(GalaxyFrame(sort: 1, type: 21, oseq: 3))
        #expect(out.map(\.status) == [401], "global stats need the sign-in first")
        let other = await s.handle(GalaxyFrame(sort: 1, type: 99, oseq: 4))
        #expect(other.map(\.status) == [501])
        let note = await s.handle(GalaxyFrame(sort: 1, type: 99))
        #expect(note.isEmpty)
        let overlay = await s.handle(GalaxyFrame(sort: 3, type: 1, oseq: 5))
        #expect(overlay.map(\.status) == [501])
        var t = GalaxyProto.Writer()
        t.string(1, "topic")
        let sub = await s.handle(GalaxyFrame(sort: 2, type: 3, oseq: 6, payload: t.bytes))
        #expect(sub.map(\.type) == [4])
        #expect((try? GalaxyFields(sub[0].payload).string(1)) == "topic")
        let lib = await s.handle(GalaxyFrame(sort: 1, type: 1, oseq: 7))
        #expect((try? GalaxyFields(lib[0].payload).uint(2)) == 2, "no peer library: UPDATE_FAILED")
    }

    @Test("the game token grant and the tokens stay out of logs")
    func theGameTokenGrantAndTheTokensStayOutOfLogs() {
        let lines = [
            "GET https://auth.gog.com/token?client_id=1&client_secret=\(Self.secret)&grant_type=refresh_token&refresh_token=\(Self.refreshToken)",
            #"{"access_token":"\#(Self.accessToken)","refresh_token":"\#(Self.refreshToken)"}"#,
            "client_secret=\(Self.secret) refresh_token=\(Self.refreshToken)",
        ]
        for l in lines {
            let s = BCDContentLog.redact(l)
            #expect(!s.contains(Self.refreshToken), "\(s)")
            #expect(!s.contains(Self.secret), "\(s)")
            #expect(!s.contains(Self.accessToken), "\(s)")
        }
    }

    // MARK: the socket

    struct SocketFailure: Error { let text: String }

    /// Runs `body`, which waits on a socket, on a thread of its own: the service answers on the threads the tests share.
    func onItsOwnThread<T: Sendable>(_ body: @escaping @Sendable () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { done in
            Thread.detachNewThread { done.resume(with: Result { try body() }) }
        }
    }

    static func dial(_ port: UInt16) throws -> Int32 {
        #if canImport(Glibc)
        let fd = socket(AF_INET, Int32(SOCK_STREAM.rawValue), 0)
        #else
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        #endif
        var addr = sockaddr_in()
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = port.bigEndian
        addr.sin_addr.s_addr = UInt32(0x7F00_0001).bigEndian
        let rc = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        guard rc == 0 else { throw SocketFailure(text: "connect errno \(errno)") }
        var tv = timeval(tv_sec: 30, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        return fd
    }

    func listener(_ s: GalaxyService) throws -> (GalaxyListener, UInt16) {
        for _ in 0..<20 {
            let port = UInt16.random(in: 40000...60000)
            let l = GalaxyListener(service: s, log: .silent, port: port)
            do {
                try l.start()
                return (l, port)
            } catch {}
        }
        throw SocketFailure(text: "no free port")
    }

    @Test("the socket answers a frame split across writes, and a port in use is reported")
    func theSocketAnswersAFrameSplitAcrossWritesAndAPortInUseIsReported() async throws {
        let (l, port) = try listener(service())
        defer { l.stop() }
        #expect {
            try GalaxyListener(service: service(), log: .silent, port: port).start()
        } throws: { "\($0)" == "127.0.0.1 port in use" }
        let bytes = authRequest(oseq: 9).encoded
        let frames = try await onItsOwnThread {
            let fd = try Self.dial(port)
            defer { close(fd) }
            _ = bytes.prefix(3).withUnsafeBytes { send(fd, $0.baseAddress, $0.count, 0) }
            usleep(50_000)
            _ = bytes.dropFirst(3).withUnsafeBytes { send(fd, $0.baseAddress, $0.count, 0) }
            var got: [UInt8] = []
            var frames: [GalaxyFrame] = []
            var chunk = [UInt8](repeating: 0, count: 4096)
            while frames.count < 2 {
                let n = chunk.withUnsafeMutableBytes { recv(fd, $0.baseAddress, $0.count, 0) }
                guard n > 0 else { break }
                got += chunk[0..<n]
                while let (f, used) = try GalaxyFrame.parse(got) {
                    frames.append(f)
                    got.removeFirst(used)
                }
            }
            return frames
        }
        #expect(frames.map(\.type) == [58, 4])
        #expect(frames.last?.rseq == 9)
    }

    @Test("an oversized frame ends the connection")
    func anOversizedFrameEndsTheConnection() async throws {
        let (l, port) = try listener(service())
        defer { l.stop() }
        var h = GalaxyProto.Writer()
        h.uint(1, 1)
        h.uint(2, 3)
        h.uint(3, UInt64(GalaxyFrame.maxPayload + 1))
        let bytes = [0, UInt8(h.bytes.count)] + h.bytes
        let n = try await onItsOwnThread {
            let fd = try Self.dial(port)
            defer { close(fd) }
            _ = bytes.withUnsafeBytes { send(fd, $0.baseAddress, $0.count, 0) }
            var b = [UInt8](repeating: 0, count: 16)
            return b.withUnsafeMutableBytes { recv(fd, $0.baseAddress, $0.count, 0) }
        }
        #expect(n == 0, "closed by the service")
    }
}
