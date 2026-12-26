// SPDX-License-Identifier: GPL-3.0-only
// Copyright 2026 thebcd69 (BCD)
// BCD Material: additional terms under GPL-3.0 section 7 apply; see LICENSE-BCD.md.

// What a session leaves behind (app/Madeira/BCDSessionCore.swift): the [session] summary line and its reading back (by auto-tune's log
// scanner too, AutoTuneCore.swift), the open-session marker and the one question after a session that closed unexpectedly, the
// screenshot's rules, and the previous run's last lines.
import CoreGraphics
import Foundation
import Testing
@testable import MadeiraCore

private func near(_ a: Double?, _ b: Double) -> Bool { a.map { abs($0 - b) < 0.01 } ?? false }

private func sample(_ change: (inout BCDSessionSummary) -> Void = { _ in }) -> BCDSessionSummary {
    var s = BCDSessionSummary()
    s.game = "Hollow Knight"
    s.lengthSeconds = 1234
    s.playSeconds = 1180.4
    s.frames = 71234
    s.activeSeconds = 1213.2
    s.p99Ms = 24.3
    s.p999Ms = 44.4
    s.worstMs = 215
    s.stalls = 2
    s.stallSeconds = 14.2
    s.peakMB = 3412
    s.limitMB = 5800
    s.thermalPeak = 1
    s.lowPowerSeen = false
    s.api = "D3D11 64"
    s.renderSize = "1408x648"
    s.upscale = "2"
    s.cap = 60
    change(&s)
    return s
}

@Suite("Session record: the summary line")
struct SessionSummaryTests {
    private let line = sample().line()

    @Test("one line, the [session] tag first, the game's name last (it may have spaces)")
    func shape() {
        #expect(line.hasPrefix("[session] length=1234s "))
        #expect(!line.contains("\n"))
        #expect(line.hasSuffix(" game=Hollow Knight"))
    }

    @Test("the numbers: play, frames, average, the two lows, the worst frame, the stalls, the peak, the heat, the pipeline", arguments: [
        "play=1180s", "frames=71234", "avg=58.7", "low1=41.2", "low01=22.5", "worst=215ms", "stalls=2/14s", "peak=3412MB", "limit=5800MB",
        "thermal=fair", "lpm=0", "api=D3D11/64", "res=1408x648", "mfx=2", "cap=60",
    ])
    func numbers(field: String) {
        #expect(line.contains(" " + field + " "))
    }

    @Test("the average is frames over the time between stalls (71234 / 1213.2 s)")
    func average() {
        #expect(near(sample().average, 58.72))
    }

    @Test("1% low is the frame rate of the 99th percentile frame (24.3 ms), 0.1% low of the 99.9th (44.4 ms)")
    func lows() {
        #expect(near(sample().low1, 41.15))
        #expect(near(sample().low01, 22.52))
    }

    @Test("under 100 frames there is no 1% low, under 1000 no 0.1% low")
    func fewFrames() {
        let few = sample { $0.frames = 60 }
        #expect(few.low1 == nil)
        #expect(few.low01 == nil)
        #expect(few.average != nil)
        let some = sample { $0.frames = 500 }
        #expect(some.low1 != nil)
        #expect(some.low01 == nil)
    }

    @Test("a session with no frame says so: frames=0 and no average or lows")
    func noFrame() {
        var none = BCDSessionSummary()
        none.game = "Nothing"
        none.lengthSeconds = 5
        let empty = none.line()
        #expect(empty.contains(" frames=0 "))
        #expect(!empty.contains("avg="))
        #expect(!empty.contains("low1="))
        #expect(!empty.contains("worst="))
        #expect(empty.contains("stalls=0/0s"))
    }

    @Test("a partial line (the app went to the background) says so right after the length")
    func partial() {
        #expect(sample { $0.partial = true }.line().hasPrefix("[session] length=1234s partial=1 play="))
    }

    @Test("the heat reached and Low Power Mode are written; a heat level out of range is the last word, not a crash")
    func heat() {
        let hot = sample { $0.thermalPeak = 3; $0.lowPowerSeen = true }.line()
        #expect(hot.contains(" thermal=critical "))
        #expect(hot.contains(" lpm=1 "))
        #expect(sample { $0.thermalPeak = 99 }.line().contains("thermal=critical"))
    }

    @Test("a name with a newline stays on one line; the API has no spaces")
    func oddNames() {
        let odd = sample { $0.game = "Two\nLines"; $0.api = "D3D9 / D3D11 32" }.line()
        #expect(!odd.contains("\n"))
        #expect(odd.contains("api=D3D9/"))
    }

    @Test("the fields read back as written, also with a time stamp in front")
    func readBack() throws {
        let back = try #require(BCDSessionSummary.fields(line))
        #expect(back["length"] == "1234s")
        #expect(back["avg"] == "58.7")
        #expect(back["low1"] == "41.2")
        #expect(back["stalls"] == "2/14s")
        #expect(back["api"] == "D3D11/64")
        #expect(back["game"] == "Hollow Knight")
        #expect(BCDSessionSummary.fields("[21:05:03.123] " + line)?["frames"] == "71234")
    }

    @Test("another line is not a summary", arguments: ["[session] the last session of X did not end cleanly", "[present] count=3", ""])
    func otherLine(text: String) {
        #expect(BCDSessionSummary.fields(text) == nil)
    }

    @Test("the words a person reads")
    func words() {
        #expect(sample().words == "59 FPS on average, 41 for the slowest 1%, 20 minutes")
    }
}

@Suite("Session record: auto-tune's scanner reads the summary")
struct SessionScannerTests {
    private static let partial = "[session] length=300s partial=1 play=250s frames=15000 avg=60.0 low1=50.0 worst=40ms stalls=0/0s peak=2000MB limit=5800MB thermal=nominal lpm=0 game=Hollow Knight"
    private static let whole = "[session] length=1234s play=1180s frames=71234 avg=58.7 low1=41.2 low01=22.5 worst=215ms stalls=2/14s peak=3412MB limit=5800MB thermal=fair lpm=0 api=D3D11/64 game=Hollow Knight"
    private static let others = [
        "[session] the last session of Old Game did not end cleanly (in front); asking whether to send its log",
        "[screenshot] saved Hollow Knight 2026-10-25 21.05.03.jpg 1864x860 412 KB photos=asked black=0",
    ]

    @Test("average, 1% low, seconds played, partial; the newest line wins", arguments: [
        ([whole], 58, 41, 1180, false), ([partial], 60, 50, 250, true), ([partial, whole], 58, 41, 1180, false), (others, nil, nil, nil, false),
    ] as [([String], Int?, Int?, Int?, Bool)])
    func scan(lines: [String], average: Int?, low1: Int?, play: Int?, partial: Bool) throws {
        let log = FileManager.default.temporaryDirectory.appendingPathComponent("bcd-session-\(UUID().uuidString).txt")
        defer { try? FileManager.default.removeItem(at: log) }
        try ("[build] v0.1.603 (603)\n" + lines.joined(separator: "\n") + "\n").write(to: log, atomically: true, encoding: .utf8)
        let signals = AutoTuneEngine.signals(AutoTuneRules.load(builtIn: AutoTuneBuiltInRules.json, override: nil))
        #expect(!signals.isEmpty)
        let facts = try #require(AutoTuneLogScanner.scan(log, signals: signals)).facts
        #expect(facts.sessionAverageFPS == average)
        #expect(facts.sessionLow1FPS == low1)
        #expect(facts.sessionPlaySeconds == play)
        #expect(facts.sessionPartial == partial)
    }
}

@Suite("Session record: the open-session marker and the question")
struct SessionMarkerTests {
    private let now = 1_800_000_000.0
    private let cleaned = "takes out folder paths, user names, e-mail and IP addresses"

    private func marker(background: Bool = false, startedAgo: Double = 1500, changedAgo: Double = 200, title: String = "Hollow Knight") -> BCDSessionMarker {
        BCDSessionMarker(title: title, program: "hollow_knight.exe", startedAt: now - startedAgo, build: "603", logInode: 77, background: background,
                         changedAt: now - changedAgo)
    }

    private func offer(_ marker: BCDSessionMarker?, endedAgo: Double? = nil, enabled: Bool = true) -> BCDCrashOffer? {
        BCDCrashRules.offer(marker: marker, endedAt: endedAgo.map { now - $0 }, now: now, enabled: enabled)
    }

    /// The question about a start that was left for the background after so many seconds.
    private func left(after seconds: Double) -> BCDCrashOffer? { offer(marker(background: true, startedAgo: 100, changedAgo: 100 - seconds)) }

    @Test("a marker found at start becomes one question that says how long the game ran, to the log's last line")
    func foreground() throws {
        let foreground = try #require(offer(marker(), endedAgo: 60))
        #expect(foreground.title == "Hollow Knight")
        #expect(foreground.minutes == 24)
        #expect(foreground.message.hasPrefix("BCD closed while Hollow Knight was running after about 24 minutes."))
        // What sending does: the log is cleaned on the device, a comment may be added.
        #expect(foreground.message.contains("add a comment"))
        #expect(foreground.message.contains(cleaned))
    }

    @Test("in the background it says so, and counts the play to the moment the app left the front")
    func background() throws {
        let background = try #require(offer(marker(background: true, changedAgo: 400), endedAgo: 10))
        #expect(background.background)
        #expect(background.minutes == 18)
        #expect(background.message.contains("closed while it was in the background"))
    }

    @Test("no marker, or turned off: no question")
    func noQuestion() {
        #expect(offer(nil) == nil)
        #expect(offer(marker(), endedAgo: 60, enabled: false) == nil)
    }

    @Test("a marker older than a week, or from the future (the clock was set back), is not asked about")
    func age() {
        #expect(offer(marker(startedAgo: 8 * 86400)) == nil)
        #expect(offer(marker(startedAgo: 6 * 86400)) != nil)
        #expect(offer(marker(startedAgo: -3600)) == nil)
    }

    @Test("a game with no name is 'a game'")
    func noName() {
        #expect(offer(marker(title: "  "))?.title == "a game")
    }

    @Test("a log last written before the session began counts no time")
    func oldLog() {
        #expect(offer(marker(), endedAgo: 99999)?.minutes == 0)
    }

    @Test("a minute is 'minute', not 'minutes'; none is not mentioned")
    func minute() {
        #expect(BCDCrashOffer(title: "X", minutes: 1, background: false).message.contains("after about 1 minute."))
        #expect(BCDCrashOffer(title: "X", minutes: 0, background: false).message.hasPrefix("BCD closed while X was running."))
    }

    @Test("a start left for the background after 3 s is not asked about; after 40 s it is, with the words of a start that was left")
    func leftEarly() throws {
        #expect(left(after: 3) == nil)
        let left40 = try #require(left(after: 40))
        #expect(left40.seconds == 40)
        #expect(left40.message.hasPrefix("BCD went to the background 40 seconds after you pressed Play, while Hollow Knight was still starting."))
        #expect(left40.message.contains("Stay in BCD until the game's picture shows."))
        #expect(left40.message.contains(cleaned))
    }

    @Test("a 3-second session that closed in front is asked about, without a time")
    func shortInFront() throws {
        let front3 = try #require(offer(marker(startedAgo: 100, changedAgo: 97), endedAgo: 97))
        #expect(front3.seconds == 3)
        #expect(front3.message.hasPrefix("BCD closed while Hollow Knight was running."))
    }

    @Test("exactly 20 s in the background is asked about; from exactly 90 s it is a game that ran")
    func limits() throws {
        let left20 = try #require(left(after: 20)), left90 = try #require(left(after: 90))
        #expect(left20.seconds == 20)
        #expect(left20.message.hasPrefix("BCD went to the background 20 seconds"))
        #expect(left90.seconds == 90)
        #expect(left90.message.hasPrefix("BCD was closed while it was in the background and Hollow Knight was running after about 1 minute."))
    }

    @Test("a game that ran 90 s or more and went to the background gets the advice to stay in BCD; one left earlier or in front does not")
    func advice() throws {
        let stay = "looks the same. Stay in BCD while the game runs: iOS closes a large app that goes to the background."
        let words = "Stay in BCD while the game runs"
        #expect(try #require(left(after: 90)).message.contains("closes a large app that goes to the background"))
        #expect(try #require(left(after: 90)).message.contains(stay))
        #expect(BCDCrashOffer(title: "Dying Light", minutes: 18, background: true, seconds: 1100).message.contains(stay))
        #expect(!BCDCrashOffer(title: "Dying Light", minutes: 18, background: false, seconds: 1100).message.contains(words))
        #expect(!(try #require(left(after: 20)).message.contains(words)))
        #expect(!BCDCrashOffer(title: "X", minutes: 0, background: true).message.contains(words))
    }

    @Test("an offer made without its seconds has the background words")
    func noSeconds() {
        #expect(BCDCrashOffer(title: "X", minutes: 0, background: true).message.hasPrefix("BCD was closed while it was in the background and X was running."))
    }

    @Test("the [session] line says why nothing is asked: a start left within 20 s, turned off, too old")
    func notAsking() {
        #expect(BCDCrashRules.notAsking(marker: marker(background: true, startedAgo: 100, changedAgo: 97), now: now, enabled: true)
                == "it went to the background within 20 s of the start")
        #expect(BCDCrashRules.notAsking(marker: marker(), now: now, enabled: false) == "turned off")
        #expect(BCDCrashRules.notAsking(marker: marker(startedAgo: 8 * 86400), now: now, enabled: true) == "too old")
    }

    @Test("the marker is a small JSON file that reads back")
    func json() throws {
        let data = try JSONEncoder().encode(marker())
        #expect(try JSONDecoder().decode(BCDSessionMarker.self, from: data) == marker())
        #expect(data.count < 400)
    }
}

@Suite("Session record: the screenshot's rules")
struct SessionScreenshotTests {
    @Test("a picture is drawn at the screen's scale, at most 2000 px on the long side")
    func scale() {
        #expect(abs(BCDScreenshotRules.scale(for: CGSize(width: 932, height: 430), screenScale: 3) - 2000.0 / 932) < 0.001)
        #expect(BCDScreenshotRules.scale(for: CGSize(width: 480, height: 320), screenScale: 2) == 2)
        #expect(1366 * BCDScreenshotRules.scale(for: CGSize(width: 1366, height: 1024), screenScale: 2) <= 2000.01)
        #expect(BCDScreenshotRules.scale(for: .zero, screenScale: 3) == 1)
    }

    @Test("the file name: the game, then the moment, .jpg; cleaned of anything a file name should not hold, and short")
    func fileName() {
        #expect(BCDScreenshotRules.fileName(game: "Hollow Knight", year: 2026, month: 10, day: 25, hour: 21, minute: 5, second: 3)
                == "Hollow Knight 2026-10-25 21.05.03.jpg")
        func name(_ game: String) -> String { BCDScreenshotRules.fileName(game: game, year: 2026, month: 1, day: 2, hour: 3, minute: 4, second: 5) }
        #expect(name("../../etc/pass:wd\\*?") == "etc pass wd 2026-01-02 03.04.05.jpg")
        #expect(name("") == "BCD 2026-01-02 03.04.05.jpg")
        #expect(name(String(repeating: "A", count: 90)).count == 40 + 1 + 19 + 4)
    }

    @Test("a session log's name has its start, in local time; bcd-log.txt has none")
    func logStart() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(secondsFromGMT: 3 * 3600))   // UTC+3, no daylight saving
        let start = try #require(BCDScreenshotRules.start(ofLogNamed: "war3.exe-2026-10-16_22-24-07.txt", calendar: calendar))
        #expect(Int(start.timeIntervalSince1970) == 1_792_178_647)
        #expect(BCDScreenshotRules.start(ofLogNamed: "bcd-log.txt", calendar: calendar) == nil)
    }

    @Test("a picture taken during the session, a minute either side, belongs to its log; one from the day before or after does not", arguments: [
        (1_001_000.0, true), (1_003_650, true), (999_950, true), (900_000, false), (1_010_000, false),
    ])
    func belongs(shot: Double, expected: Bool) {
        #expect(BCDScreenshotRules.belongs(shot: Date(timeIntervalSince1970: shot), logStart: Date(timeIntervalSince1970: 1_000_000),
                                           logEnd: Date(timeIntervalSince1970: 1_003_600)) == expected)
    }

    @Test("a log with no start in its name covers the 12 hours before its last line", arguments: [(3.0, true), (13, false)])
    func noStart(hoursBefore: Double, expected: Bool) {
        let end = Date(timeIntervalSince1970: 1_003_600)
        #expect(BCDScreenshotRules.belongs(shot: end.addingTimeInterval(-hoursBefore * 3600), logStart: nil, logEnd: end) == expected)
    }

    @Test("the words: sent as it is, nothing taken out of it, a small copy of about 100 KB",
          arguments: ["sent as it is", "cannot take anything out of it", "small copy", "100 KB"])
    func words(part: String) {
        #expect(BCDScreenshotRules.sentAsItIs.contains(part))
    }

    @Test("the upload copy: 100 KB or less wanted, 1280 px down to 640 px, quality down to 0.4; the intake takes 160 KB; the kept copy has 4 MB")
    func limits() {
        #expect(BCDScreenshotRules.uploadTargetBytes == 100 * 1024)
        #expect(BCDScreenshotRules.uploadStartEdge == 1280)
        #expect(BCDScreenshotRules.uploadFloorEdge == 640)
        #expect(BCDScreenshotRules.uploadFloorQuality == 0.4)
        #expect(BCDScreenshotRules.maxSendBytes == 160 * 1024)
        #expect(BCDScreenshotRules.keptMaxBytes == 4 << 20)
        #expect(BCDScreenshotRules.uploadTargetBytes < BCDScreenshotRules.maxSendBytes)
    }

    @Test("160 MB of free memory to draw one")
    func memory() {
        #expect(BCDScreenshotRules.minFreeMB == 160)
    }
}

@Suite("Session record: the previous run's last lines")
struct SessionPrevTailTests {
    private func tail(_ text: String, offset: UInt64 = 0) -> [String] { BCDPrevTail.lines(Data(text.utf8), offset: offset) }

    @Test("the last 60 lines of a file read from its start")
    func fromStart() {
        let lines = tail((1...100).map { "line \($0)" }.joined(separator: "\n") + "\n")
        #expect(lines.count == 60)
        #expect(lines.first == "line 41")
        #expect(lines.last == "line 100")
    }

    @Test("a first line cut by a read from the middle is dropped unless the read starts at a line break; a CR at a line end goes")
    func fromMiddle() {
        #expect(tail("ne 7\nline 8\nline 9\r\n", offset: 4096) == ["line 8", "line 9"])
        #expect(tail("\nline 8\n", offset: 4096) == ["line 8"])
    }

    @Test("a line is cut to 400 characters")
    func longLine() {
        #expect(tail(String(repeating: "x", count: 1000) + "\n").map(\.count) == [400])
    }

    @Test("an empty file gives nothing")
    func empty() {
        #expect(tail("").isEmpty)
    }

    @Test("the read is the last 256 KB, 60 lines at most")
    func limits() {
        #expect(BCDPrevTail.maxBytes == 262144)
        #expect(BCDPrevTail.maxLines == 60)
    }

    @Test("the end line: a footprint at 99 % of the limit is a likely memory kill, with the newest lines quoted")
    func memoryKill() throws {
        let line = try #require(BCDPrevTail.endLine(Data(("[20:18:00.001] [INFO] [footprint] rev=r624 90% of the limit: phys=3752 MB limit=4095 MB (343 MB left)\n"
            + "[freeze] alive t+60s beats=2 gaps=0\n[footprint] rev=ml358 phys=4091 MB (peak 4091) internal=4000 MB\n").utf8)))
        #expect(line.hasPrefix("[prev-end] last footprint \"[footprint] rev=ml358 phys=4091 MB"))
        #expect(line.contains("| last alive \"[freeze] alive t+60s"))
        #expect(line.contains("| last summary none |"))
        #expect(line.hasSuffix("verdict: memory kill likely (99 % of the limit)"))
    }

    @Test("16 % is no memory pressure (the limit may come from the summary); without a limit it is unknown", arguments: [
        ("[session] length=60s play=50s frames=3000 peak=900MB limit=6143MB\n[footprint] rev=ml358 phys=1000 MB (peak 1000)\n",
         "verdict: no memory pressure (16 % of the limit)"),
        ("[footprint] rev=ml358 phys=1000 MB\n", "verdict: unknown"),
    ])
    func verdict(log: String, expected: String) throws {
        #expect(try #require(BCDPrevTail.endLine(Data(log.utf8))).hasSuffix(expected))
    }

    @Test("no end line: none of the three lines, or only a [prev-end] line that quotes an older run's footprint", arguments: [
        "line 1\nline 2\n",
        "[INFO] [prev-end] last footprint \"[footprint] rev=ml358 phys=1445 MB limit=6143 MB\" | last alive none | last summary none | verdict: no memory pressure (23 % of the limit)\n[game-cfg] wrote 12 lines\n",
    ])
    func noEndLine(log: String) {
        #expect(BCDPrevTail.endLine(Data(log.utf8)) == nil)
    }

    private static let samples = (1...80).map { n -> String in
        ["[xp] 12:34:02.\(n) +49.14 dt=257", "[xp-t] 12:34:03.017 m382270:0/10", "[xp-api] 12:34:02.703 x64->EC 0/s", "[thread-stacks] tid=0042 x",
         "[thread-sample] tid=0042 pc=0x1", "[alert-ring] a", "[footprint] 100MB", "[sync-census] c", "[rip-profile] r", "[srv-doorbell] d", "[cb-sample] c",
         "[vfree] v", "[valloc] v", "E 24 [TI-IC] t", "[fdtrace] f", "[srv-own] o", "[srv-kill] k", "[winios-tree] w"][n % 18]
    }

    @Test("80 idle samples after five real lines: the five real lines (the modmap and [srv-stuck] among them)")
    func idle() {
        let real = ["wine: a real line 1", "err:module:load_dll one", "[srv-stuck] tid=0084 age=30590ms op=1", "[session] length=3s partial=1",
                    "[thread-sample] ml876 modmap pid=0024 explorer.exe"]
        #expect(tail((real + Self.samples).joined(separator: "\n")) == real)
    }

    @Test("more than 60 real lines with samples after them: the last 60 real ones")
    func mixed() {
        let lines = tail(((1...70).map { "real \($0)" } + Self.samples).joined(separator: "\n"))
        #expect(lines.count == 60)
        #expect(lines.first == "real 11")
        #expect(lines.last == "real 70")
    }

    @Test("a tail that is nothing but samples keeps them")
    func onlySamples() {
        let lines = tail(Self.samples.joined(separator: "\n"))
        #expect(lines.count == 60)
        #expect(lines.last == Self.samples.last)
    }

    @Test("a line that merely mentions a tag is not noise; the tag at its start is", arguments: [
        ("wine: see [xp] below", false), ("[xp] 1", true), ("[xpx] 1", false), ("[thread-sample] ml876 modmap pid=1", false),
        ("[thread-sample] tid=1", true), ("[waiters] w", false), ("[freeze] f", false),
    ])
    func noise(line: String, expected: Bool) {
        #expect(BCDPrevTail.isNoise(line) == expected)
    }
}
