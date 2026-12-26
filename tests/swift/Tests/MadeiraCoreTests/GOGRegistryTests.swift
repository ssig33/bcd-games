// SPDX-License-Identifier: GPL-3.0-only
// Copyright 2026 thebcd69 (BCD)
// BCD Material: additional terms under GPL-3.0 section 7 apply; see LICENSE-BCD.md.

// What a GOG game's install script leaves in the prefix (app/Madeira/BCDGOG/BCDGOGRegistry.swift): the registry lines and files, the
// scripts of a game's folder, when a start writes; and the script's and support files' way into a plan (BCDGOGContent.swift).
// Synthetic data only.
import Foundation
import Testing
@testable import MadeiraCore

private typealias Value = GOGInstallScript.Value

private func value(_ root: Value.Root, _ key: String, _ name: String, _ data: Value.Content, follows: Bool = false) -> Value {
    Value(root: root, key: key, name: name, data: data, followsInstall: follows)
}

private let witcherKey = "Software\\CD Projekt Red\\The Witcher"
private let installFolder = value(.machine, witcherKey, "InstallFolder", .string("C:\\GOG Games\\The Witcher"), follows: true)
private let installed = value(.machine, witcherKey, "IsDjinniInstalled", .dword(1))
/// The same game after its folder was renamed.
private let moved = value(.machine, witcherKey, "InstallFolder", .string("C:\\GOG Games\\The Witcher (GOG)"), follows: true)
private let base = "WINE REGISTRY Version 2\n;; All keys relative to \\\\Machine\n\n#arch=win64\n\n[Software\\\\Existing] 1700000000\n\"a\"=\"1\"\n\n"

@Suite("GOG registry: the lines")
struct GOGRegistryLineTests {
    @Test("a value's line: names quoted, backslashes doubled, a dword in eight hex digits, @ for the default value, non-ASCII as \\x and four digits")
    func lines() {
        #expect(BCDGOGRegistry.line(installFolder) == "\"InstallFolder\"=\"C:\\\\GOG Games\\\\The Witcher\"")
        #expect(BCDGOGRegistry.line(value(.machine, "Software\\X", "Flag", .dword(1))) == "\"Flag\"=dword:00000001")
        #expect(BCDGOGRegistry.line(value(.machine, "Software\\X", "", .string("hello"))) == "@=\"hello\"")
        #expect(BCDGOGRegistry.line(value(.user, "Software\\X", "N\"q", .string("a\"b\u{00e9}"))) == "\"N\\\"q\"=\"a\\\"b\\x00e9\"")
    }

    @Test("HKLM\\Software goes into both registry views; HKCU and a Wow6432Node key have one")
    func views() {
        #expect(BCDGOGRegistry.views(installFolder) == [witcherKey, "Software\\Wow6432Node\\CD Projekt Red\\The Witcher"])
        #expect(BCDGOGRegistry.views(value(.user, "Software\\Y", "n", .dword(2))) == ["Software\\Y"])
        #expect(BCDGOGRegistry.views(value(.machine, "Software\\Wow6432Node\\Y", "n", .dword(2))) == ["Software\\Wow6432Node\\Y"])
    }
}

@Suite("GOG registry: the text")
struct GOGRegistryTextTests {
    /// The registry after the game's first start.
    private let first = BCDGOGRegistry.write([installFolder, installed], in: base, now: 1_800_000_000)

    @Test("a missing key gets a section with the values, in both views, after the file's own text")
    func missingKey() {
        #expect(first.outcome.written == 4)
        #expect(first.outcome.present == 0)
        #expect(first.outcome.followed == 0)
        #expect(first.text.contains("[Software\\\\CD Projekt Red\\\\The Witcher] 1800000000\n\"InstallFolder\"=\"C:\\\\GOG Games\\\\The Witcher\"\n\"IsDjinniInstalled\"=dword:00000001"))
        #expect(first.text.contains("[Software\\\\Wow6432Node\\\\CD Projekt Red\\\\The Witcher] 1800000000"))
        #expect(first.text.hasPrefix(base.trimmingCharacters(in: .newlines)))
    }

    @Test("a second run writes nothing: every value is there")
    func again() {
        let second = BCDGOGRegistry.write([installFolder, installed], in: first.text, now: 1_800_000_001)
        #expect(second.outcome.written == 0)
        #expect(second.outcome.present == 4)
        #expect(second.text == first.text)
    }

    @Test("a value added to an existing key goes inside its section")
    func existingKey() {
        let withKey = base + "[Software\\\\CD Projekt Red\\\\The Witcher] 1700000000\n\"Language\"=\"3\"\n\n[Software\\\\Other] 1700000000\n\"z\"=\"1\"\n"
        var still = installFolder
        still.followsInstall = false
        let into = BCDGOGRegistry.write([still], in: withKey, now: 5)
        #expect(into.text.contains("[Software\\\\CD Projekt Red\\\\The Witcher] 1700000000\n\"Language\"=\"3\"\n\"InstallFolder\"=\"C:\\\\GOG Games\\\\The Witcher\"\n\n[Software\\\\Other]"))
    }

    @Test("a string that follows the folder is rewritten in both views when the folder moved")
    func follows() {
        let stale = BCDGOGRegistry.write([moved], in: first.text, now: 9)
        #expect(stale.outcome.followed == 2)
        #expect(stale.outcome.written == 2)
        #expect(stale.text.contains("\"InstallFolder\"=\"C:\\\\GOG Games\\\\The Witcher (GOG)\""))
        #expect(!stale.text.contains("\"InstallFolder\"=\"C:\\\\GOG Games\\\\The Witcher\""))
    }

    @Test("a value the prefix has stays as it is (a game or its launcher may have changed it)")
    func kept() {
        let kept = BCDGOGRegistry.write([value(.machine, witcherKey, "InstallFolder", .string("D:\\elsewhere")),
                                         value(.machine, witcherKey, "IsDjinniInstalled", .dword(0))], in: first.text, now: 9)
        #expect(kept.text == first.text)
        #expect(kept.outcome.written == 0)
        #expect(kept.outcome.present == 4)
    }

    @Test("an HKCU value has one view")
    func user() {
        let user = BCDGOGRegistry.write([value(.user, witcherKey, "Exe", .string("C:\\x"))], in: base, now: 7)
        #expect(user.outcome.written == 1)
        #expect(!user.text.contains("Wow6432Node"))
    }

    @Test("no values: the text is returned as it came")
    func nothing() {
        #expect(BCDGOGRegistry.write([], in: base, now: 1).text == base)
    }

    @Test("a default value is written as @ and recognised as there")
    func defaultValue() {
        let written = BCDGOGRegistry.write([value(.user, "Software\\Z", "", .string("d"))], in: base, now: 7)
        #expect(written.text.contains("[Software\\\\Z] 7\n@=\"d\""))
        #expect(BCDGOGRegistry.write([value(.user, "Software\\Z", "", .string("e"))], in: written.text, now: 8).outcome.present == 1)
    }

    @Test("a sub-key's section is not the key's section")
    func subKey() {
        let near = base + "[Software\\\\CD Projekt Red\\\\The Witcher\\\\Sub] 1\n\"InstallFolder\"=\"sub\"\n"
        #expect(BCDGOGRegistry.write([moved], in: near, now: 3).outcome.present == 0)
    }
}

@Suite("GOG registry: the prefix's files")
struct GOGRegistryFileTests {
    private let prefix: TemporaryFolder
    private let both = [installFolder, value(.user, witcherKey, "Exe", .string("C:\\x"))]

    init() throws { prefix = try TemporaryFolder() }

    private func text(_ name: String) -> String? { try? String(contentsOf: prefix.url.appendingPathComponent(name), encoding: .utf8) }

    private func writeRegistry() throws {
        try prefix.write(base, to: "system.reg")
        try prefix.write(base, to: "user.reg")
    }

    @Test("HKLM goes into system.reg, HKCU into user.reg, and the first-time backup is the file as it was")
    func apply() throws {
        try writeRegistry()
        let applied = try BCDGOGRegistry.apply(both, prefix: prefix.url, now: Date(timeIntervalSince1970: 1_800_000_000))
        #expect(applied.written == 3)
        #expect(text("system.reg")?.contains("InstallFolder") == true)
        #expect(text("user.reg")?.contains("\"Exe\"") == true)
        #expect(text("user.reg")?.contains("InstallFolder") == false)
        #expect(text("system.reg.bcd-bak") == base)
    }

    @Test("a second start writes nothing more, and a later change keeps the first backup")
    func again() throws {
        try writeRegistry()
        _ = try BCDGOGRegistry.apply(both, prefix: prefix.url)
        let again = try BCDGOGRegistry.apply(both, prefix: prefix.url)
        #expect(again.written == 0)
        #expect(again.present == 3)
        try prefix.write("x", to: "system.reg.bcd-bak")
        #expect(try BCDGOGRegistry.apply([moved], prefix: prefix.url).followed == 2)
        #expect(text("system.reg.bcd-bak") == "x")
    }

    @Test("a prefix with no registry file yet: reported, nothing created")
    func missing() throws {
        #expect(try BCDGOGRegistry.apply(both, prefix: prefix.url).missingFile)
        #expect(text("system.reg") == nil)
    }

    @Test("a file that is not Wine's registry is left as it is")
    func notWine() throws {
        try prefix.write("not wine", to: "system.reg")
        #expect(try BCDGOGRegistry.apply([installFolder], prefix: prefix.url).notWine)
        #expect(text("system.reg") == "not wine")
    }
}

@Suite("GOG registry: the scripts in a game's folder")
struct GOGRegistryPreparedTests {
    private let game: TemporaryFolder

    init() throws { game = try TemporaryFolder() }

    @Test("the readable scripts' values, the unreadable one counted, the actions left out named by kind; the log line holds no key, value or path")
    func prepared() throws {
        try game.write(#"{ "actions": [ { "install": { "action": "Execute", "arguments": { "argument": "", "executable": "galaxy_the_witcher_enhanced_edition_2.1.0.15.exe", "runAsAdmin": true, "workingDir": "" } }, "languages": ["*"], "name": "Install the game" } ], "productId": "1207658924" }"#,
                       to: "goggame-1207658924.script")
        try game.write(#"{ "productId": "2", "actions": [ { "name": "a", "install": { "action": "setRegistry", "arguments": { "root": "HKLM", "subkey": "Software\\Acme", "valueName": "Path", "valueData": "{app}", "valueType": "string" } } }, { "name": "b", "install": { "action": "setIni", "arguments": {} } }, { "name": "c", "install": { "action": "savePath", "arguments": {} } } ] }"#,
                       to: "GOGGAME-2.SCRIPT")
        try game.write("not json", to: "goggame-3.script")
        try game.write("{}", to: "goggame-3.info")
        let prepared = BCDGOGRegistry.prepared(folder: game.url, windowsFolder: "C:\\GOG Games\\Game", language: "en-US")
        #expect(prepared.scripts == 2)
        #expect(prepared.unreadable == 1)
        #expect(prepared.values.count == 5)
        #expect(prepared.values.contains { $0.name == "InstallFolder" && $0.data == .string("C:\\GOG Games\\Game") })
        #expect(prepared.values.contains { $0.name == "Path" && $0.data == .string("C:\\GOG Games\\Game") })
        #expect(prepared.leftOut == ["setini", "savepath"])
        let line = BCDGOGRegistry.logLine(product: "2", prepared: prepared, outcome: BCDGOGRegistry.Outcome(written: 10, followed: 1, present: 2))
        #expect(line == "[gog-script] product=2 scripts=2 unreadable=1 values=5 written=10 followed=1 present=2 left-out=setini,savepath")
    }

    @Test("a folder without a script: nothing")
    func none() {
        #expect(BCDGOGRegistry.prepared(folder: game.url.appendingPathComponent("none"), windowsFolder: "C:\\x", language: "en-US") == BCDGOGRegistry.Prepared())
    }
}

@Suite("GOG registry: when a start writes")
struct GOGRegistryAppliesTests {
    @Test("no switch: only a game installed with the script in mind; on: every game; off: none", arguments: [
        (true, nil, true), (nil, nil, false), (false, nil, false), (nil, true, true), (false, true, true), (true, false, false),
    ] as [(Bool?, Bool?, Bool)])
    func applies(scripts: Bool?, choice: Bool?, writes: Bool) {
        #expect(BCDGOGRegistry.applies(scripts: scripts, switch: choice) == writes)
    }

    @Test("the record's script mark survives the file; a record from before has none and writes none")
    func record() throws {
        var record = BCDGOGInstallRecord(productID: "1", title: "T", buildID: "1", versionName: "1", language: "en-US", root: BCDInstallRoot(drive: "C", folder: "GOG Games"),
                                         folder: "T", bytes: 1, depots: [], dependencies: [], supportFiles: 0, play: nil, entryID: nil,
                                         installed: Date(timeIntervalSince1970: 0))
        let old = try JSONEncoder().encode(record)
        #expect(record.scripts == nil)
        #expect(!String(decoding: old, as: UTF8.self).contains("scripts"))
        #expect(try JSONDecoder().decode(BCDGOGInstallRecord.self, from: old).scripts == nil)
        record.scripts = true
        #expect(try JSONDecoder().decode(BCDGOGInstallRecord.self, from: JSONEncoder().encode(record)).scripts == true)
    }
}

@Suite("GOG support files in a plan")
struct GOGSupportFileTests {
    private static func chunk(_ n: Int, size: Int64 = 100) -> [String: Any] {
        ["md5": String(format: "%032x", n), "size": size, "compressedMd5": String(format: "%032x", n + 1000), "compressedSize": size / 2]
    }

    private let items: [[String: Any]] = [
        ["type": "DepotFile", "path": "Bin\\Game.exe", "chunks": [chunk(1)]],
        ["type": "DepotFile", "path": "support\\goggame-1207658924.script", "chunks": [chunk(2, size: 40)], "flags": ["support"]],
        ["type": "DepotFile", "path": "app\\dosbox_game.conf", "chunks": [chunk(3, size: 30)], "flags": ["support"]],
        ["type": "DepotFile", "path": "app\\Sub\\other.conf", "chunks": [chunk(4, size: 20)], "flags": ["support"]],
        ["type": "DepotFile", "path": "app\\bin\\game.exe", "chunks": [chunk(5, size: 20)], "flags": ["support"]],
        ["type": "DepotFile", "path": "setup_game.exe", "chunks": [chunk(6)], "flags": ["support", "executable"]],
        ["type": "DepotFile", "path": "app\\broken.conf", "chunks": [["md5": "nothex"]], "flags": ["support"]],
        ["type": "DepotFile", "path": "goggame-2.script", "chunks": [], "flags": ["support"]],
    ]

    private func builder() throws -> BCDContentPlanBuilder {
        try BCDContentPlanBuilder(key: .init(store: "gog", id: "1207658924"), title: "T", version: "1", folder: "Game")
    }

    @Test("the script goes to the root and the app/ files below it, after every depot; the setup program, an unreadable file and a script without chunks are left out")
    func added() throws {
        var builder = try builder()
        let added = try BCDGOGContent.add(depot: ["depot": ["items": items]], product: "1207658924", to: &builder, containers: false)
        #expect(added.files == 1)
        #expect(added.support == 3)
        #expect(added.scripts == 1)
        #expect(added.appFiles == 3)
        // Kept support files are not in the plan until every depot is in.
        #expect(!builder.hasFile("goggame-1207658924.script"))
        #expect(!builder.hasFile("dosbox_game.conf"))
        // app/bin/game.exe is the game's own Bin/Game.exe (any letter case) and stays out.
        let result = BCDGOGContent.addSupportFiles(added.kept, to: &builder)
        #expect(result.scripts == 1)
        #expect(result.app == 2)
        #expect(result.skipped == 1)
        let plan = try builder.build()
        #expect(plan.files.map(\.path) == ["Bin/Game.exe", "goggame-1207658924.script", "dosbox_game.conf", "Sub/other.conf"])
        #expect(plan.files[1].size == 40)
        // hasFile ignores letter case and refuses unsafe paths.
        #expect(builder.hasFile("GOGGAME-1207658924.SCRIPT"))
        #expect(builder.hasFile("Bin\\GAME.EXE"))
        #expect(!builder.hasFile("nothing.txt"))
        #expect(!builder.hasFile("../x"))
    }

    @Test("an app/ file never replaces the game's own file of the same name (any letter case)")
    func ownFile() throws {
        var builder = try builder()
        let own: [String: Any] = ["type": "DepotFile", "path": "Dosbox_Game.conf", "chunks": [Self.chunk(9)]]
        let added = try BCDGOGContent.add(depot: ["depot": ["items": items + [own]]], product: "1207658924", to: &builder, containers: false)
        let result = BCDGOGContent.addSupportFiles(added.kept, to: &builder)
        #expect(result.app == 1)
        #expect(result.skipped == 2)
        let paths = try builder.build().files.map(\.path)
        #expect(paths.contains("Dosbox_Game.conf"))
        #expect(!paths.contains("dosbox_game.conf"))
    }

    @Test("what is kept: the script by name, app/ by its first folder, nothing else")
    func kept() {
        #expect(BCDGOGContent.supportKept("support\\goggame-5.script") == .script("goggame-5.script"))
        #expect(BCDGOGContent.supportKept("GOGGAME-5.SCRIPT") == .script("GOGGAME-5.SCRIPT"))
        #expect(BCDGOGContent.supportKept("App/a/b.conf") == .app("a/b.conf"))
        #expect(BCDGOGContent.supportKept("app") == nil)
        #expect(BCDGOGContent.supportKept("setup.exe") == nil)
        #expect(BCDGOGContent.supportKept("goggame-5.info") == nil)
    }
}
