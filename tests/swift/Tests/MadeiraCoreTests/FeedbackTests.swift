// SPDX-License-Identifier: GPL-3.0-only
// Copyright 2026 thebcd69 (BCD)
// BCD Material: additional terms under GPL-3.0 section 7 apply; see LICENSE-BCD.md.

// Settings > Feedback (app/Madeira/FeedbackUploadCore.swift), what a message is made of: the person's words keep every character but
// control characters, the body has no other field than the six, a device name never travels as the model, the limits hold.
import Foundation
import Testing
@testable import MadeiraCore

private typealias F = FeedbackCore

@Suite("Feedback: the person's words")
struct FeedbackWordsTests {
    @Test("clean: CR LF and CR are one line break, a tab a space, other control characters go, the ends are trimmed")
    func controlCharacters() {
        #expect(F.clean("  hello\r\nworld\rtab\there\u{7}\u{1b}[0m\u{7f}\u{85}end \n") == "hello\nworld\ntab here[0mend")
    }

    @Test("clean: keeps every character (an e-mail, an address, a path, a name stay)", arguments: [
        "Ali's iPhone crashes: write to ali@example.com, from 192.168.1.5, in /Users/ali/Desktop/BCD",
        "Très bien: äöüßéèç ÄÖÜÉÈÇ, ça gèle au démarrage",
        "emoji \u{1F600} and a family \u{1F468}\u{200D}\u{1F469}\u{200D}\u{1F467} and \u{FB01}",
        "two  spaces\tinside",
        "line one\n\nline three",
        "C:\\Users\\steamuser\\x and 76561198012345678",
        "東京 and العربية and \u{202E}bidi\u{202C}",
    ])
    func kept(text: String) {
        #expect(F.clean(text) == text.replacingOccurrences(of: "\t", with: " "))
    }

    @Test("clean: control characters alone are nothing")
    func nothing() {
        #expect(F.clean("\u{7}\u{1b}  \n\t") == "")
    }

    @Test("count: characters are Unicode scalars, as the intake counts them")
    func count() {
        #expect(F.count("a\u{1F600}b") == 3)
        #expect(F.count(String(repeating: "\u{1F600}", count: 4000)) == F.maxCharacters)
    }

    @Test("limited: cut at 4000, short text untouched")
    func limited() {
        #expect(F.count(F.limited(String(repeating: "x", count: 5000))) == F.maxCharacters)
        #expect(F.limited("short") == "short")
    }

    @Test("firstLine: the first line that says something, 80 characters at most")
    func firstLine() {
        #expect(F.firstLine("\n\n  First line here \nsecond") == "First line here")
        #expect(F.firstLine(String(repeating: "y", count: 200)).count == 80)
        #expect(F.firstLine("   ") == "")
    }
}

@Suite("Feedback: the facts beside the words")
struct FeedbackFactsTests {
    @Test("model: an identifier stays, a device's name or anything else is unknown", arguments: [
        ("iPhone14,2", "iPhone14,2"), ("iPad13,18", "iPad13,18"), ("Ali's iPhone", "unknown"), ("Ali", "unknown"), ("arm64", "unknown"),
        ("", "unknown"),
    ])
    func model(machine: String, expected: String) {
        #expect(F.model(machine) == expected)
    }

    @Test("build: the number, or 0", arguments: [("570", "570"), ("", "0"), ("5 70", "0"), (String(repeating: "9", count: 21), "0")])
    func build(raw: String, expected: String) {
        #expect(F.build(raw) == expected)
    }

    @Test("log codes are Send Log's",
          arguments: [("K7Q2MX", true), ("k7q2mx", false), ("K7Q2M", false), ("K7Q2MU", false), ("K7Q2MX ", false)])
    func logCode(code: String, expected: Bool) {
        #expect(F.isLogCode(code) == expected)
    }
}

@Suite("Feedback: the body")
struct FeedbackBodyTests {
    private func fields(_ body: Data) throws -> [String: String] {
        try #require(JSONSerialization.jsonObject(with: body) as? [String: String])
    }

    @Test("kind, text, build, ios, model and nothing else")
    func fiveFields() throws {
        let f = try fields(F.body(kind: "bug", text: "  It crashes.\r\n", build: "570", ios: "18.1.0", model: "iPhone14,2"))
        #expect(f == ["kind": "bug", "text": "It crashes.", "build": "570", "ios": "18.1.0", "model": "iPhone14,2"])
    }

    @Test("the log's code, when there is one")
    func withLog() throws {
        let f = try fields(F.body(kind: "idea", text: "x", build: "570", ios: "18", model: "iPad13,4", log: "K7Q2MX"))
        #expect(Set(f.keys) == ["kind", "text", "build", "ios", "model", "log"])
        #expect(f["log"] == "K7Q2MX")
    }

    @Test("something that is not a log code is left out")
    func badLog() throws {
        #expect(try fields(F.body(kind: "idea", text: "x", build: "570", ios: "18", model: "iPad13,4", log: "not a code"))["log"] == nil)
    }

    @Test("a device's name never travels as the model")
    func deviceName() throws {
        #expect(try fields(F.body(kind: "other", text: "x", build: "570", ios: "18", model: "Ali's iPhone"))["model"] == "unknown")
    }

    @Test("nothing to say, a kind other than bug, idea, other, and 4001 characters are refused", arguments: [
        ("bug", " \n\u{7}", FeedbackCore.Problem.empty), ("crash", "x", .badKind), ("bug", String(repeating: "x", count: 4001), .tooLong),
    ])
    func refused(kind: String, text: String, problem: FeedbackCore.Problem) {
        #expect(throws: problem) { try F.body(kind: kind, text: text, build: "1", ios: "18", model: "iPhone14,2") }
    }

    @Test("4000 emoji (16 KB), accented letters or plain characters fit the 20 KB the intake takes", arguments: ["\u{1F600}", "é", "x"])
    func fits(character: String) throws {
        let body = try F.body(kind: "bug", text: String(repeating: character, count: 4000), build: "1", ios: "18", model: "iPhone14,2")
        #expect(body.count <= F.maxBody)
        #expect(try fields(body)["text"]?.count == 4000)
    }

    @Test("slashes are not escaped")
    func slashes() throws {
        let body = try F.body(kind: "bug", text: "see https://example.com/a/b", build: "1", ios: "18", model: "iPhone14,2")
        #expect(try #require(String(data: body, encoding: .utf8)).contains("https://example.com/a/b"))
    }
}
