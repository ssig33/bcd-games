// SPDX-License-Identifier: GPL-3.0-only
// Copyright 2026 thebcd69 (BCD)
// BCD Material: additional terms under GPL-3.0 section 7 apply; see LICENSE-BCD.md.

// The drive speed test and gentle writes for a slow drive (app/Madeira/BCDDriveSpeed.swift; bcd.cfg drive-gentle-writes). The
// measurement really runs, in a temporary folder of this Mac.
import Foundation
import Testing
@testable import MadeiraCore

/// Runs `body` with a temporary folder of its own.
private func withFolder(_ body: (URL) throws -> Void) throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("bcd-drive-speed-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    try body(folder)
}

private func contents(_ folder: URL) throws -> [String] { try FileManager.default.contentsOfDirectory(atPath: folder.path) }

@Suite("Drive speed: the measurement")
struct DriveSpeedMeasurementTests {
    @Test("the quick write test gives a speed and leaves nothing behind")
    func quick() throws {
        try withFolder { folder in
            let mbps = try BCDDriveSpeedTest.quickWriteMBps(in: folder)
            #expect(mbps > 0)
            #expect(try contents(folder) == [])
        }
    }

    @Test("the full test gives the three speeds and the file system's name, and leaves nothing behind")
    func full() throws {
        try withFolder { folder in
            let speed = try BCDDriveSpeedTest.run(in: folder)
            #expect(speed.writeMBps > 0)
            #expect(speed.readMBps > 0)
            #expect(speed.smallFilesPerSecond > 0)
            #expect(speed.fileSystem?.isEmpty == false)
            #expect(try contents(folder) == [])
        }
    }

    @Test("a folder left over from a test that was cut short is cleared first")
    func leftOver() throws {
        try withFolder { folder in
            try FileManager.default.createDirectory(at: folder.appendingPathComponent(BCDDriveSpeedTest.folderName + "/left-over"),
                                                    withIntermediateDirectories: true)
            #expect(throws: Never.self) { try BCDDriveSpeedTest.quickWriteMBps(in: folder) }
            #expect(try contents(folder) == [])
        }
    }

    @Test("a place nothing can be written to is an error, not a number")
    func notAFolder() throws {
        try withFolder { folder in
            let file = folder.appendingPathComponent("a-file")
            try Data([1]).write(to: file)
            #expect(throws: (any Error).self) { try BCDDriveSpeedTest.quickWriteMBps(in: file) }
            #expect(throws: (any Error).self) { try BCDDriveSpeedTest.run(in: file) }
        }
    }

    @Test("the words")
    func words() {
        #expect(BCDDriveSpeed(writeMBps: 85.4, readMBps: 210.2, smallFilesPerSecond: 480.6, fileSystem: "exfat").summary
                == "Write 85 MB/s · read 210 MB/s · 481 small files/s · exfat")
        #expect(BCDDriveSpeed(writeMBps: 5, readMBps: 20, smallFilesPerSecond: 12, fileSystem: nil).summary
                == "Write 5 MB/s · read 20 MB/s · 12 small files/s")
    }

    @Test("under 40 MB/s is a slow drive", arguments: [(39.9, BCDDriveWriteMode.gentle), (40, .normal), (5, .gentle)])
    func mode(mbps: Double, expected: BCDDriveWriteMode) {
        #expect(BCDDriveWriteMode.mode(forWriteMBps: mbps) == expected)
    }

    @Test("the volume of a folder that does not exist yet is its nearest parent's")
    func volume() throws {
        try withFolder { folder in
            let volume = try #require(BCDDriveSpeedTest.volume(of: folder))
            #expect(BCDDriveSpeedTest.volume(of: folder.appendingPathComponent("x/y/z")) == volume)
        }
    }
}

@Suite("Drive speed: when a download is written gently")
struct DriveGentleTests {
    private static let device: [Int32] = [1, 7], drive: [Int32] = [9, 3]
    private static let unchanged = BCDDriveGentle.Decision(limit: nil, log: nil)

    /// The decision when the write test gives `mbps`, and how often the test ran.
    private func decide(keyOn: Bool, folder: [Int32]?, home: [Int32]?, mbps: Double) -> (decision: BCDDriveGentle.Decision, measured: Int) {
        var measured = 0
        let decision = BCDDriveGentle.decide(keyOn: keyOn, folderVolume: folder, homeVolume: home) { measured += 1; return mbps }
        return (decision, measured)
    }

    @Test("the usual number, nothing measured, nothing logged", arguments: [
        (false, drive, device),   // without the key
        (true, device, device),   // on the device's own volume
        (true, nil, device), (true, drive, nil),   // a volume that cannot be read
    ] as [(Bool, [Int32]?, [Int32]?)])
    func untouched(keyOn: Bool, folder: [Int32]?, home: [Int32]?) {
        let r = decide(keyOn: keyOn, folder: folder, home: home, mbps: 5)
        #expect(r.decision == Self.unchanged)
        #expect(r.measured == 0)
    }

    @Test("another volume at 12 MB/s: four chunks at a time, measured once, and the log says so")
    func slow() {
        let r = decide(keyOn: true, folder: Self.drive, home: Self.device, mbps: 12.4)
        #expect(r.decision.limit == 4)
        #expect(r.measured == 1)
        #expect(r.decision.log == "[drive] write test before the download: 12 MB/s, writing gently (4 chunks at a time, in order)")
    }

    @Test("another volume at 310 MB/s: the usual number, and the log says what was measured")
    func fast() {
        let r = decide(keyOn: true, folder: Self.drive, home: Self.device, mbps: 310)
        #expect(r.decision.limit == nil)
        #expect(r.measured == 1)
        #expect(r.decision.log == "[drive] write test before the download: 310 MB/s, writing as usual")
    }

    @Test("a write test that fails: the usual number, and the log says it failed")
    func broken() {
        let decision = BCDDriveGentle.decide(keyOn: true, folderVolume: Self.drive, homeVolume: Self.device) { throw POSIXError(.EIO) }
        #expect(decision.limit == nil)
        #expect(decision.log?.contains("the write test before the download failed") == true)
    }

    @Test("this Mac's own volume: nothing is measured and nothing changes")
    func ownVolume() throws {
        let missing = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("no-such-folder/x")
        #expect(BCDDriveGentle.decision(for: missing, keyOn: true) == Self.unchanged)
        try withFolder { #expect(BCDDriveGentle.decision(for: $0, keyOn: false) == Self.unchanged) }
    }
}
