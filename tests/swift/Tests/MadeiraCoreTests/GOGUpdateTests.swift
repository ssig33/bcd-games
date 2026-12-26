// SPDX-License-Identifier: GPL-3.0-only
// Copyright 2026 thebcd69 (BCD)
// BCD Material: additional terms under GPL-3.0 section 7 apply; see LICENSE-BCD.md.

// GOG's DLC, updates and repair (app/Madeira/BCDGOG/BCDGOGUpdate.swift, BCDGOGContent.swift, BCDGOGInstall.swift): which files a build
// changes, which files on the disk are wrong, laying new files over a game, and whether there is an update. Synthetic data only; GOG is
// never contacted.
import CryptoKit
import Foundation
import Testing
@testable import MadeiraCore

private func md5(_ data: Data) -> String { Insecure.MD5.hash(data: data).map { String(format: "%02x", $0) }.joined() }
private func hash(_ c: Character) -> String { String(repeating: c, count: 32) }
private func bytes(_ text: String) -> Data { Data(text.utf8) }

/// A file of a manifest: its chunks' MD5s as GOG states them, and made-up compressed MD5s (the plan never reads the bytes).
private func file(_ path: String, _ pieces: [Data], packed: Int, extra: [String: Any] = [:]) -> [String: Any] {
    let chunks: [[String: Any]] = pieces.enumerated().map {
        ["md5": md5($1), "size": $1.count, "compressedMd5": String(format: "%032x", packed + $0), "compressedSize": max(1, $1.count / 2)]
    }
    return ["type": "DepotFile", "path": path, "chunks": chunks].merging(extra) { $1 }
}
private func depot(_ items: [[String: Any]]) -> [String: Any] { ["depot": ["items": items], "version": 2] }

private let a1 = bytes("hello "), a2 = bytes("world")

@Suite("GOG update: a file's identity")
struct GOGUpdateIdentityTests {
    @Test("the whole-file digest first, else the MD5s of the chunks in order")
    func identity() {
        #expect(BCDGOGUpdate.identity(ofItem: file("a", [a1, a2], packed: 100)) == "chunks:\(md5(a1)),\(md5(a2))")
        #expect(BCDGOGUpdate.identity(ofItem: file("a", [a1], packed: 100, extra: ["md5": "ABCDEF"])) == "md5:abcdef")
    }

    @Test("none for a file only in the container, or a chunk with no MD5")
    func none() {
        #expect(BCDGOGUpdate.identity(ofItem: ["type": "DepotFile", "path": "a", "chunks": [], "sfcRef": ["offset": 0, "size": 3]]) == nil)
        #expect(BCDGOGUpdate.identity(ofItem: ["type": "DepotFile", "path": "a", "chunks": [["size": 1]]]) == nil)
    }

    @Test("a depot's: folded paths, support files and folders left out")
    func ofDepot() {
        let ids = BCDGOGUpdate.identities(ofDepot: depot([file("Bin\\Game.exe", [a1], packed: 1), file("setup.exe", [a1], packed: 2, extra: ["flags": ["support"]]),
                                                          ["type": "DepotDirectory", "path": "x"]]))
        #expect(ids.count == 1)
        #expect(ids["bin/game.exe"] == .some("chunks:\(md5(a1))"))
    }
}

@Suite("GOG update: a file on the disk")
struct GOGUpdateMatchTests {
    private let folder: TemporaryFolder
    private let pak: URL

    init() throws {
        folder = try TemporaryFolder()
        pak = try folder.write(a1 + a2, to: "Data/Pak.bin")
    }

    private func facts(_ path: String, _ pieces: [Data], digest: BCDDigest? = nil, chunked: Bool = true) -> BCDGOGFileFacts {
        BCDGOGFileFacts(path: path, size: Int64(pieces.reduce(0) { $0 + $1.count }), digest: digest,
                        chunks: chunked ? pieces.map { BCDContentChunk(locator: md5($0), group: "1", fetchSize: 1, size: Int64($0.count), fetchDigest: nil, digest: BCDDigest(.md5, md5($0)), codec: .zlib) } : [],
                        identity: nil)
    }

    @Test("right when every chunk's MD5 agrees; the file is read once")
    func chunks() {
        var read: Int64 = 0
        let same = BCDGOGUpdate.matches(pak, facts("Data/Pak.bin", [a1, a2])) { read += $0 }
        #expect(same)
        #expect(read == 11)
    }

    @Test("wrong: a changed byte, another size, a missing file")
    func wrong() {
        #expect(!BCDGOGUpdate.matches(pak, facts("Data/Pak.bin", [a1, bytes("worlD")])))
        #expect(!BCDGOGUpdate.matches(pak, facts("Data/Pak.bin", [a1])))
        #expect(!BCDGOGUpdate.matches(folder.url.appendingPathComponent("Data/none.bin"), facts("Data/none.bin", [a1])))
    }

    @Test("without chunk MD5s the whole-file digest decides; with nothing to compare with, the file is downloaded again")
    func digest() {
        #expect(BCDGOGUpdate.matches(pak, facts("Data/Pak.bin", [a1, a2], digest: BCDDigest(.md5, md5(a1 + a2)), chunked: false)))
        #expect(!BCDGOGUpdate.matches(pak, facts("Data/Pak.bin", [a1, a2], digest: BCDDigest(.md5, hash("0")), chunked: false)))
        #expect(!BCDGOGUpdate.matches(pak, facts("Data/Pak.bin", [a1, a2], chunked: false)))
    }

    @Test("a symbolic link is not a file of the game")
    func link() throws {
        let link = folder.url.appendingPathComponent("link.bin")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: pak)
        #expect(!BCDGOGUpdate.matches(link, facts("link.bin", [a1, a2])))
        #expect(BCDContentFolder.existing("link.bin", in: folder.url) == nil)
    }

    @Test("an existing file is found in any letter case; a folder or a missing file is not")
    func existing() {
        #expect(BCDContentFolder.existing("data/PAK.BIN", in: folder.url)?.lastPathComponent == "Pak.bin")
        #expect(BCDContentFolder.existing("Data", in: folder.url) == nil)
        #expect(BCDContentFolder.existing("Data/Missing.bin", in: folder.url) == nil)
    }
}

@Suite("GOG update: laying the new files over the game")
struct GOGUpdateMergeTests {
    private let work: TemporaryFolder
    private var game: URL { work.url.appendingPathComponent("Game") }
    private var stage: URL { work.url.appendingPathComponent("stage") }

    init() throws {
        work = try TemporaryFolder()
        try work.write(a1 + a2, to: "Game/Data/Pak.bin")
        try work.write("old", to: "Game/Gone.txt")
        try work.write("old", to: "Game/OLD/Dead.dll")
    }

    private func plan(_ files: [(String, Data)]) throws -> BCDContentPlan {
        var builder = try BCDContentPlanBuilder(key: .init(store: "gog", id: "1"), title: "T", version: "2", folder: "Game")
        for (path, data) in files {
            let i = try builder.addFile(path, size: Int64(data.count), digest: nil)
            let c = try builder.addChunk(BCDContentChunk(locator: md5(data), group: "1", fetchSize: 1, size: Int64(data.count), fetchDigest: nil, digest: nil, codec: .zlib))
            try builder.addPart(chunk: c, chunkOffset: 0, length: Int64(data.count), file: i, fileOffset: 0)
        }
        return try builder.build()
    }

    private let new = [("data/pak.bin", bytes("NEWPAK")), ("New/Deep/x.dat", bytes("xyz")), ("Root.txt", bytes("r"))]

    @Test("files are replaced under the disk's spelling, added with their folders, removed; the staged files moved")
    func merge() throws {
        for (path, data) in new { try work.write(data, to: "stage/" + path) }
        let merged = try BCDContentFolder.merge(plan(new), stage: stage, into: game, remove: ["gone.txt", "old/dead.dll", "not/there.txt"])
        #expect(merged == BCDContentFolder.MergeResult(replaced: 1, added: 2, removed: 2))
        // A listing shows the spelling: the Mac's disk ignores letter case.
        #expect(try FileManager.default.contentsOfDirectory(atPath: game.path).contains("Data"))
        #expect(try FileManager.default.contentsOfDirectory(atPath: game.appendingPathComponent("Data").path) == ["Pak.bin"])
        #expect(try Data(contentsOf: game.appendingPathComponent("Data/Pak.bin")) == bytes("NEWPAK"))
        #expect(exists(game.appendingPathComponent("New/Deep/x.dat")))
        #expect(exists(game.appendingPathComponent("Root.txt")))
        #expect(!exists(game.appendingPathComponent("Gone.txt")))
        #expect(!exists(game.appendingPathComponent("OLD/Dead.dll")))
        #expect(!exists(stage.appendingPathComponent("Root.txt")))
    }

    @Test("a file where a folder is needed is refused and left alone")
    func clash() throws {
        try work.write("f", to: "Game/Blocker")
        try work.write("z", to: "stage/Blocker/inside.txt")
        #expect(throws: BCDContentError.pathClash) { try BCDContentFolder.merge(plan([("Blocker/inside.txt", bytes("z"))]), stage: stage, into: game, remove: []) }
        #expect(try Data(contentsOf: game.appendingPathComponent("Blocker")) == bytes("f"))
    }

    @Test("a staged file that is not there is an error")
    func missing() throws {
        try work.makeFolder("stage")
        #expect(throws: (any Error).self) { try BCDContentFolder.merge(plan(new), stage: stage, into: game, remove: []) }
    }
}

// MARK: - Planning

private let X1 = bytes("game-exe-bytes"), P1 = bytes("pak-part-one"), P2 = bytes("pak-part-two"), P3 = bytes("pak-part-three-NEW")
private let N1 = bytes("added-in-78"), R1 = bytes("readme"), E1 = bytes("dlc-extra-pak"), G1 = bytes("gone-dll")
private let oldDepot = depot([file("Bin\\Game.exe", [X1], packed: 100), file("Data\\Pak.bin", [P1, P2], packed: 200), file("Docs\\readme.txt", [R1], packed: 300),
                              file("Old\\Gone.dll", [G1], packed: 400)])
private let newFiles = [file("Bin\\Game.exe", [X1], packed: 100), file("Data\\Pak.bin", [P1, P3], packed: 210), file("New\\Added.dat", [N1], packed: 500),
                        file("Docs\\readme.txt", [R1], packed: 300)]
/// The game's size with build 78 and the DLC.
private let updatedBytes = Int64([X1, P1 + P3, N1, R1, E1].reduce(0) { $0 + $1.count })
private let linkName = "https://cdn.gog.com/content-system/v2/meta/aa/bb/build78"
private let build78 = BCDGOGBuild(id: "78", version: "1.1", link: URL(string: linkName)!)
private let key = BCDContentKey(store: "gog", id: "1234567890")

/// GOG with build 78 of the game: product 555 is a DLC with a depot for every language, 777 one for French only.
private final class Net: @unchecked Sendable {
    private let lock = NSLock()
    private var requests: [String] = []
    var asked: [String] { lock.withLock { requests } }
    var failing: Set<String> = []
    var owned: [String: Any] = ["owned": [1234567890, 555, "777"]]
    var newDepot = depot(newFiles)
    var build: [String: Any] = [
        "version": 2, "baseProductId": "1234567890", "buildId": "78", "installDirectory": "Game",
        "depots": [["manifest": hash("b"), "productId": "1234567890", "languages": ["*"], "size": 100],
                   ["manifest": hash("c"), "productId": "555", "languages": ["*"], "size": 20],
                   ["manifest": hash("d"), "productId": "777", "languages": ["fr-FR"], "size": 20]],
    ]

    func answer(_ url: URL, _ signedIn: Bool) async throws -> [String: Any] {
        let key = url.absoluteString
        lock.withLock { requests.append(key) }
        if failing.contains(where: { key.contains($0) }) { throw URLError(.timedOut) }
        if key == linkName { return build }
        if key.hasSuffix(hash("a")) { return oldDepot }
        if key.hasSuffix(hash("b")) { return newDepot }
        if key.hasSuffix(hash("c")) { return depot([file("DLC\\Extra.pak", [E1], packed: 600)]) }
        if key.hasSuffix(hash("d")) { return depot([]) }
        if key == BCDGOGContent.ownedURL.absoluteString { return owned }
        if key.contains("/builds") {
            return ["items": [["build_id": "78", "generation": 2, "branch": NSNull(), "version_name": "1.1", "link": linkName] as [String: Any]]]
        }
        throw BCDGOGError.badReply("unexpected " + key)
    }
}

/// The game as installed from build 77: Game.exe's bytes are not the manifest's (same size), the pak is the old one, Gone.dll only the old
/// build had.
private func layGame(in folder: TemporaryFolder) throws {
    try folder.write(Data(repeating: 0x5A, count: X1.count), to: "bin/game.exe")
    try folder.write(P1 + P2, to: "Data/Pak.bin")
    try folder.write(R1, to: "Docs/readme.txt")
    try folder.write(G1, to: "Old/Gone.dll")
}

private func plan(_ kind: BCDGOGJobKind, of folder: URL, owned: Set<String> = ["555"], net: Net, old: [String] = [hash("a")], language: String = "en-US",
                  report: @escaping @Sendable (Int64, Int64) -> Void = { _, _ in }) async throws -> (plan: BCDContentPlan, info: BCDGOGPlanInfo) {
    try await BCDGOGContent.plan(key, title: "Game", build: build78, preferred: ["en-US"], containers: false, ownedDLC: owned,
                                 current: .init(kind: kind, folder: folder, oldDepots: old, language: language, report: report), fetch: { try await net.answer($0, $1) })
}

@Suite("GOG update: the plan")
struct GOGUpdatePlanTests {
    private let installed: TemporaryFolder
    private let net = Net()

    init() throws {
        installed = try TemporaryFolder()
        try layGame(in: installed)
    }

    @Test("an update compares the two builds' file lists and does not read the disk: the wrong Game.exe, the same in both, stays out")
    func update() async throws {
        let up = try await plan(.update, of: installed.url, net: net)
        #expect(up.plan.files.map(\.path).sorted() == ["DLC/Extra.pak", "Data/Pak.bin", "New/Added.dat"])
        #expect(up.info.kind == .update)
        #expect(up.info.dlc == ["555"])
        #expect(up.info.removed == ["old/gone.dll"])
        // The size the game takes afterwards counts the files left out of the plan.
        #expect(up.info.installBytes == updatedBytes)
        #expect(net.asked.contains { $0.hasSuffix(hash("a")) })
    }

    @Test("a repair reads the disk: every file that is missing or wrong, none that is right, nothing removed; its progress is reported")
    func repair() async throws {
        final class Reports: @unchecked Sendable {
            private let lock = NSLock()
            private var done: [Int64] = []
            func add(_ bytes: Int64) { lock.withLock { done.append(bytes) } }
            var all: [Int64] { lock.withLock { done } }
        }
        let reports = Reports()
        let repair = try await plan(.repair, of: installed.url, net: net, report: { done, _ in reports.add(done) })
        #expect(repair.plan.files.map(\.path).sorted() == ["Bin/Game.exe", "DLC/Extra.pak", "Data/Pak.bin", "New/Added.dat"])
        #expect(repair.info.removed == nil)
        #expect(!reports.all.isEmpty)
        #expect(reports.all == reports.all.sorted())
    }

    @Test("a repair never lays a support app/ file over a game file the disk has right")
    func repairSupport() async throws {
        net.newDepot = depot(newFiles + [file("app\\Docs\\readme.txt", [bytes("a-support-readme")], packed: 700, extra: ["flags": ["support"]])])
        let repair = try await plan(.repair, of: installed.url, owned: [], net: net, old: [])
        #expect(!repair.plan.files.map(\.path).contains("Docs/readme.txt"))
        #expect(repair.info.supportFiles >= 1)
    }

    @Test("an update whose old file lists cannot be read checks every file as a repair does")
    func updateWithoutOldLists() async throws {
        net.failing = [hash("a")]
        let fallback = try await plan(.update, of: installed.url, net: net)
        #expect(fallback.plan.files.map(\.path).sorted() == ["Bin/Game.exe", "DLC/Extra.pak", "Data/Pak.bin", "New/Added.dat"])
        #expect(fallback.info.removed == nil)
    }

    @Test("the installed language is kept, although the device prefers another")
    func language() async throws {
        net.build["depots"] = [["manifest": hash("b"), "productId": "1234567890", "languages": ["*"]],
                               ["manifest": hash("d"), "productId": "1234567890", "languages": ["de-DE"]],
                               ["manifest": hash("c"), "productId": "1234567890", "languages": ["en-US"]]]
        let kept = try await plan(.repair, of: installed.url, owned: [], net: net, old: [], language: "de-DE")
        #expect(kept.info.language == "de-DE")
        #expect(!kept.info.depots.contains(hash("c")))
    }
}

@Suite("GOG DLC: the install's plan and the owned list")
struct GOGDLCTests {
    private let net = Net()

    private func install(owned: Set<String>) async throws -> (plan: BCDContentPlan, info: BCDGOGPlanInfo) {
        try await BCDGOGContent.plan(key, title: "Game", build: build78, preferred: ["en-US"], containers: false, ownedDLC: owned, fetch: { try await net.answer($0, $1) })
    }

    @Test("an owned DLC with a depot for this language comes with the game, its chunks served by its own product")
    func owned() async throws {
        let fresh = try await install(owned: ["555", "777", "999"])
        #expect(fresh.info.kind == .install)
        #expect(fresh.info.dlc == ["555"])
        #expect(fresh.plan.files.map(\.path).contains("DLC/Extra.pak"))
        #expect(fresh.plan.chunks.filter { $0.group == "555" }.count == 1)
        #expect(fresh.info.removed == nil)
        #expect(fresh.info.installBytes == fresh.plan.totalBytes)
    }

    @Test("no DLC owned: the game alone")
    func alone() async throws {
        let alone = try await install(owned: [])
        #expect(alone.info.dlc == [])
        #expect(!alone.plan.files.map(\.path).contains("DLC/Extra.pak"))
    }

    @Test("the owned list: numbers or strings, only product ids")
    func parse() {
        #expect(BCDGOGContent.parseOwned(["owned": [1234567890, "555", "x1", 0.5, "123456789012345678901"]]) == ["1234567890", "555"])
    }

    @Test("an owned list that cannot be read: an install takes the game alone; an update or a repair stops (a DLC's files must not be taken for removed ones)")
    func unreadable() async throws {
        net.failing = ["user/data/games"]
        #expect(try await BCDGOGContent.owned(fetch: { try await net.answer($0, $1) }, required: false).isEmpty)
        await #expect(throws: (any Error).self) { try await BCDGOGContent.owned(fetch: { try await net.answer($0, $1) }, required: true) }
    }
}

@Suite("GOG update: is there one")
struct GOGUpdateAvailableTests {
    private let net = Net()

    private func available(build: String = "78", depots: [String], dlc: Bool = true) async throws -> BCDGOGContent.Available? {
        try await BCDGOGContent.available(product: "1234567890", buildID: build, depots: depots, language: "en-US", dlc: dlc, fetch: { try await net.answer($0, $1) })
    }

    @Test("a newer build")
    func newer() async throws {
        #expect(try await available(build: "77", depots: [hash("a")]) == .init(buildID: "78", version: "1.1", dlc: [], newerBuild: true))
    }

    @Test("the same build with an owned DLC the game lacks; not once it is installed, nor with DLC off")
    func dlc() async throws {
        #expect(try await available(depots: [hash("b")]) == .init(buildID: "78", version: "1.1", dlc: ["555"], newerBuild: false))
        #expect(try await available(depots: [hash("b"), hash("c")]) == nil)
        #expect(try await available(depots: [hash("b")], dlc: false) == nil)
    }

    @Test("none: the same build, nothing owned beyond the game")
    func none() async throws {
        net.owned = ["owned": [1234567890]]
        #expect(try await available(depots: [hash("b")]) == nil)
    }
}

extension GOGInstallDriveTests {
    @Test("an update's record takes the new build, its depots, DLC, size and the script mark, and keeps the play task when the build names none; the files are in place")
    func finishUpdate() async throws {
        try layGame(in: work)
        let up = try await plan(.update, of: work.url, net: Net())
        let stage = work.url.appendingPathComponent("stage"), drive = work.url.appendingPathComponent("drive")
        let game = drive.appendingPathComponent("GOG Games/Game")
        try work.write(P1 + P2, to: "drive/GOG Games/Game/Data/Pak.bin")
        try work.write(G1, to: "drive/GOG Games/Game/Gone.dll")
        for file in up.plan.files { try work.write(Data(repeating: 0x42, count: Int(file.size)), to: "stage/" + file.path) }
        var info = up.info
        info.removed = ["gone.dll"]
        let record = BCDGOGInstallRecord(productID: "1234567890", title: "Game", buildID: "77", versionName: "1.0", language: "en-US",
                                         root: BCDInstallRoot(drive: "C", folder: "GOG Games"), folder: "Game", bytes: 1, depots: [hash("a")], dependencies: [], supportFiles: 0,
                                         play: BCDGOGPlayTask(path: "Bin/Game.exe", arguments: "", workingDirectory: "", category: "game"), entryID: nil,
                                         installed: Date(timeIntervalSince1970: 0))
        try withDrive(drive) {
            let finished = try BCDGOGInstall.finishUpdate(up.plan, info: info, stage: stage, record: record)
            #expect(finished.record.buildID == "78")
            #expect(finished.record.versionName == "1.1")
            #expect(finished.record.depots == info.depots)
            #expect(finished.record.dlc == ["555"])
            #expect(finished.record.scripts == true)
            #expect(finished.record.bytes == updatedBytes)
            #expect(finished.record.play?.path == "Bin/Game.exe")
            #expect(finished.merged == BCDContentFolder.MergeResult(replaced: 1, added: 2, removed: 1))
        }
        #expect(!exists(stage))
        #expect(!exists(game.appendingPathComponent("Gone.dll")))
        #expect(exists(game.appendingPathComponent("DLC/Extra.pak")))
    }
}
