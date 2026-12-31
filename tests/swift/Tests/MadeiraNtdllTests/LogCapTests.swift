// SPDX-License-Identifier: GPL-3.0-only
// Copyright 2026 thebcd69 (BCD)
// BCD Material: additional terms under GPL-3.0 section 7 apply; see LICENSE-BCD.md.

// Two kinds of log lines that are counted and capped (Sources/MadeiraNtdll). The counts last as long as the process, so each test has one
// of its own.
import Foundation
import MadeiraNtdll
import Testing

private func exceptionLine(_ thread: String, _ stage: String = "pre") -> String {
    thread + ":err:seh:prepare_exception_arm64ec [rtcs] \(stage): code=c0000005 addr=0000000133BED10C armPc=0000000133BED10C "
        + "ecRip=0000000133BED10C rtcs=000000015638CD60 insim=1\n"
}

/// Which of `count` copies of a line are written at that second.
private func written(_ line: String, _ count: Int = 1, second: Int64) -> [Bool] {
    (0..<count).map { _ in rtcs_admit(line, UInt32(line.utf8.count), second) == 1 }
}

private func capNotes(_ standardError: [UInt8]) -> [Substring] {
    String(decoding: standardError, as: UTF8.self).split(separator: "\n").filter { $0.contains("[rtcs-cap]") }
}

/// "[rtcs] pre", one line per exception: a self-modifying launcher (RockstarService) faults 150 to 1000 times a second, and that line was
/// half of the session's log.
struct ExceptionLineCapTests {
    @Test func tenASecondForEachThreadAndOneNoteOfTheRest() async throws {
        let result = try await #require(processExitsWith: .success, observing: [\.standardErrorContent]) {
            unsetenv("MADEIRA_RTCS_LOG")
            #expect(written(exceptionLine("00f4"), 300, second: 5) == (0..<300).map { $0 < 10 })
            #expect(written(exceptionLine("0420"), 3, second: 5) == [true, true, true], "another thread has its own ten")
            #expect(!written(exceptionLine("00f4", "post"), 50, second: 5).contains(false), "another line")
            #expect(!written("00f4:err:seh:dispatch_exception [ki-path] code=c0000005 ctx=0 -> direct dispatch\n", 50, second: 5).contains(false))
            #expect(written(exceptionLine("00f4"), 300, second: 6) == (0..<300).map { $0 < 10 }, "the next second")
        }
        let notes = capNotes(result.standardErrorContent)
        #expect(notes.count == 1)
        #expect(notes.first?.contains("290 '[rtcs] pre' lines left out since the last note") == true)
        #expect(notes.first?.contains("(304 seen, 290 left out; 10 per second per thread kept;") == true, "303 and the line that prints the note")
    }

    @Test(arguments: [(nil, 10), ("", 10), ("0", 0), ("25", 25), ("lots", 10), ("-3", 10)] as [(String?, Int)])
    func theSwitchSetsTheNumber(value: String?, kept: Int) async {
        await #expect(processExitsWith: .success) { [value = value as String?, kept = kept as Int] in
            if let value { setenv("MADEIRA_RTCS_LOG", value, 1) } else { unsetenv("MADEIRA_RTCS_LOG") }
            #expect(written(exceptionLine("00f4"), 300, second: 5).filter { $0 }.count == kept)
        }
    }

    @Test func allKeepsEveryLineWithoutANote() async throws {
        let result = try await #require(processExitsWith: .success, observing: [\.standardErrorContent]) {
            setenv("MADEIRA_RTCS_LOG", "all", 1)
            #expect(!written(exceptionLine("00f4"), 300, second: 5).contains(false))
            #expect(!written(exceptionLine("00f4"), 300, second: 6).contains(false))
        }
        #expect(capNotes(result.standardErrorContent).isEmpty)
    }

    @Test func onlyALineThatStartsWithTheTagIsCounted() async {
        await #expect(processExitsWith: .success) {
            setenv("MADEIRA_RTCS_LOG", "0", 1)
            #expect(written("[rtcs] pre: x\n", second: 5) == [false])
            #expect(written("[rtcs] pre\n", second: 5) == [true], "cut short")
            #expect(written("x\n", second: 5) == [true])
            #expect(written(String(repeating: "y", count: 200) + " [rtcs] pre: \n", second: 5) == [true], "far into a long line")
        }
    }
}

/// The hits of the calls that print, for `count` calls with one operation, name and status.
private func printedHits(_ operation: String, _ name: String, _ status: UInt32, _ count: Int) -> [UInt32] {
    (0..<count).compactMap { _ in
        var hits: UInt32 = 0, line: UInt32 = 0
        return map_name_take(operation, name, status, &hits, &line) == 1 ? hits : nil
    }
}

/// "[map-name]", the named sections a process creates or opens: the Rockstar Launcher shares a block with its service, and the log of a
/// failing run named no section.
struct SectionNameLogTests {
    private func ascii(_ name: [UInt16]) -> String {
        var out = [CChar](repeating: 1, count: 104)
        let length = map_name_ascii(name, name.count * 2, &out, out.count)
        #expect(out[length] == 0)
        return String(decoding: out[..<length].map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }

    @Test func aNameIsPrintableASCII() {
        let name = #"\Sessions\1\BaseNamedObjects\Global\RockstarShared"#
        #expect(ascii(Array(name.utf16)) == name)
        #expect(ascii(Array("\\S\u{3b1}\u{7}ions\u{7f}".utf16)) == "\\S??ions?")
        #expect(ascii([]) == "")
    }

    @Test func aLongNameKeepsItsEnd() {
        let name = (0..<300).map { UInt16(97 + $0 % 26) }
        #expect(ascii(name) == String(decoding: name.suffix(103), as: UTF16.self))
    }

    @Test func anEntryPrintsAtItsFirstPowersOfTwo() async {
        await #expect(processExitsWith: .success) {
            #expect(printedHits("open", #"\x\name"#, 0xc000_0034, 40) == [1, 2, 4, 8, 16])
            #expect(printedHits("open", #"\x\name"#, 0, 1) == [1], "another status")
            #expect(printedHits("create", #"\x\name"#, 0xc000_0034, 1) == [1], "another operation")
            #expect(printedHits("open", #"\x\other"#, 0xc000_0034, 1) == [1], "another name")
            var hits: UInt32 = 0, line: UInt32 = 0
            #expect(map_name_take("open", #"\x\last"#, 0, &hits, &line) == 1)
            #expect(line == 9, "eight lines before it")
        }
    }

    @Test func theTableHolds160Entries() async {
        await #expect(processExitsWith: .success) {
            let printed = (0..<300).filter { printedHits("create", "\\n\($0)", 0, 1) == [1] }
            #expect(printed == Array(0..<160))
        }
    }

    @Test func atMost160Lines() async {
        await #expect(processExitsWith: .success) {
            let lines = (0..<40).map { printedHits("create", "\\n\($0)", 0, 16).count }
            #expect(lines == [Int](repeating: 5, count: 32) + [Int](repeating: 0, count: 8))
        }
    }
}
