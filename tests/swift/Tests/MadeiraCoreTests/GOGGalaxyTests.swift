// SPDX-License-Identifier: GPL-3.0-only
// Copyright 2026 thebcd69 (BCD)
// BCD Material: additional terms under GPL-3.0 section 7 apply; see LICENSE-BCD.md.

// BCD's own parts of the GOG Galaxy features (app/Madeira/BCDGOG/Galaxy/BCDGOGGalaxyCore.swift): the game's identity, the kept file, the
// build manifest's link, the token grant against a canned GOG, the log's lines; and the dates and paths of GalaxyService.swift. Playport's
// tests of the service are in GalaxyTests.swift. Synthetic data only; GOG is never contacted.
import Foundation
import Testing
@testable import MadeiraCore

private let secret = String(repeating: "ab", count: 32)
private let client = GOGGalaxyClient(clientID: "51234567890123456", clientSecret: GalaxySecret(secret))
private let hostToken = "host-refresh-" + String(repeating: "9", count: 40)
private let gameRefresh = "game-refresh-" + String(repeating: "7", count: 40)
private let gameAccess = "game-access-" + String(repeating: "5", count: 40)
private let user = "48123456789012345"
private let grant = #"{"access_token":"\#(gameAccess)","refresh_token":"\#(gameRefresh)","expires_in":3600,"user_id":"\#(user)"}"#

@Suite("GOG Galaxy: the game's identity")
struct GOGGalaxyClientTests {
    @Test("a secret never prints its value")
    func printing() {
        #expect("\(GalaxySecret("s3cret"))" == "<redacted>")
        #expect(String(reflecting: GalaxySecret("s3cret")) == "<redacted>")
        #expect(!"\(client)".contains(secret))
    }

    @Test("a decimal ID and a hex secret")
    func valid() {
        #expect(GOGGalaxyClient(id: "51234567890123456", secret: secret) == client)
    }

    @Test("anything else is no client", arguments: [
        (nil, secret), ("51234567890123456", nil), ("", secret), ("12ab", secret), ("51234567890123456", "zz" + secret.dropFirst(2)),
        ("51234567890123456", "abcd"), (String(repeating: "1", count: 25), secret),
    ] as [(String?, String?)])
    func invalid(id: String?, secret: String?) {
        #expect(GOGGalaxyClient(id: id, secret: secret) == nil)
    }

    @Test("kept under the build manifest's field names, and read back")
    func coded() throws {
        let coded = try JSONEncoder().encode(client)
        #expect(try JSONSerialization.jsonObject(with: coded) as? [String: String] == ["clientId": "51234567890123456", "clientSecret": secret])
        #expect(try JSONDecoder().decode(GOGGalaxyClient.self, from: coded) == client)
    }

    @Test("read from a build manifest, an ID written as a number too; none in a manifest without one")
    func manifest() {
        #expect(BCDGOGGalaxyClients.client(inManifest: ["clientId": "51234567890123456", "clientSecret": secret, "version": 2]) == client)
        #expect(BCDGOGGalaxyClients.client(inManifest: ["clientId": NSNumber(value: 51234567890123456 as Int64), "clientSecret": secret]) == client)
        #expect(BCDGOGGalaxyClients.client(inManifest: ["clientId": "51234567890123456"]) == nil)
        #expect(BCDGOGGalaxyClients.client(inManifest: [:]) == nil)
    }
}

@Suite("GOG Galaxy: the kept file")
struct GOGGalaxyKeptTests {
    private let base: TemporaryFolder

    init() throws { base = try TemporaryFolder() }

    private func known(_ product: String = "1207658924", build: String) -> BCDGOGGalaxyClients.Known {
        BCDGOGGalaxyClients.known(productID: product, buildID: build, base: base.url)
    }

    @Test("one file per product, for one build; another build, another product or an ID that is not GOG's is not read yet")
    func kept() throws {
        #expect(known(build: "100") == .unknown)
        try BCDGOGGalaxyClients.keep(client, productID: "1207658924", buildID: "100", base: base.url)
        #expect(BCDGOGGalaxyClients.keptURL("1207658924", base: base.url).path.hasSuffix("/galaxy/1207658924.json"))
        #expect(known(build: "100") == .client(client))
        #expect(known(build: "101") == .unknown)
        #expect(known("1207658925", build: "100") == .unknown)
        #expect(known("../1207658924", build: "100") == .unknown)
    }

    @Test("a build that names no client is remembered too; a damaged file is not read yet")
    func noneAndDamaged() throws {
        try BCDGOGGalaxyClients.keep(nil, productID: "1207658924", buildID: "101", base: base.url)
        #expect(known(build: "101") == .none)
        try Data("{".utf8).write(to: BCDGOGGalaxyClients.keptURL("1207658924", base: base.url))
        #expect(known(build: "101") == .unknown)
    }
}

@Suite("GOG Galaxy: the installed build's manifest in GOG's builds list")
struct GOGGalaxyManifestLinkTests {
    private static let path = "content-system/v2/meta/01/23/0123456789abcdef0123456789abcdef"

    private static func item(_ id: String, generation: Int = 2, branch: Any = NSNull(), link: String) -> [String: Any] {
        ["build_id": id, "generation": generation, "branch": branch, "link": link]
    }

    private let builds: [String: Any] = ["items": [
        item("300", branch: "beta", link: "https://cdn.gog.com/content-system/v2/meta/aa/aa/a"),
        item("200", link: "https://cdn.gog.com/\(path)"),
        item("150", generation: 1, link: "https://cdn.gog.com/content-system/v1/manifests/x"),
        item("100", link: "https://gog-cdn-fastly.gog.com/\(path)"),
        item("90", link: "https://example.com/\(path)"),
        item("80", link: "http://cdn.gog.com/\(path)"),
    ]]

    @Test("that build's own manifest")
    func exact() throws {
        let exact = try #require(BCDGOGGalaxyClients.manifestLink(inBuilds: builds, buildID: "100"))
        #expect(exact.exact)
        #expect(exact.link.absoluteString == "https://gog-cdn-fastly.gog.com/\(Self.path)")
    }

    @Test("a build no longer listed: the newest public generation-2 build (not a branch's)")
    func newest() throws {
        let newest = try #require(BCDGOGGalaxyClients.manifestLink(inBuilds: builds, buildID: "7"))
        #expect(!newest.exact)
        #expect(newest.link.absoluteString == "https://cdn.gog.com/\(Self.path)")
    }

    @Test("a link of that exact form on another host is read from cdn.gog.com, as an install does")
    func otherHost() {
        let moved = BCDGOGGalaxyClients.manifestLink(inBuilds: ["items": [Self.item("90", link: "https://example.com/\(Self.path)")]], buildID: "90")
        #expect(moved?.link.absoluteString == "https://cdn.gog.com/\(Self.path)")
    }

    @Test("a link that is not GOG's is not followed; no builds, no link")
    func none() {
        let foreign = ["items": [Self.item("80", link: "http://cdn.gog.com/x"), Self.item("70", link: "https://example.com/other")]]
        #expect(BCDGOGGalaxyClients.manifestLink(inBuilds: foreign, buildID: "80") == nil)
        #expect(BCDGOGGalaxyClients.manifestLink(inBuilds: [:], buildID: "100") == nil)
        #expect(BCDGOGGalaxyClients.manifestLink(inBuilds: ["items": []], buildID: "100") == nil)
    }
}

private final class CannedGOG: @unchecked Sendable {
    var requests: [URLRequest] = []
    var reply: Result<Data, Error>
    init(_ reply: Result<Data, Error> = .success(Data(grant.utf8))) { self.reply = reply }
    func fetch(_ request: URLRequest) async throws -> Data {
        requests.append(request)
        return try reply.get()
    }
    func query(_ index: Int) -> [String: String] {
        let items = URLComponents(url: requests[index].url!, resolvingAgainstBaseURL: false)?.queryItems ?? []
        return Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value ?? "") })
    }
}

@Suite("GOG Galaxy: the game's token")
struct GOGGalaxyTokenTests {
    private let gog = CannedGOG()
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func tokens(host: String? = hostToken) -> BCDGOGGalaxyTokens {
        var tokens = BCDGOGGalaxyTokens(hostRefreshToken: { host }, fetch: { try await gog.fetch($0) })
        tokens.now = { now }
        return tokens
    }

    @Test("the refresh-token grant at the game's own client, with BCD's refresh token and no new session")
    func mint() async throws {
        let minted = try await tokens().gameToken(for: client)
        #expect(minted.accessToken.value == gameAccess)
        #expect(minted.refreshToken.value == gameRefresh)
        #expect(minted.userID == user)
        #expect(minted.expiresAt == now.addingTimeInterval(3600))
        let url = try #require(gog.requests.first?.url)
        #expect(url.absoluteString.hasPrefix("https://auth.gog.com/token?"))
        #expect(gog.query(0) == ["client_id": "51234567890123456", "client_secret": secret, "grant_type": "refresh_token", "refresh_token": hostToken,
                                 "without_new_session": "1"])
    }

    @Test("a refresh uses the game's own token; a numeric user ID and a missing lifetime are read")
    func refresh() async throws {
        gog.reply = .success(Data(#"{"access_token":"a2","refresh_token":"r2","user_id":48123456789012345}"#.utf8))
        let renewed = try await tokens().refreshGameToken(GalaxySecret(gameRefresh), for: client)
        #expect(gog.query(0)["refresh_token"] == gameRefresh)
        #expect(renewed.accessToken.value == "a2")
        #expect(renewed.userID == user)
        #expect(renewed.expiresAt == now.addingTimeInterval(3600))
    }

    @Test("GOG refusing the game's token", arguments: [400, 401, 403])
    func refused(status: Int) async {
        gog.reply = .failure(BCDContentError.http(status))
        await #expect(throws: GalaxyError.refused("GOG game token: HTTP \(status)")) { try await tokens().gameToken(for: client) }
    }

    @Test("another failure stays what it was (the service answers 'unavailable')")
    func otherFailure() async {
        gog.reply = .failure(BCDContentError.http(500))
        await #expect { try await tokens().gameToken(for: client) } throws: { !($0 is GalaxyError) }
    }

    @Test("an unexpected reply names no part of the reply", arguments: [
        #"{}"#, #"{"access_token":"a","refresh_token":"r"}"#, #"{"access_token":"a","refresh_token":"r","user_id":"not-a-number"}"#,
        #"{"access_token":"","refresh_token":"r","user_id":"1"}"#, "not json",
    ])
    func unexpected(body: String) async {
        gog.reply = .success(Data(body.utf8))
        await #expect(throws: GalaxyError.protocolChanged("GOG game token: unexpected reply")) { try await tokens().gameToken(for: client) }
    }

    @Test("signed out of GOG: no request is made")
    func signedOut() async {
        await #expect(throws: GalaxyError.notLoggedOn) { try await tokens(host: nil).gameToken(for: client) }
        #expect(gog.requests.isEmpty)
    }
}

@Suite("GOG Galaxy: the log of a play")
struct GOGGalaxyLogTests {
    private final class Lines: @unchecked Sendable {
        private let lock = NSLock()
        private var all: [String] = []
        /// With the redaction the app's log applies to every line.
        var log: GalaxyLog { GalaxyLog { line in self.lock.withLock { self.all.append(BCDContentLog.redact(line)) } } }
        var text: String { lock.withLock { all.joined(separator: "\n") } }
    }

    /// GOG's servers, absent: every request is answered 404.
    private struct NoGOG: GalaxyHTTP {
        func send(_ method: String, _ url: URL, bearer: GalaxySecret?, json: [UInt8]?, language: String?) async throws -> (status: Int, body: [UInt8]) { (404, []) }
    }

    /// GOG's servers, unreachable: every request fails as URLSession fails, with the URL in the error.
    private struct OfflineGOG: GalaxyHTTP {
        func send(_ method: String, _ url: URL, bearer: GalaxySecret?, json: [UInt8]?, language: String?) async throws -> (status: Int, body: [UInt8]) {
            throw URLError(.notConnectedToInternet, userInfo: [NSURLErrorFailingURLErrorKey: url, NSURLErrorFailingURLStringErrorKey: url.absoluteString])
        }
    }

    private let lines = Lines()

    private func service(_ http: GalaxyHTTP) -> GalaxyService {
        let gog = CannedGOG()
        return GalaxyService(client: client, tokens: BCDGOGGalaxyTokens(hostRefreshToken: { hostToken }, fetch: { try await gog.fetch($0) }), http: http, log: lines.log)
    }

    private var signIn: GalaxyFrame {
        var auth = GalaxyProto.Writer()
        auth.string(1, client.clientID)
        auth.string(2, secret)
        return GalaxyFrame(sort: 1, type: 3, oseq: 1, payload: auth.bytes)
    }

    private func request(_ type: GalaxyMessage) -> GalaxyFrame { GalaxyFrame(sort: 1, type: type.rawValue, oseq: 2, payload: []) }

    @Test("the lines carry BCD's tag")
    func tag() {
        lines.log.info("galaxy", "the Galaxy service listens")
        lines.log.warn("galaxy", "AUTH_INFO refused")
        #expect(lines.text == "[gog-galaxy] the Galaxy service listens\n[gog-galaxy] warning: AUTH_INFO refused")
    }

    @Test("a sign-in gives the game its own refresh token and the account's ID; the log names the request and holds no token, secret or user ID")
    func signedIn() async throws {
        let replies = await service(NoGOG()).handle(signIn)
        try #require(replies.count == 2)
        #expect(replies[1].type == 4)
        #expect(replies[1].status == nil)
        let fields = try GalaxyFields(replies[1].payload)
        #expect(fields.string(1) == gameRefresh)
        #expect(fields.fixed64(3) == (2 << 56 | 48123456789012345))
        #expect(lines.text.contains("AUTH_INFO"))
        for hidden in [secret, hostToken, gameRefresh, gameAccess, user] { #expect(!lines.text.contains(hidden)) }
    }

    @Test("GOG's 404 reaches the game; the line names the request's path with the user masked")
    func notFound() async {
        let service = service(NoGOG())
        _ = await service.handle(signIn)
        #expect(await service.handle(request(.getUserStatsRequest)).last?.status == GalaxyFrame.Status.notFound.rawValue)
        #expect(await service.handle(request(.getUserAchievementsRequest)).last?.status == GalaxyFrame.Status.notFound.rawValue)
        #expect(lines.text.contains("/users/<user>/stats: HTTP 404"))
        #expect(lines.text.contains("/users/<user>/achievements: HTTP 404"))
        #expect(!lines.text.contains(user))
    }

    @Test("an unreachable GOG is unavailable to the game; the line names the error's code, not the URL the error holds")
    func offline() async {
        let error = URLError(.notConnectedToInternet, userInfo: [NSURLErrorFailingURLStringErrorKey: "https://gameplay.gog.com/users/\(user)"])
        #expect("\(error)".contains(user), "what the log must not print")
        let service = service(OfflineGOG())
        #expect(await service.handle(signIn).count == 2)
        #expect(await service.handle(request(.getUserAchievementsRequest)).last?.status == GalaxyFrame.Status.unavailable.rawValue)
        #expect(lines.text.contains("GET_USER_ACHIEVEMENTS: network error \(URLError.Code.notConnectedToInternet.rawValue)"))
        #expect(!lines.text.contains(user))
        #expect(!lines.text.contains("gameplay.gog.com"))
    }

    @Test("only the user segment of a path is masked", arguments: [
        ("/clients/5012/users/\(user)/stats/77", "/clients/5012/users/<user>/stats/77"), ("/users/\(user)", "/users/<user>"),
        ("/clients/5012/users", "/clients/5012/users"),
    ])
    func path(path: String, logged: String) {
        #expect(GalaxyService.logPath(path) == logged)
    }
}

@Suite("GOG Galaxy: GOG's dates, read and written from numbers")
struct GOGGalaxyDateTests {
    @Test("GOG's own shape, other zones, a fraction, a year's end and a leap day", arguments: [
        ("2026-10-07T12:00:00+0000", 1791374400), ("2026-10-07T12:00:00+00:00", 1791374400), ("2026-10-07T12:00:00Z", 1791374400),
        ("2026-10-07T14:30:00+02:30", 1791374400), ("2026-10-07T07:00:00-0500", 1791374400), ("2026-10-07T12:00:00.250+00:00", 1791374400.25),
        ("1999-12-31T23:59:59Z", 946684799), ("2024-02-29T00:00:00Z", 1709164800),
    ] as [(String, TimeInterval)])
    func parse(text: String, seconds: TimeInterval) {
        #expect(GalaxyService.parseDate(text)?.timeIntervalSince1970 == seconds)
    }

    @Test("not a date", arguments: [
        "", "2026-10-07", "2026-10-07 12:00:00+0000", "2026-13-07T12:00:00Z", "2026-10-07T24:00:00Z", "2026-10-07T12:00:00", "2026-10-07T12:00:00+00",
        "2026-10-07T12:00:00Zx", "2026-10-07T12:00:00.Z", "20a6-10-07T12:00:00Z", "2026-10-07T12:00:00+0000 ",
    ])
    func notADate(text: String) {
        #expect(GalaxyService.parseDate(text) == nil)
    }

    @Test("written as GOG takes it, in UTC", arguments: [
        (1791374400, "2026-10-07T12:00:00+00:00"), (946684799.9, "1999-12-31T23:59:59+00:00"), (1709164800, "2024-02-29T00:00:00+00:00"),
        (-2, "1969-12-31T23:59:58+00:00"),
    ] as [(TimeInterval, String)])
    func write(seconds: TimeInterval, text: String) {
        #expect(GalaxyService.rfc3339(Date(timeIntervalSince1970: seconds)) == text)
    }

    @Test("days and calendar dates convert both ways, over 4,000 years")
    func days() {
        let wrong = stride(from: -800_000, through: 800_000, by: 37).first { day in
            let c = GalaxyService.civilFromDays(day)
            return GalaxyService.daysFromCivil(c.year, c.month, c.day) != day || !(1...12).contains(c.month) || !(1...31).contains(c.day)
        }
        #expect(wrong == nil)
    }
}
