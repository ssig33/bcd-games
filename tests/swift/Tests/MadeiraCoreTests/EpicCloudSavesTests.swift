// Copyright 2026 Tabîrcă Nicolae-Eduard. This file was taken from https://github.com/willfaust/Madeira (pull request #443)
// under GPL-3.0-or-later. See THIRD-PARTY-NOTICES.md.
// Modified for bcd-games, 2026-12-26: Madeira's host driver (its self-test, and a pack and a fetch through a folder) as Swift tests.
//
// Epic's cloud saves (app/Madeira/BCDEpic/EpicCloudSaves.swift, EpicFormats.swift): which side wins, which files count, where a game's
// save folder is, the chunks, and a snapshot written and read back. Epic is never contacted.
import Foundation
import Testing
@testable import MadeiraCore

@Suite("Epic cloud saves: which side wins")
struct EpicSavePlannerTests {
    private static let a = ["s1": "aa"], b = ["s1": "bb"], c = ["s1": "cc"]

    @Test("without a record of the last sync", arguments: [
        ([:], nil, .empty), (a, a, .inSync), ([:], a, .download), (a, nil, .upload), (a, b, .conflict),
    ] as [([String: String], [String: String]?, EpicSaveVerdict)])
    func first(device: [String: String], cloud: [String: String]?, verdict: EpicSaveVerdict) {
        #expect(EpicSavePlanner.decide(device: device, cloud: cloud, baseline: nil) == verdict)
    }

    @Test("against the last sync: the side that changed wins, both changed is a conflict, a cloud emptied elsewhere is left alone", arguments: [
        (a, b, .download), (b, a, .upload), (b, c, .conflict), (a, nil, .inSync), (b, nil, .upload),
    ] as [([String: String], [String: String]?, EpicSaveVerdict)])
    func later(device: [String: String], cloud: [String: String]?, verdict: EpicSaveVerdict) {
        #expect(EpicSavePlanner.decide(device: device, cloud: cloud, baseline: EpicSaveBaseline(device: Self.a, cloud: Self.a, snapshot: "x")) == verdict)
    }

    @Test("files only on the device, recorded by a download, stay in sync")
    func extras() {
        let device = ["s1": "aa", "local": "zz"]
        #expect(EpicSavePlanner.decide(device: device, cloud: Self.a, baseline: EpicSaveBaseline(device: device, cloud: Self.a, snapshot: "x")) == .inSync)
    }
}

@Suite("Epic cloud saves: which files count")
struct EpicSaveConfigTests {
    @Test("a glob, a folder's prefix, a suffix", arguments: [
        ("Saves/slot1.sav", ["*.sav"], true), ("Saves/slot1.sav", ["Saves/"], true), ("a/b/config.ini", ["config.ini"], true),
        ("a/b/other.txt", ["*.sav", "Saves/"], false),
    ])
    func matches(path: String, patterns: [String], matches: Bool) {
        #expect(EpicSaveConfig.matches(path, patterns) == matches)
    }

    @Test("the include list and the exclude list")
    func lists() {
        let include = EpicSaveConfig(folder: "x", include: ["*.sav"], exclude: [])
        let exclude = EpicSaveConfig(folder: "x", include: [], exclude: ["*.log"])
        for config in [include, exclude] {
            #expect(config.includes("a.sav"))
            #expect(!config.includes("a.log"))
        }
    }

    @Test("read from the game's customAttributes; no CloudSaveFolder: no cloud saves")
    func attributes() throws {
        let config = try #require(EpicSaveConfig.from(customAttributes: ["CloudSaveFolder": ["value": "{AppData}/Game/Saved"], "CloudIncludeList": ["value": "*.sav, *.dat"]]))
        #expect(config.folder == "{AppData}/Game/Saved")
        #expect(config.include == ["*.sav", "*.dat"])
        #expect(EpicSaveConfig.from(customAttributes: ["Other": ["value": "x"]]) == nil)
    }
}

@Suite("Epic cloud saves: the save folder")
struct EpicSavePathsTests {
    private let work: TemporaryFolder
    private let paths: EpicSavePaths

    init() throws {
        work = try TemporaryFolder()
        try work.makeFolder("drive_c/users/steamuser/AppData/Local/MyGame")
        let drive = work.url.appendingPathComponent("drive_c")
        paths = EpicSavePaths(drive: drive, userFolder: drive.appendingPathComponent("users/steamuser"),
                              installFolder: drive.appendingPathComponent("Program Files/Epic Games/G"), accountID: "ACC123")
    }

    @Test("the variables resolve, onto the disk's spelling where a folder exists", arguments: [
        ("{AppData}/mygame/Saved", "users/steamuser/AppData/Local/MyGame/Saved"), ("{UserDir}\\Games\\{EpicID}", "users/steamuser/Documents/Games/ACC123"),
        ("{UserSavedGames}/G", "users/steamuser/Saved Games/G"), ("{InstallDir}/Saves", "Epic Games/G/Saves"),
        ("{AppData}/../Roaming/G", "users/steamuser/AppData/Roaming/G"),
    ])
    func resolve(folder: String, path: String) throws {
        #expect(try #require(paths.resolve(folder)).path.hasSuffix(path))
    }

    @Test("a path leaving drive_c, an unknown variable and an absolute path are refused", arguments: ["{AppData}/../../../../../../../etc", "{Nonsense}/x", "C:/x"])
    func refused(folder: String) {
        #expect(paths.resolve(folder) == nil)
    }
}

/// A folder standing in for Epic's datastorage service.
private struct FolderTransport: EpicCloudTransport {
    var root: URL
    var prefix: String   // remote folder of the game, e.g. "ACC/savesync/APP"

    func list(app: String) async throws -> [EpicCloudObject] {
        let base = root.appendingPathComponent(prefix)
        return try FileManager.default.subpathsOfDirectory(atPath: base.path).sorted().compactMap { rel in
            let url = base.appendingPathComponent(rel)
            guard try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else { return nil }
            return EpicCloudObject(path: prefix + "/" + rel, readLink: url.path, writeLink: nil)
        }
    }
    func read(_ object: EpicCloudObject) async throws -> Data { try Data(contentsOf: URL(fileURLWithPath: object.readLink!)) }
    func writeTargets(app: String, paths: [String]) async throws -> [EpicCloudObject] {
        paths.map { EpicCloudObject(path: $0, readLink: nil, writeLink: root.appendingPathComponent(prefix + "/" + $0).path) }
    }
    func write(_ object: EpicCloudObject, data: Data) async throws {
        let url = URL(fileURLWithPath: object.writeLink!)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url)
    }
}

@Suite("Epic cloud saves: chunks and snapshots")
struct EpicSnapshotTests {
    private let work: TemporaryFolder

    init() throws { work = try TemporaryFolder() }

    @Test("a chunk file is read back, padded to 1 MiB")
    func chunk() throws {
        #expect(EpicSaveWriter.rollingHash(Data()) == 0)
        let sample = Data("hello epic".utf8)
        let built = try EpicSaveWriter.chunk(sample, guid: [1, 2, 3, 4])
        #expect(built.file.count > 66)
        #expect(built.path.hasPrefix("ChunksV4/"))
        let parsed = try EpicChunk.decode(built.file)
        #expect(parsed.count == EpicSaveWriter.chunkSize)
        #expect(parsed.prefix(sample.count) == sample)
    }

    @Test("a snapshot of random files, one over two chunks long and one empty, is restored byte for byte")
    func roundTrip() async throws {
        func random(_ count: Int) -> Data { Data((0..<count).map { _ in UInt8.random(in: 0...255) }) }
        let files = ["slot1.sav": random(5000), "Profiles/big.dat": random(2_300_000), "empty.bin": Data()]
        for (path, data) in files { try work.write(data, to: "device/" + path) }
        let app = "TestApp", account = "0123456789abcdef0123456789abcdef"
        let transport = FolderTransport(root: try work.makeFolder("cloud"), prefix: "\(account)/savesync/\(app)")
        let config = EpicSaveConfig(folder: "{AppData}/Test/Saved", include: [], exclude: [])
        let date = try #require(EpicCloudSaves.date(ofBuildVersion: "2026.10.15-12.30.45"))

        let packed = try await EpicCloudSaves.upload(try EpicSaveScan.scan(work.url.appendingPathComponent("device"), config: config), app: app, accountID: account,
                                                     config: config, transport: transport, date: date)
        #expect(packed.files == 3)
        let (snapshot, all) = try #require(try await EpicCloudSaves.latest(app: app, transport: transport))
        #expect(snapshot.buildVersion == "2026.10.15-12.30.45")
        let restored = work.url.appendingPathComponent("restored")
        let fetched = try await EpicCloudSaves.download(snapshot, all: all, into: restored, backup: work.url.appendingPathComponent("backup"), transport: transport)
        #expect(fetched.files == 3)
        for (path, data) in files {
            let same = try Data(contentsOf: restored.appendingPathComponent(path)) == data
            #expect(same, "\(path)")
        }
    }
}
