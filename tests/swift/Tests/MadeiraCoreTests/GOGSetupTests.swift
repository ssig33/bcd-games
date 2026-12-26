// SPDX-License-Identifier: GPL-3.0-only
// Copyright 2026 thebcd69 (BCD)
// BCD Material: additional terms under GPL-3.0 section 7 apply; see LICENSE-BCD.md.

// GOG's redistributables: which installers run and the batch that runs them once (app/Madeira/BCDGOG/GOGSetup.swift), the line on the
// game's page and the install record (BCDGOGInstall.swift), the plan's redistributables and the open link's chunk addresses
// (BCDGOGContent.swift). Synthetic data only; GOG is never contacted.
import Foundation
import Testing
@testable import MadeiraCore

private func hash(_ c: Character) -> String { String(repeating: c, count: 32) }

private let repositoryJSON: [String: Any] = ["depots": [
    ["dependencyId": "openAL", "readableName": "Open AL (2.0.7.0)", "executable": ["path": "__redist/openAL/oalinst.exe", "arguments": "/s"], "manifest": hash("a"), "size": 100],
    ["dependencyId": "DirectX", "readableName": "DirectX", "executable": ["path": "__redist/DirectX/DXSETUP.exe", "arguments": "/silent"], "manifest": hash("b")],
    ["dependencyId": "MSVC2017_x64", "readableName": "VC 2017", "executable": ["path": "__redist\\MSVC2017_x64\\VC_redist.x64.exe", "arguments": "/install /quiet /norestart"], "manifest": hash("c")],
    ["dependencyId": "PhysX", "readableName": "PhysX", "executable": ["path": "__redist/PhysX/PhysX.msi", "arguments": "/qn"], "manifest": hash("d")],
    ["dependencyId": "DOSBOX", "readableName": "DOSBox", "manifest": hash("e")],
    ["dependencyId": "evil", "executable": ["path": "../../x.exe"], "manifest": hash("f")],
    ["dependencyId": "bad", "manifest": "not-a-hash"],
    ["dependencyId": "MSVC2010_x86", "readableName": "Visual C++ 2010 (x86)", "executable": ["path": "__redist/MSVC2010_x86/vcredist_x86.exe", "arguments": "/q /norestart"], "manifest": hash("1")],
    ["dependencyId": "shell", "readableName": "Shell", "executable": ["path": "__redist/shell/s.exe", "arguments": "/s & calc"], "manifest": hash("2")],
    ["dependencyId": "dotNet4", "readableName": ".NET 4", "executable": ["path": "__redist/dotNet4/dn.exe", "arguments": "/q"], "manifest": hash("3")],
]]

/// What a build that names every kind of redistributable gets.
private func examplePlan() -> GOGSetup.Plan {
    GOGSetup.plan(["openAL", "DirectX", "MSVC2017_x64", "PhysX", "DOSBOX", "dotNet4", "Missing", "openal", "shell", "MSVC2010_x86"],
                  repository: GOGDependency.parse(repositoryJSON), hasMsiexec: false)
}

@Suite("GOG redistributables: what runs")
struct GOGSetupChoiceTests {
    private let repository = GOGDependency.parse(repositoryJSON)
    private let plan = examplePlan()

    @Test("the repository: a manifest name that is not a hash is dropped, an installer path out of the folder is emptied, \\ is read as /")
    func parse() throws {
        #expect(repository.count == 9)
        #expect(!repository.contains { $0.id == "bad" })
        #expect(try #require(repository.first { $0.id == "evil" }).executable == "")
        #expect(try #require(repository.first { $0.id == "MSVC2017_x64" }).executable == "__redist/MSVC2017_x64/VC_redist.x64.exe")
    }

    @Test("run: what BCD does not have itself; downloaded: DOSBox's files too, and the one its command line leaves out")
    func choice() {
        #expect(plan.run.map(\.id) == ["openAL", "MSVC2010_x86"])
        #expect(plan.download.map(\.id) == ["openAL", "DOSBOX", "shell", "MSVC2010_x86"])
    }

    @Test("left out, in the build's order, each with its reason")
    func notes() {
        #expect(plan.notes.map(\.id) == ["DirectX", "MSVC2017_x64", "PhysX", "dotNet4", "Missing", "shell"])
        #expect(plan.notes.first { $0.id == "shell" }?.note.hasPrefix("Skipped: its command line has a character") == true)
        #expect(plan.notes.allSatisfy { !$0.note.contains("Madeira") })
    }

    @Test("an .msi runs when the build has msiexec")
    func msi() {
        #expect(GOGSetup.plan(["PhysX"], repository: repository, hasMsiexec: true).run.map(\.id) == ["PhysX"])
    }

    @Test("the line on the game's page: what runs, what is left out and why; none when there is nothing to say")
    func pageLine() throws {
        let note = try #require(BCDGOGInstall.setupNote(
            setup: plan.run.map { GOGSetupProgram(id: $0.id, name: $0.name, executable: $0.executable, arguments: $0.arguments) }, notes: plan.notes))
        #expect(note.hasPrefix("Redistributables BCD installs once, at the game's first start: Open AL (2.0.7.0), Visual C++ 2010 (x86)."))
        #expect(note.contains("Left out: DirectX (not needed: BCD has its own DirectX); VC 2017 (not needed: BCD includes the Visual C++ 2015-2022 runtime)"))
        #expect(note.count <= 600)
        #expect(BCDGOGInstall.setupNote(setup: [], notes: []) == nil)
    }
}

@Suite("GOG redistributables: the batch and its results")
struct GOGSetupBatchTests {
    private let work: TemporaryFolder
    private let run = examplePlan().run

    init() throws { work = try TemporaryFolder() }

    private var drive: URL { work.url.appendingPathComponent("drive_c") }

    private func write(result: String) throws {
        let file = try #require(GOGSetup.hostURL(GOGSetup.resultPath("openAL"), drive: drive))
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try result.write(to: file, atomically: true, encoding: .utf8)
    }

    private func installers(_ batch: [String]) -> Int { batch.filter { $0.hasPrefix("echo [gog-setup]") }.count }

    @Test("the results go in C:\\bcd-games\\gog-setup, under names of safe characters")
    func names() {
        #expect(GOGSetup.resultFolder == "C:\\bcd-games\\gog-setup")
        #expect(GOGSetup.resultPath("MSVC2017_x64") == "C:\\bcd-games\\gog-setup\\msvc2017_x64.result")
        #expect(GOGSetup.safeID("a b/c..d") == "a_b_c..d")
    }

    @Test("a program's folder", arguments: [("C:\\a\\b\\x.exe", "C:\\a\\b"), ("C:\\x.exe", "C:\\"), ("x.exe", "C:\\")])
    func folder(program: String, folder: String) {
        #expect(GOGSetup.folderOf(program) == folder)
    }

    @Test("the batch makes the result folder, runs each installer from its own folder (% doubled) and writes its exit code, the redirect first")
    func batch() {
        let batch = GOGSetup.batchLines(run, folder: "C:\\GOG Games\\100% Game", drive: drive)
        #expect(batch.first == "if not exist \"C:\\bcd-games\\gog-setup\" mkdir \"C:\\bcd-games\\gog-setup\"")
        #expect(installers(batch) == 2)
        #expect(batch.contains("pushd \"C:\\GOG Games\\100%% Game\\__redist\\openAL\""))
        #expect(batch.contains("\"C:\\GOG Games\\100%% Game\\__redist\\openAL\\oalinst.exe\" /s"))
        #expect(batch.contains(">\"C:\\bcd-games\\gog-setup\\openal.result\" echo %ERRORLEVEL%"))
        #expect(GOGSetup.batchLines([], folder: "C:\\G", drive: drive).isEmpty)
    }

    @Test("a finished installer (3010, a restart wanted, counts) or a failed one is not run again, by any game", arguments: [
        ("3010 \r\n", .done), ("1603\r\n", .failed(1603)),
    ] as [(String, GOGSetup.State)])
    func once(result: String, state: GOGSetup.State) throws {
        #expect(GOGSetup.state("openAL", drive: drive) == .pending)
        try write(result: result)
        #expect(GOGSetup.state("openAL", drive: drive) == state)
        #expect(installers(GOGSetup.batchLines(run, folder: "C:\\G", drive: drive)) == 1)
    }

    @Test("Repair forgets the result: the installer runs at the next start")
    func forget() throws {
        try write(result: "1603\r\n")
        GOGSetup.forget(["openAL"], drive: drive)
        #expect(GOGSetup.state("openAL", drive: drive) == .pending)
        #expect(installers(GOGSetup.batchLines(run, folder: "C:\\G", drive: drive)) == 2)
    }
}

/// GOG's content system for one game whose build names five redistributables.
private final class Net: @unchecked Sendable {
    private let lock = NSLock()
    private var requests: [String] = []
    var asked: [String] { lock.withLock { requests } }
    var depots = [hash("a"): Net.depot("__redist\\openAL\\oalinst.exe", 11), hash("1"): Net.depot("__redist\\MSVC2010_x86\\vcredist_x86.exe", 12),
                  hash("e"): Net.depot("__redist\\DOSBOX\\dosbox.exe", 13), hash("9"): Net.depot("Bin\\Game.exe", 1)]
    var failing: Set<String> = []
    var repositoryFails = false

    static func depot(_ path: String, _ n: Int) -> [String: Any] {
        let chunk: [String: Any] = ["md5": String(format: "%032x", n), "size": 100, "compressedMd5": String(format: "%032x", n + 1000), "compressedSize": 50]
        return ["depot": ["items": [["type": "DepotFile", "path": path, "chunks": [chunk]]]], "version": 2]
    }

    private let build: [String: Any] = [
        "version": 2, "baseProductId": "1234567890", "buildId": "77", "installDirectory": "Test Game",
        "dependencies": ["openAL", "DirectX", "MSVC2010_x86", "DOSBOX", "Missing"],
        "depots": [["manifest": hash("9"), "productId": "1234567890", "languages": ["*"]]],
    ]

    func answer(_ url: URL, _ signedIn: Bool) async throws -> [String: Any] {
        let key = url.absoluteString
        lock.withLock { requests.append(key + (signedIn ? " (signed in)" : "")) }
        if key == BCDGOGContent.repositoryURL.absoluteString {
            if repositoryFails { throw BCDGOGError.badReply("x") }
            return ["repository_manifest": "https://cdn.gog.com/content-system/v2/dependencies/repository/manifest"]
        }
        if key == "https://cdn.gog.com/content-system/v2/dependencies/repository/manifest" { return repositoryJSON }
        if let (name, depot) = depots.first(where: { key.hasSuffix($0.key) }) {
            if failing.contains(name) { throw URLError(.timedOut) }
            return depot
        }
        if key == "https://cdn.gog.com/content-system/v2/meta/aa/bb/build" { return build }
        throw BCDGOGError.badReply("unexpected " + key)
    }
}

private let key = BCDContentKey(store: "gog", id: "1234567890")
private let build = BCDGOGBuild(id: "77", version: "1.0", link: URL(string: "https://cdn.gog.com/content-system/v2/meta/aa/bb/build")!)

@Suite("GOG redistributables: the plan")
struct GOGSetupPlanTests {
    private let net = Net()

    private func plan(redist: Bool = true) async throws -> (paths: [String], plan: BCDContentPlan, info: BCDGOGPlanInfo) {
        let made = try await BCDGOGContent.plan(key, title: "Test Game", build: build, preferred: ["en-US"], containers: false,
                                                redistributables: redist, fetch: { try await net.answer($0, $1) })
        return (made.plan.files.map(\.path), made.plan, made.info)
    }

    @Test("not asked for: the plan is the game's, the repository is not contacted, the info has no list")
    func off() async throws {
        let off = try await plan(redist: false)
        #expect(off.paths == ["Bin/Game.exe"])
        #expect(off.info.setup == nil)
        #expect(off.info.setupNotes == nil)
        #expect(!net.asked.contains { $0.contains("dependencies") })
    }

    @Test("asked for: each redistributable's files under __redist after the game's, their chunks in a group of their own, read without a sign-in")
    func on() async throws {
        let on = try await plan()
        #expect(on.paths == ["Bin/Game.exe", "__redist/openAL/oalinst.exe", "__redist/MSVC2010_x86/vcredist_x86.exe", "__redist/DOSBOX/dosbox.exe"])
        #expect(on.info.setup?.map(\.id) == ["openAL", "MSVC2010_x86"])
        #expect(on.info.setupNotes?.map(\.id) == ["DirectX", "Missing"])
        #expect(on.plan.chunks.filter { $0.group == BCDGOGContent.redistGroup }.count == 3)
        #expect(on.plan.chunks.filter { $0.group == "1234567890" }.count == 1)
        #expect(!net.asked.contains { $0.hasSuffix("(signed in)") && $0.contains("dependenc") })
        #expect(on.plan.directories.contains { $0.hasPrefix("__redist") })
    }

    @Test("the repository cannot be read: the game installs, with a note and no installer")
    func noRepository() async throws {
        net.repositoryFails = true
        let down = try await plan()
        #expect(down.paths == ["Bin/Game.exe"])
        #expect(down.info.setup == [])
        #expect(down.info.setupNotes?.map(\.note) == ["Could not be read from GOG this time."])
    }

    @Test("one list unreadable: that redistributable is left out with a note, the others are planned")
    func oneFails() async throws {
        net.failing = [hash("a")]
        let some = try await plan()
        #expect(some.info.setup?.map(\.id) == ["MSVC2010_x86"])
        #expect(some.paths.contains("__redist/MSVC2010_x86/vcredist_x86.exe"))
        #expect(!some.paths.contains("__redist/openAL/oalinst.exe"))
        #expect(some.info.setupNotes?.contains { $0.id == "openAL" } == true)
    }

    @Test("an installer that its list does not hold: left out, its files not planned")
    func noInstaller() async throws {
        net.depots[hash("a")] = Net.depot("__redist\\openAL\\other.exe", 14)
        let odd = try await plan()
        #expect(odd.info.setup?.map(\.id) == ["MSVC2010_x86"])
        #expect(odd.info.setupNotes?.contains { $0.id == "openAL" } == true)
        #expect(!odd.paths.contains("__redist/openAL/other.exe"))
    }

    @Test("a cancel during the plan is a cancel")
    func cancel() async {
        let task = Task {
            _ = try await BCDGOGContent.plan(key, title: "T", build: build, preferred: ["en-US"], containers: false, redistributables: true,
                                             fetch: { _, _ in try await Task.sleep(nanoseconds: 5_000_000_000); return [:] })
        }
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
    }
}

@Suite("GOG links: chunk addresses")
struct GOGLinkTests {
    private let open: [String: Any] = ["urls": [["url_format": "https://gog-cdn.example/store", "priority": 1]]]

    @Test("an open link without parameters or {path}: the chunk's path follows the store's address; as a secure link it is skipped")
    func openLink() throws {
        let zeros = String(repeating: "0", count: 28)
        let parsed = try BCDGOGContent.parseSecureLink(open, now: Date(timeIntervalSince1970: 0), open: true)
        #expect(parsed.endpoints.count == 1)
        #expect(BCDGOGContent.chunkURL(try #require(parsed.endpoints.first), locator: "abcd" + zeros)?.absoluteString == "https://gog-cdn.example/store/ab/cd/abcd" + zeros)
        #expect(throws: (any Error).self) { try BCDGOGContent.parseSecureLink(open, now: Date(timeIntervalSince1970: 0)) }
    }

    @Test("a secure link's chunk address")
    func secureLink() throws {
        let secure: [String: Any] = ["urls": [["url_format": "https://high.example{path}?token={token}", "parameters": ["path": "/content/1", "token": "T1"], "priority": 5]]]
        let parsed = try BCDGOGContent.parseSecureLink(secure, now: Date(timeIntervalSince1970: 0))
        let locator = String(format: "%032x", 0x1234)
        #expect(BCDGOGContent.chunkURL(try #require(parsed.endpoints.first), locator: locator)?.absoluteString == "https://high.example/content/1/00/00/\(locator)?token=T1")
    }
}

extension GOGInstallDriveTests {
    @Test("the install record keeps the installers, the notes and the script mark, in its file too; a record file from before has no installers")
    func setupRecord() throws {
        var builder = try BCDContentPlanBuilder(key: key, title: "T", version: "77", folder: "Test Game")
        let index = try builder.addFile("Bin/Game.exe", size: 3, digest: nil)
        let chunk = try builder.addChunk(BCDContentChunk(locator: String(format: "%032x", 1), group: "1", fetchSize: 3, size: 3, fetchDigest: nil, digest: nil, codec: .zlib))
        try builder.addPart(chunk: chunk, chunkOffset: 0, length: 3, file: index, fileOffset: 0)
        let made = try builder.build()
        try work.write("abc", to: "stage/Bin/Game.exe")
        let info = BCDGOGPlanInfo(productID: "1234567890", title: "T", buildID: "77", version: "1.0", language: "en-US", depots: [], dependencies: ["openAL"],
                                  supportFiles: 0, links: 0, containers: false,
                                  setup: [GOGSetupProgram(id: "openAL", name: "Open AL", executable: "__redist/openAL/oalinst.exe", arguments: "/s")],
                                  setupNotes: [GOGSetupNote(id: "DirectX", name: "DirectX", note: "Not needed: BCD has its own DirectX")])
        try withDrive(work.url) {
            let record = try BCDGOGInstall.finish(made, info: info, stage: work.url.appendingPathComponent("stage"), root: BCDInstallRoot(drive: "C", folder: "GOG Games"))
            #expect(record.setup?.map(\.id) == ["openAL"])
            #expect(record.setupNotes?.count == 1)
            #expect(record.scripts == true)
            let base = work.url.appendingPathComponent("base")
            try BCDGOGInstall.save(record, base: base)
            #expect(BCDGOGInstall.loadRecords(base)["1234567890"]?.setup?.first?.executable == "__redist/openAL/oalinst.exe")

            var object = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(record)) as? [String: Any])
            #expect(object.removeValue(forKey: "setup") != nil)
            #expect(object.removeValue(forKey: "setupNotes") != nil)
            let old = try JSONDecoder().decode(BCDGOGInstallRecord.self, from: JSONSerialization.data(withJSONObject: object))
            #expect(old.setup == nil)
            #expect(old.setupNotes == nil)
        }
    }
}
