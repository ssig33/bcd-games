// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright 2026 Madeira contributors
// Madeira Converter Exception: see LICENSE-EXCEPTION.md
// Modified for bcd-games, 2026-12-26: Madeira's check-gog-install-script.py (pull request #551) as Swift tests. See THIRD-PARTY-NOTICES.md.
//
// GOG's install scripts (app/Madeira/BCDGOG/GOGInstallScript.swift): reading one, the registry values it asks for, and the scripts of a
// folder. Synthetic data.
import Foundation
import Testing
@testable import MadeiraCore

private let folder = "C:\\GOG Games\\The Witcher Enhanced Edition"

@Suite("GOG install script: The Witcher's shape")
struct GOGInstallScriptTests {
    /// The shape of The Witcher: Enhanced Edition's script (values as GOG's installer writes them).
    private static let witcher = """
    \u{FEFF}{ "productId": "1207658924", "actions": [
     { "name": "setRegistry", "install": { "action": "setRegistry", "arguments": {
       "root": "HKEY_LOCAL_MACHINE", "subkey": "Software/CD Projekt Red/The Witcher", "valueName": "InstallFolder", "valueData": "{app}", "valueType": "string" } } },
     { "name": "setRegistry", "install": { "action": "setRegistry", "arguments": {
       "root": "HKEY_LOCAL_MACHINE", "subkey": "Software\\\\CD Projekt Red\\\\The Witcher", "valueName": "IsDjinniInstalled", "valueData": 1, "valueType": "dword" } } },
     { "name": "setRegistry", "languages": ["en-US"], "install": { "action": "setRegistry", "arguments": {
       "root": "HKLM", "subkey": "Software\\\\CD Projekt Red\\\\The Witcher", "valueName": "Language", "valueData": "3", "valueType": "string" } } },
     { "name": "setRegistry", "languages": ["de-DE"], "install": { "action": "setRegistry", "arguments": {
       "root": "HKLM", "subkey": "Software\\\\CD Projekt Red\\\\The Witcher", "valueName": "Language", "valueData": "1", "valueType": "string" } } },
     { "name": "setRegistry", "install": { "action": "setRegistry", "arguments": {
       "root": "HKEY_CURRENT_USER", "subkey": "Software\\\\CD Projekt Red\\\\The Witcher", "valueName": "Exe", "valueData": "{app}/System/witcher.exe", "valueType": "string" } } },
     { "name": "setRegistry", "osBitness": ["32"], "install": { "action": "setRegistry", "arguments": {
       "root": "HKLM", "subkey": "Software\\\\Only32", "valueName": "x", "valueData": "1", "valueType": "string" } } },
     { "name": "setRegistry", "install": { "action": "setRegistry", "arguments": {
       "root": "HKLM", "subkey": "Software\\\\GOG.com\\\\Games\\\\1207658924", "saveGameData": true } } },
     { "name": "setRegistry", "install": { "action": "setRegistry", "arguments": {
       "root": "HKLM", "subkey": "Software\\\\X", "valueName": "Docs", "valueData": "{userdocs}/Witcher", "valueType": "string" } } },
     { "name": "savePath", "install": { "action": "savePath", "arguments": { "type": "folder" } } },
     { "name": "setRegistry", "install": { "action": "setRegistry", "arguments": {
       "root": "HKEY_CLASSES_ROOT", "subkey": "x", "valueName": "y", "valueData": "z" } } }
    ]}
    """

    private let script: GOGInstallScript
    private let plan: GOGInstallScript.Plan

    init() throws {
        script = try #require(GOGInstallScript.parse(Data(Self.witcher.utf8)))
        plan = script.plan(folder: folder, language: "en-US")
    }

    private func value(_ name: String) -> GOGInstallScript.Value? { plan.values.first { $0.name == name } }

    @Test("product and actions are read, a BOM skipped")
    func parse() {
        #expect(script.productID == "1207658924")
        #expect(script.actions.count == 10)
    }

    @Test("InstallFolder: {app}, a / subkey as \\, follows the folder")
    func installFolder() {
        #expect(value("InstallFolder") == .init(root: .machine, key: "Software\\CD Projekt Red\\The Witcher", name: "InstallFolder",
                                                data: .string(folder), followsInstall: true))
    }

    @Test("a dword from a JSON number")
    func dword() {
        #expect(value("IsDjinniInstalled")?.data == .dword(1))
        #expect(value("IsDjinniInstalled")?.followsInstall == false)
    }

    @Test("HKCU, and an {app}/ path as \\")
    func user() {
        #expect(value("Exe") == .init(root: .user, key: "Software\\CD Projekt Red\\The Witcher", name: "Exe",
                                      data: .string(folder + "\\System\\witcher.exe"), followsInstall: true))
    }

    @Test("only the installed language's action is taken")
    func language() {
        #expect(value("Language")?.data == .string("3"))
        let german = script.plan(folder: folder, language: "de-DE")
        #expect(german.values.first { $0.name == "Language" }?.data == .string("1"))
    }

    @Test("left out: a 32-bit-only action, an unknown placeholder, savePath, another root; all but the first are noted")
    func leftOut() {
        #expect(value("x") == nil)
        #expect(value("Docs") == nil)
        #expect(plan.notes.contains { $0.contains("unknown placeholder") })
        #expect(plan.notes.contains { $0.contains("savePath left out") })
        #expect(plan.notes.contains { $0.contains("HKEY_CLASSES_ROOT") })
        #expect(plan.values.count == 4)
    }
}

@Suite("GOG install script: The Witcher's real script (GOG build 58076094395251196): one Execute, no setRegistry")
struct GOGInstallScriptExecuteTests {
    private let script: GOGInstallScript

    init() throws {
        script = try #require(GOGInstallScript.parse(Data("""
        { "actions": [ { "install": { "action": "Execute", "arguments": { "argument": "",
          "executable": "galaxy_the_witcher_enhanced_edition_2.1.0.15.exe", "runAsAdmin": true, "workingDir": "" } },
          "languages": ["*"], "name": "Install the game" } ], "productId": "1207658924" }
        """.utf8)))
    }

    @Test("the installer is replaced by the 4 values it is known to write")
    func known() {
        let plan = script.plan(folder: folder, language: "en-US")
        func value(_ name: String) -> GOGInstallScript.Value? { plan.values.first { $0.name == name } }
        #expect(plan.values.count == 4)
        #expect(value("InstallFolder") == .init(root: .machine, key: "Software\\CD Projekt Red\\The Witcher", name: "InstallFolder",
                                                data: .string(folder), followsInstall: true))
        #expect(value("IsDjinniInstalled")?.data == .dword(1))
        #expect(value("Language")?.data == .string("3"))
        #expect(value("RegionVersion")?.data == .string("US"))
        #expect(plan.notes.contains { $0.contains("replaced by its known registry values") })
    }

    @Test("an unknown product's installer is left out")
    func unknown() {
        var other = script
        other.productID = "1"
        #expect(other.plan(folder: folder, language: "en-US").values.isEmpty)
    }
}

@Suite("GOG install script: languages, names, files")
struct GOGInstallScriptFileTests {
    private let folder: TemporaryFolder

    init() throws { folder = try TemporaryFolder() }

    @Test("language matching", arguments: [("en", "en-US", true), ("*", "fr-FR", true), ("en-GB", "en-US", false)])
    func language(wanted: String, installed: String, matches: Bool) {
        #expect(GOGInstallScript.language(wanted, matches: installed) == matches)
    }

    @Test("script names, any letter case", arguments: [
        ("goggame-1207658924.script", true), ("GOGGAME-1.SCRIPT", true), ("goggame-1207658924.info", false), ("goggame-.script", false),
        ("goggame-12a.script", false),
    ])
    func names(name: String, isScript: Bool) {
        #expect(GOGInstallScript.isScriptName(name) == isScript)
    }

    @Test("not a script", arguments: ["{\"playTasks\": []}", "x"])
    func notAScript(text: String) {
        #expect(GOGInstallScript.parse(Data(text.utf8)) == nil)
    }

    @Test("the scripts at the folder's root, sorted")
    func inFolder() throws {
        for name in ["goggame-2.script", "goggame-1.script", "goggame-1.info", "readme.script"] { try folder.write("", to: name) }
        #expect(GOGInstallScript.scripts(in: folder.url).map(\.lastPathComponent) == ["goggame-1.script", "goggame-2.script"])
    }
}
