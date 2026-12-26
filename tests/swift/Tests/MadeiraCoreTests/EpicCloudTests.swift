// SPDX-License-Identifier: GPL-3.0-only
// Copyright 2026 thebcd69 (BCD)
// BCD Material: additional terms under GPL-3.0 section 7 apply; see LICENSE-BCD.md.

// Epic's cloud saves in BCD (app/Madeira/BCDEpic/BCDEpicCloudCore.swift): the save service over BCD's session, the save rule from the
// catalog, what is remembered, what a page shows, and a whole sync against an in-memory service. The formats' tests are in
// EpicCloudSavesTests.swift. Synthetic data only; Epic is never contacted.
import Foundation
import Testing
@testable import MadeiraCore

private let account = "0123456789abcdef0123456789abcdef"

@Suite("Epic cloud: the service's address")
struct EpicCloudAddressTests {
    @Test("the game's folder of the account, on a host of Epic's (the token may go there)")
    func address() throws {
        let url = try #require(BCDEpicCloudHTTP.savesyncURL(account: account, app: "TestApp"))
        #expect(url.absoluteString == "https://datastorage-public-service-liveegs.live.use1a.on.epicgames.com/api/v1/access/egstore/savesync/\(account)/TestApp/")
        #expect(BCDEpicAPI.trusted(url))
    }

    @Test("an app name or an account that is not one makes no address", arguments: [(account, "../x"), ("a/b", "TestApp"), (account, "a b")])
    func none(account: String, app: String) {
        #expect(BCDEpicCloudHTTP.savesyncURL(account: account, app: app) == nil)
    }
}

@Suite("Epic cloud: the requests over BCD's session")
struct EpicCloudHTTPTests {
    private final class Recorder: BCDEpicTransport, @unchecked Sendable {
        struct Call { var method: String; var url: String; var auth: String?; var agent: String?; var body: Data? }
        private let lock = NSLock()
        private var recorded: [Call] = []
        private var answers: [(Int, Data)] = []
        var calls: [Call] { lock.withLock { recorded } }
        func answer(_ answers: (Int, Data)...) { lock.withLock { self.answers = answers } }
        func send(_ request: URLRequest) async throws -> (status: Int, body: Data) {
            lock.withLock {
                recorded.append(Call(method: request.httpMethod ?? "GET", url: request.url!.absoluteString, auth: request.value(forHTTPHeaderField: "Authorization"),
                                     agent: request.value(forHTTPHeaderField: "User-Agent"), body: request.httpBody))
                let answer = answers.isEmpty ? (200, Data()) : answers.removeFirst()
                return (status: answer.0, body: answer.1)
            }
        }
    }

    private let recorder = Recorder()
    private let http: BCDEpicCloudHTTP

    init() throws {
        let secrets = BCDMemorySecrets()
        let tokens = BCDEpicTokens(accessToken: "ACCESS-TOKEN-SECRET", refreshToken: "REFRESH", accessExpires: Date().addingTimeInterval(3600), refreshExpires: nil,
                                   accountID: account, displayName: nil)
        try secrets.write(BCDEpicSession.itemName, try JSONEncoder().encode(tokens))
        let session = BCDEpicSession(secrets: secrets, transport: recorder)
        http = BCDEpicCloudHTTP(api: BCDEpicAPI(session: session, transport: recorder), accountID: account)
    }

    private func json(_ object: Any) throws -> Data { try JSONSerialization.data(withJSONObject: object) }
    private func object(read: String? = nil, write: String? = nil) -> EpicCloudObject { EpicCloudObject(path: "p", readLink: read, writeLink: write) }

    @Test("list: a GET with the token and the launcher's long user agent gives the folder's files with their links")
    func list() async throws {
        recorder.answer((200, try json(["files": ["\(account)/savesync/TestApp/manifests/2026.10.15-12.30.45.manifest": ["readLink": "https://signed.example/r1"],
                                                  "\(account)/savesync/TestApp/ChunksV4/00/c.chunk": ["readLink": "https://signed.example/r2"]]])))
        let listed = try await http.list(app: "TestApp")
        #expect(listed.count == 2)
        #expect(listed.contains { $0.path.hasSuffix("manifests/2026.10.15-12.30.45.manifest") && $0.readLink == "https://signed.example/r1" })
        let call = try #require(recorder.calls.first)
        #expect(call.method == "GET")
        #expect(call.auth == "bearer ACCESS-TOKEN-SECRET")
        #expect(call.agent == BCDEpicCloudHTTP.userAgent)
        #expect(call.url.contains("/savesync/\(account)/TestApp/"))
    }

    @Test("list: an answer that is not the service's is refused")
    func badList() async {
        recorder.answer((200, Data("[]".utf8)))
        await #expect(throws: EpicContentError.self) { try await http.list(app: "TestApp") }
    }

    @Test("write targets: a POST with the paths and the token")
    func writeTargets() async throws {
        recorder.answer((200, try json(["files": ["a": ["writeLink": "https://signed.example/w1"]]])))
        let targets = try await http.writeTargets(app: "TestApp", paths: ["a", "b"])
        #expect(targets.first?.writeLink == "https://signed.example/w1")
        let call = try #require(recorder.calls.first)
        #expect(call.method == "POST")
        #expect(call.auth != nil)
        let body = try JSONSerialization.jsonObject(with: try #require(call.body)) as? [String: Any]
        #expect(body?["files"] as? [String] == ["a", "b"])
    }

    @Test("a pre-signed link is fetched, and written with a PUT, without the token")
    func signedLinks() async throws {
        recorder.answer((200, Data("chunk-bytes".utf8)), (200, Data()))
        #expect(try await http.read(object(read: "https://signed.example/r")) == Data("chunk-bytes".utf8))
        try await http.write(object(write: "https://signed.example/w"), data: Data("up".utf8))
        let calls = recorder.calls
        try #require(calls.count == 2)
        #expect(calls.allSatisfy { $0.auth == nil && $0.agent == BCDEpicCloudHTTP.userAgent })
        #expect(calls[1].method == "PUT")
        #expect(calls[1].body == Data("up".utf8))
    }

    @Test("a refused upload is an error carrying the status")
    func refusedUpload() async {
        recorder.answer((403, Data()))
        await #expect { try await http.write(object(write: "https://signed.example/w"), data: Data()) } throws: { error in
            (error as? EpicContentError).map { "\($0)".contains("403") || $0.errorDescription?.contains("403") == true } ?? false
        }
    }

    @Test("no link, or one that is not https with a host and no user name: an error, and nothing is fetched", arguments: [
        nil, "http://signed.example/r", "https://user:pw@signed.example/r", "ftp://x/y", "https:///nohost", "not a url",
    ])
    func badLink(link: String?) async {
        await #expect(throws: (any Error).self) { try await http.read(object(read: link)) }
        #expect(recorder.calls.isEmpty)
    }
}

@Suite("Epic cloud: the save rule and the backup folder")
struct EpicCloudRulesTests {
    private let attributes: [String: Any] = ["CloudSaveFolder": ["type": "STRING", "value": "{AppData}/Game/Saved"], "CloudIncludeList": ["value": "*.sav, Profiles/"],
                                             "CloudExcludeList": ["value": "*.tmp"], "Other": ["value": "x"]]

    @Test("the folder, include and exclude lists from the entry's attributes, in either shape of the catalog's answer")
    func rule() {
        let rule = EpicSaveConfig(folder: "{AppData}/Game/Saved", include: ["*.sav", "Profiles/"], exclude: ["*.tmp"])
        #expect(BCDEpicCloudRules.saveConfig(fromBulk: ["cat1": ["id": "cat1", "title": "T", "customAttributes": attributes]], catalogItemId: "cat1") == rule)
        #expect(BCDEpicCloudRules.saveConfig(fromBulk: ["items": [["id": "cat1", "customAttributes": attributes]]], catalogItemId: "cat1") == rule)
    }

    @Test("a game without a save folder, or an entry that is not there: no cloud saves")
    func noRule() {
        #expect(BCDEpicCloudRules.saveConfig(fromBulk: ["cat1": ["id": "cat1", "customAttributes": ["FolderName": ["value": "x"]]]], catalogItemId: "cat1") == nil)
        #expect(BCDEpicCloudRules.saveConfig(fromBulk: ["cat1": ["id": "cat1", "title": "T", "customAttributes": attributes]], catalogItemId: "other") == nil)
        #expect(BCDEpicCloudRules.saveConfig(fromBulk: [:], catalogItemId: "cat1") == nil)
    }

    @Test("the backup folder: a safe title, the app, the time; the app name for a title of nothing usable")
    func backup() {
        let root = URL(fileURLWithPath: "/tmp/x")
        #expect(BCDEpicCloudRules.backupFolder(title: "A/B: C?", app: "App1", root: root, now: Date(timeIntervalSince1970: 0)).path == "/tmp/x/A-B- C- (App1)/1970.01.01-00.00.00")
        #expect(BCDEpicCloudRules.backupFolder(title: "...", app: "App1", root: root).deletingLastPathComponent().lastPathComponent == "App1")
    }
}

@Suite("Epic cloud: what is remembered")
struct EpicCloudStoreTests {
    private let work: TemporaryFolder
    private var store: URL { work.url.appendingPathComponent("cloud-sync.json") }

    init() throws { work = try TemporaryFolder() }

    @Test("it comes back, without a name that is not an app's; the file holds the account's hash, never the ID")
    func kept() throws {
        let record = BCDEpicCloudRecord(account: BCDEpicCatalog.accountKey(account), config: EpicSaveConfig(folder: "{AppData}/Game/Saved", include: ["*.sav"], exclude: ["*.tmp"]),
                                        noCloud: false, baseline: EpicSaveBaseline(device: ["a.sav": "aa"], cloud: ["a.sav": "aa"], snapshot: "2026.10.15-12.30.45"))
        BCDEpicCloudStore.save(["TestApp": record, "../evil": BCDEpicCloudRecord()], to: store)
        let text = try String(contentsOf: store, encoding: .utf8)
        #expect(!text.contains(account))
        #expect(text.contains(BCDEpicCatalog.accountKey(account)))
        #expect(BCDEpicCloudStore.load(store) == ["TestApp": record])
    }

    @Test("a damaged file is an empty list")
    func damaged() throws {
        try work.write("not json", to: "cloud-sync.json")
        #expect(BCDEpicCloudStore.load(store).isEmpty)
    }
}

@Suite("Epic cloud: the build version's date, from numbers")
struct EpicBuildTimeTests {
    @Test("both ways", arguments: [
        (0, "1970.01.01-00.00.00"), (1_800_000_000, "2027.01.15-08.00.00"), (951_782_400 + 86_399, "2000.02.29-23.59.59"), (-1, "1969.12.31-23.59.59"),
        (4_102_444_800, "2100.01.01-00.00.00"), (1_760_531_445, "2025.10.15-12.30.45"),
    ] as [(TimeInterval, String)])
    func bothWays(seconds: TimeInterval, text: String) {
        #expect(EpicBuildTime.format(Date(timeIntervalSince1970: seconds)) == text)
        #expect(EpicBuildTime.parse(text)?.timeIntervalSince1970 == seconds)
    }

    @Test("not a build version", arguments: [
        "2026.02.30-10.00.00", "2026.13.01-00.00.00", "2026.10.15 12.30.45", "2026.10.15-24.00.00", "26.10.15-12.30.45", "2026.10.15-12.30", "2026.1.5-12.30.45", "x", "",
        "2026.10.15-12.30.45-1",
    ])
    func bad(text: String) {
        #expect(EpicBuildTime.parse(text) == nil)
    }

    @Test("a snapshot's date goes through the same two functions")
    func snapshot() {
        #expect(EpicCloudSaves.date(ofBuildVersion: "2025.10.15-12.30.45") == Date(timeIntervalSince1970: 1_760_531_445))
        #expect(EpicSaveWriter.buildVersion(Date(timeIntervalSince1970: 1_760_531_445)) == "2025.10.15-12.30.45")
    }
}

@Suite("Epic cloud: the saves that differ, as a page shows them")
struct EpicCloudDifferenceTests {
    @Test("changed, only in the cloud, only here, each with what the two sides hold; the same one is not listed")
    func differences() throws {
        let url = URL(fileURLWithPath: "/tmp/x")
        let device = [EpicDeviceSave(path: "same.sav", size: 4, sha: "11", modified: Date(timeIntervalSince1970: 100), url: url),
                      EpicDeviceSave(path: "changed.sav", size: 5, sha: "22", modified: Date(timeIntervalSince1970: 200), url: url),
                      EpicDeviceSave(path: "device-only.sav", size: 6, sha: "33", modified: Date(timeIntervalSince1970: 300), url: url)]
        // The list reads only the snapshot's file maps, so its manifest holds nothing.
        let package = try EpicSaveWriter.package(files: [], appName: "A", accountID: "B", saveFolder: "{AppData}/x", date: Date(timeIntervalSince1970: 0))
        let manifest = try EpicManifest.parse(try #require(package.uploads.first { $0.path.hasPrefix("manifests/") }).data)
        let snapshot = EpicCloudSnapshot(buildVersion: "2026.10.15-12.30.45", manifest: manifest, prefix: "p",
                                         files: ["same.sav": "11", "changed.sav": "99", "cloud-only.sav": "44"], sizes: ["same.sav": 4, "changed.sav": 7, "cloud-only.sav": 8],
                                         date: Date(timeIntervalSince1970: 150))
        let differences = BCDEpicCloudState.differences(device: device, cloud: snapshot)
        try #require(differences.map(\.name) == ["changed.sav", "cloud-only.sav", "device-only.sav"])
        #expect(differences[0].cloudBytes == 7)
        #expect(differences[0].deviceBytes == 5)
        #expect(differences[1].deviceBytes == nil)
        #expect(differences[2].cloudBytes == 0)
    }

    @Test("nothing on either side: nothing differs")
    func nothing() {
        #expect(BCDEpicCloudState.differences(device: [], cloud: nil).isEmpty)
    }
}

@Suite("Epic cloud: a whole sync against an in-memory service")
struct EpicCloudSyncTests {
    private final class Cloud: EpicCloudTransport, @unchecked Sendable {
        var files: [String: Data] = [:]
        func list(app: String) async throws -> [EpicCloudObject] { files.keys.sorted().map { EpicCloudObject(path: "acct/savesync/\(app)/" + $0, readLink: "r:" + $0, writeLink: nil) } }
        func read(_ object: EpicCloudObject) async throws -> Data { files[String(object.readLink!.dropFirst(2))]! }
        func writeTargets(app: String, paths: [String]) async throws -> [EpicCloudObject] { paths.map { EpicCloudObject(path: $0, readLink: nil, writeLink: "w:" + $0) } }
        func write(_ object: EpicCloudObject, data: Data) async throws { files[String(object.writeLink!.dropFirst(2))] = data }
    }

    private let work: TemporaryFolder

    init() throws { work = try TemporaryFolder() }

    @Test("one device uploads what its rule includes, another downloads it, and both sides agree")
    func sync() async throws {
        let big = Data(repeating: 7, count: 1_500_000), cloud = Cloud()
        try work.write("slot one", to: "A/slot1.sav")
        try work.write(big, to: "A/Profiles/big.sav")
        try work.write("skip", to: "A/junk.tmp")
        let rule = EpicSaveConfig(folder: "{AppData}/G", include: [], exclude: ["*.tmp"])
        let scanned = try EpicSaveScan.scan(work.url.appendingPathComponent("A"), config: rule)
        #expect(scanned.map(\.path) == ["Profiles/big.sav", "slot1.sav"])
        let sent = try await EpicCloudSaves.upload(scanned, app: "TestApp", accountID: account, config: rule, transport: cloud, date: Date(timeIntervalSince1970: 1_800_000_000))
        #expect(sent.files == 2)
        #expect(cloud.files.keys.contains { $0.hasPrefix("manifests/") })
        #expect(cloud.files.keys.contains { $0.hasPrefix("ChunksV4/") })
        let latest = try #require(try await EpicCloudSaves.latest(app: "TestApp", transport: cloud))
        #expect(latest.snapshot.files.count == 2)
        #expect(latest.snapshot.buildVersion == sent.version)
        let other = work.url.appendingPathComponent("B")
        let got = try await EpicCloudSaves.download(latest.snapshot, all: latest.all, into: other, backup: work.url.appendingPathComponent("backup"), transport: cloud)
        #expect(got.files == 2)
        #expect(try String(contentsOf: other.appendingPathComponent("slot1.sav"), encoding: .utf8) == "slot one")
        let same = try Data(contentsOf: other.appendingPathComponent("Profiles/big.sav")) == big
        #expect(same)
        #expect(!exists(other.appendingPathComponent("junk.tmp")))
        #expect(EpicSavePlanner.decide(device: Dictionary(uniqueKeysWithValues: scanned.map { ($0.path, $0.sha) }), cloud: latest.snapshot.files, baseline: nil) == .inSync)
    }
}
