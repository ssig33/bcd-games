// SPDX-License-Identifier: GPL-3.0-only
// Copyright 2026 thebcd69 (BCD)
// BCD Material: additional terms under GPL-3.0 section 7 apply; see LICENSE-BCD.md.

// Shareable control layouts (app/Madeira/BCDControlShareCore.swift): a good file, the export read back, every refusal, a control's own
// look, names and file names.
import Foundation
import Testing
@testable import MadeiraCore

private let oldID = "6F1B5E2A-1C1D-4B7E-9C84-0A0B0C0D0E0F"

private func control(_ nx: Double = 0.5, _ ny: Double = 0.5, scale: Double = 1, action: Any = ["pad": ["_0": "A"]],
                     extra: [String: Any] = [:]) -> [String: Any] {
    var c: [String: Any] = ["id": oldID, "nx": nx, "ny": ny, "scale": scale, "action": action]
    for (k, v) in extra { c[k] = v }
    return c
}

private func file(_ controls: [Any], name: Any = "Keys", game: Any? = nil, version: Any = 1) throws -> Data {
    var root: [String: Any] = ["bcdControls": version, "name": name, "controls": controls]
    if let game { root["game"] = game }
    return try JSONSerialization.data(withJSONObject: root)
}

private func problem(_ data: Data) -> BCDControlShare.Problem? {
    if case .failure(let p) = BCDControlShare.parse(data) { return p }
    return nil
}

private func controls(_ parsed: BCDControlShare.Parsed) throws -> [[String: Any]] {
    try #require(try JSONSerialization.jsonObject(with: parsed.controlsJSON) as? [[String: Any]])
}

private func goodFile() throws -> BCDControlShare.Parsed {
    try BCDControlShare.parse(file([control(0.1, 0.8), control(0.9, 0.7, scale: 1.5, action: "mouseLeft", extra: ["padBinding": "RT"])],
                                   name: "Hollow Knight keys", game: "Hollow Knight")).get()
}

@Suite("Shared control layouts: reading and writing")
struct ControlShareFileTests {
    @Test("a good file reads: its name, its game, the number of controls")
    func good() throws {
        let parsed = try goodFile()
        #expect(parsed.name == "Hollow Knight keys")
        #expect(parsed.game == "Hollow Knight")
        #expect(parsed.count == 2)
    }

    @Test("every control gets a fresh id (two imports never share a control's id)")
    func freshIDs() throws {
        let ids = try controls(goodFile()).map { try #require($0["id"] as? String) }
        try #require(ids.count == 2)
        for id in ids {
            #expect(UUID(uuidString: id) != nil)
            #expect(id != oldID)
        }
        #expect(ids[0] != ids[1])
    }

    @Test("the rest of a control travels as it is (a field a later build adds too)")
    func rest() throws {
        let list = try controls(goodFile())
        try #require(list.count == 2)
        #expect(list[1]["padBinding"] as? String == "RT")
        #expect(list[1]["scale"] as? Double == 1.5)
    }

    @Test("an export reads back: the name made safe, the game, both controls; the file says what it is")
    func export() throws {
        let controlsJSON = try JSONSerialization.data(withJSONObject: [control(0.2, 0.3), control(0.6, 0.4, action: ["key": ["_0": 87]])])
        let exported = try BCDControlShare.export(name: "  My\nlayout\t ", game: "A Game", build: "604", controlsJSON: controlsJSON)
        let again = try BCDControlShare.parse(exported).get()
        #expect(again.name == "My layout")
        #expect(again.game == "A Game")
        #expect(again.count == 2)
        let text = String(decoding: exported, as: UTF8.self)
        #expect(text.contains("\"bcdControls\" : 1"))
        #expect(text.contains("\"app\" : \"604\""))
    }

    @Test("exporting something that is not a list of controls is refused")
    func badExport() {
        #expect(throws: (any Error).self) {
            try BCDControlShare.export(name: "x", game: nil, build: "1", controlsJSON: Data("{}".utf8))
        }
    }

    @Test("the success words say how many controls and that nothing of the player's changed")
    func added() throws {
        let words = BCDControlShare.added(try goodFile(), as: "Keys")
        #expect(words.contains("2 controls"))
        #expect(words.contains("made for Hollow Knight"))
        #expect(words.contains("your own layouts are unchanged"))
    }
}

@Suite("Shared control layouts: refusals")
struct ControlShareRefusalTests {
    @Test("not JSON, or JSON that is not an object", arguments: ["hello", "", "[1,2]"])
    func notJSON(text: String) {
        #expect(problem(Data(text.utf8)) == .notJSON)
    }

    @Test("an object without the marker is not a layout")
    func noMarker() {
        #expect(problem(Data("{\"controls\":[]}".utf8)) == .notALayoutFile)
    }

    @Test("a newer format is said to need a newer BCD; format 0 is not a layout")
    func format() throws {
        #expect(try problem(file([control()], version: 2)) == .newerVersion(2))
        #expect(try problem(file([control()], version: 0)) == .notALayoutFile)
    }

    @Test("no controls, or more than 120")
    func count() throws {
        #expect(try problem(file([])) == .noControls)
        #expect(try problem(file(Array(repeating: control(), count: 121))) == .tooMany(121))
        #expect(try problem(file(Array(repeating: control(), count: 120))) == nil)
    }

    @Test("a file over 256 KB is refused before it is read as JSON")
    func size() {
        #expect(problem(Data(count: 256 * 1024 + 1)) == .tooBig)
        #expect(BCDControlShare.maxBytes == 256 * 1024)
    }

    @Test("a control that is not an object")
    func notAnObject() throws {
        #expect(try problem(file([5])) == .badControl(0, "not an object"))
    }

    @Test("a position that is not a number, is a bool, or is out of range")
    func position() throws {
        #expect(try problem(file([control(), ["id": "x", "nx": "0.5", "ny": 0.5, "scale": 1, "action": "mouseLeft"]])) == .badControl(1, "nx is not a number"))
        #expect(try problem(file([["nx": true, "ny": 0.5, "scale": 1, "action": "a"]])) == .badControl(0, "nx is not a number"))
        #expect(try problem(file([control(2.0, 0.5)])) == .badControl(0, "nx is out of range"))
        #expect(try problem(file([control(0.5, -1)])) == .badControl(0, "ny is out of range"))
    }

    @Test("a scale that is zero, negative or huge", arguments: [0.0, -2, 50])
    func scale(value: Double) throws {
        #expect(try problem(file([control(scale: value)])) == .badControl(0, "scale is out of range"))
    }

    @Test("a control with no scale, or with no action")
    func missing() throws {
        #expect(try problem(file([["nx": 0.5, "ny": 0.5, "action": "a"]])) == .badControl(0, "scale is not a number"))
        #expect(try problem(file([["nx": 0.5, "ny": 0.5, "scale": 1]])) == .badControl(0, "no action"))
    }

    @Test("a long text, deep nesting, a long list, too many fields")
    func limits() throws {
        #expect(try problem(file([control(extra: ["padBinding": String(repeating: "x", count: 65)])])) == .badControl(0, "a text is too long"))
        var deep: Any = "x"
        for _ in 0..<8 { deep = ["a": deep] }
        #expect(try problem(file([control(extra: ["more": deep])])) == .badControl(0, "nested too deep"))
        #expect(try problem(file([control(extra: ["l": Array(repeating: 1, count: 17)])])) == .badControl(0, "a list is too long"))
        let fields = Dictionary(uniqueKeysWithValues: (0..<30).map { ("k\($0)", 1) })
        #expect(try problem(file([control(extra: fields)])) == .badControl(0, "too many fields"))
    }

    @Test("every refusal says it in words", arguments: [
        BCDControlShare.Problem.tooBig, .notJSON, .notALayoutFile, .newerVersion(3), .noControls, .tooMany(200), .badControl(2, "x"),
    ])
    func words(problem: BCDControlShare.Problem) {
        #expect(!problem.words.isEmpty)
    }
}

@Suite("Shared control layouts: a control's own look")
struct ControlShareLookTests {
    @Test("it travels as it is")
    func travels() throws {
        let data = try file([control(extra: ["face": ["shape": "rectangle", "aspect": 2, "text": "INV"]])])
        let list = try controls(BCDControlShare.parse(data).get())
        let face = try #require(list.first?["face"] as? [String: Any])
        #expect(face["shape"] as? String == "rectangle")
        #expect(face["aspect"] as? Double == 2)
        #expect(face["text"] as? String == "INV")
        #expect(face.count == 3)
    }

    @Test("one this build cannot read is passed on, not refused (the app's decoder leaves it out and the control loads)")
    func unknown() throws {
        #expect(try problem(file([control(extra: ["face": ["shape": "hexagon", "aspect": "x", "text": 5]])])) == nil)
        #expect(try problem(file([control(extra: ["face": 7])])) == nil)
    }

    @Test("words longer than a shared file allows a text are refused, as any long text is")
    func longWords() throws {
        #expect(try problem(file([control(extra: ["face": ["text": String(repeating: "W", count: 65)]])])) == .badControl(0, "a text is too long"))
        #expect(try problem(file([control(extra: ["face": ["text": String(repeating: "W", count: 64)]])])) == nil)
    }
}

@Suite("Shared control layouts: names")
struct ControlShareNameTests {
    @Test("a name is one line without control or format characters, at most 40 characters, never empty")
    func clean() {
        #expect(BCDControlShare.cleanName("a\u{0}b\u{202E}c\nd") == "abc d")
        #expect(BCDControlShare.cleanName(String(repeating: "x", count: 100)).count == 40)
        #expect(BCDControlShare.cleanName("   ") == "Shared layout")
        #expect(BCDControlShare.cleanName(" ", fallback: "") == "")
    }

    @Test("a file without a name is called Shared layout")
    func noName() throws {
        #expect(try BCDControlShare.parse(file([control()], name: 5)).get().name == "Shared layout")
    }

    @Test("a game name is kept to 80 characters and an empty one is left out")
    func game() throws {
        #expect(try BCDControlShare.parse(file([control()], game: String(repeating: "g", count: 200))).get().game?.count == 80)
        #expect(try BCDControlShare.parse(file([control()], game: "  ")).get().game == nil)
    }

    @Test("an imported name is its own when free, and 'Name (2)' when a layout has it, whatever the case", arguments: [
        ("Keys", ["Xbox controller"], "Keys"),
        ("Keys", ["keys "], "Keys (2)"),
        ("Keys", ["Keys", "Keys (2)", "KEYS (3)"], "Keys (4)"),
        ("Xbox controller", ["Xbox controller", "PC keyboard"], "Xbox controller (2)"),
    ])
    func imported(name: String, taken: [String], expected: String) {
        #expect(BCDControlShare.importName(name, taken: taken) == expected)
    }

    @Test("the suffix never pushes the name past 40 characters")
    func suffix() {
        let long = String(repeating: "n", count: 40)
        #expect(BCDControlShare.importName(long, taken: [long]).count <= 40)
    }

    @Test("a file name is safe: no slash, no dots at the ends, the suffix is .bcd-controls.json")
    func fileName() {
        #expect(BCDControlShare.fileName(for: "../etc/passwd") == "---etc-passwd.bcd-controls.json")
        #expect(BCDControlShare.fileName(for: "Keys 1") == "Keys 1.bcd-controls.json")
        #expect(BCDControlShare.fileName(for: "...").hasSuffix(".bcd-controls.json"))
        #expect(!BCDControlShare.fileName(for: "a/b").contains("/"))
    }
}
