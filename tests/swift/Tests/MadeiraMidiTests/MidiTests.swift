// SPDX-License-Identifier: GPL-3.0-only
// Copyright 2026 thebcd69 (BCD)
// BCD Material: additional terms under GPL-3.0 section 7 apply; see LICENSE-BCD.md.

// BCD's MIDI output (build/ntdll-unix/bcd_midi_synth_ios.m and bcd_midi_ios.c) with Apple's real AUMIDISynth and the General MIDI
// SoundFont the app carries (tools/fetch-soundfont.sh; BCD_MIDI_TEST_BANK names another one). Rendered offline: no audio device is
// used and nothing is heard. Without the bank the tests that need it are skipped.
import CryptoKit
import Foundation
import MadeiraMidi
import Testing

private enum Bank {
    static let named = ProcessInfo.processInfo.environment["BCD_MIDI_TEST_BANK"]
    static let path = named ?? URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .appendingPathComponent("../../../../app/Madeira/soundfont/TimGM6mb.sf2").standardizedFileURL.path
    static var exists: Bool { FileManager.default.fileExists(atPath: path) }
    /// The synthesizer looks the bank up once per process.
    static let use: Void = {
        setenv("MADEIRA_MIDI_SOUNDFONT", path, 1)
        unsetenv("MADEIRA_MIDI")
    }()
}

private struct Sound {
    /// The loudest 100 ms block's level.
    var level = 0.0
    /// The share of the energy in the upper half of the spectrum, estimated from first differences.
    var brightness = 0.0
}

private struct RenderFailed: Error {}

private let block = 4410   // 100 ms

private func render(_ frames: Int = block) throws -> [Float] {
    var samples = [Float](repeating: 0, count: frames * 2)
    guard bcd_synth_offline_render(&samples, UInt32(frames)) == Int32(frames) else { throw RenderFailed() }
    return samples
}

private func rms(_ samples: [Float]) -> Double {
    (samples.reduce(0.0) { $0 + Double($1) * Double($1) } / Double(samples.count)).squareRoot()
}

private func brightness(_ samples: [Float]) -> Double {
    let left = stride(from: 0, to: samples.count, by: 2).map { Double(samples[$0]) }
    let energy = left.dropFirst().reduce(0) { $0 + $1 * $1 }
    let change = zip(left.dropFirst(), left).reduce(0) { $0 + ($1.0 - $1.1) * ($1.0 - $1.1) }
    return energy > 0 ? change / energy : 0
}

/// The loudest of the next `blocks` blocks.
private func loudest(_ blocks: Int) throws -> Double { try (0..<blocks).map { _ in rms(try render()) }.max() ?? 0 }

/// The notes together on `channel`, held for a second and a half.
private func play(channel: UInt8, _ keys: [UInt8]) throws -> Sound {
    var sound = Sound()
    for key in keys { bcd_synth_short(0x90 | channel, key, 100) }
    for i in 0..<15 {
        let samples = try render()
        sound.level = max(sound.level, rms(samples))
        if i == 3 { sound.brightness = brightness(samples) }
    }
    for key in keys { bcd_synth_short(0x80 | channel, key, 0) }
    _ = try loudest(8)   // let the release tail die out
    return sound
}

private let chord: [UInt8] = [60, 64, 67]

private struct OpenFailed: Error { let why: String }

private func openSynthesizer() throws {
    Bank.use
    var why = [CChar](repeating: 0, count: 200)
    guard bcd_synth_open(&why, why.count) == 0 else { throw OpenFailed(why: String(cString: why)) }
}

private func withSynthesizer(_ body: () throws -> Void) throws {
    try autoreleasepool {
        try openSynthesizer()
        defer { bcd_synth_close() }
        try body()
    }
}

// The synthesizer is one per process, so these tests run one after the other.
@Suite("MIDI music", .serialized, .enabled(if: Bank.exists, "no sound bank: run tools/fetch-soundfont.sh"))
struct MidiTests {
    @Test("the bank is the one the fetch script pins", .enabled(if: Bank.named == nil))
    func pinnedBank() throws {
        let digest = SHA256.hash(data: try Data(contentsOf: URL(fileURLWithPath: Bank.path)))
        #expect(digest.map { String(format: "%02x", $0) }.joined() == "c5378b62028c920cb11e4803327983fee2f2cdff5dc89c708e39da417e51c854")
    }

    @Test("MADEIRA_MIDI_SOUNDFONT names the bank")
    func bankPath() throws {
        Bank.use
        #expect(String(cString: try #require(bcd_synth_bank_path())) == Bank.path)
    }

    @Test("a file without a RIFF/sfbk header is not a bank")
    func notABank() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("bcd-midi-not-a-bank-\(UUID().uuidString)")
        try Data(repeating: UInt8(ascii: "x"), count: 4096).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        #expect(midi_host_try_bank(file.path) == 0)
    }

    @Test("silence before any note; a second open while up is harmless")
    func silence() throws {
        try withSynthesizer {
            try openSynthesizer()
            try #expect(rms(render()) < 1e-6)
        }
    }

    @Test("a chord, a bass note and the percussion channel are heard, and a program change changes the sound")
    func programs() throws {
        try withSynthesizer {
            let piano = try play(channel: 0, chord)
            #expect(piano.level > 0.01)
            bcd_synth_short(0xC1, 48, 0)   // strings on channel 2
            let strings = try play(channel: 1, chord)
            #expect(strings.level > 0.01)
            #expect(abs(piano.brightness - strings.brightness) > 1e-4 || abs(piano.level - strings.level) > 1e-3)
            bcd_synth_short(0xC2, 33, 0)
            try #expect(play(channel: 2, [36]).level > 0.005)
            #expect(try play(channel: 9, [36, 38, 42]).level > 0.01)
        }
    }

    @Test("volume 0.25 scales the level to a quarter")
    func volume() throws {
        try withSynthesizer {
            func level(volume: Float) throws -> Double {
                bcd_synth_volume(volume)
                _ = try loudest(10)   // a gain change ramps: let it settle
                return try play(channel: 0, chord).level
            }
            let loud = try level(volume: 1), quiet = try level(volume: 0.25)
            try #require(loud > 0)
            #expect(quiet > 0)
            #expect(abs(quiet / loud - 0.25) < 0.05)
        }
    }

    @Test("sound after a General MIDI and a GS reset")
    func resets() throws {
        try withSynthesizer {
            for reset: [UInt8] in [[0xF0, 0x7E, 0x7F, 0x09, 0x01, 0xF7], [0xF0, 0x41, 0x10, 0x42, 0x12, 0x40, 0x00, 0x7F, 0x00, 0x41, 0xF7]] {
                bcd_synth_sysex(reset, UInt32(reset.count))
            }
            try #expect(play(channel: 0, chord).level > 0.01)
        }
    }

    @Test("all sound off silences a held note")
    func allSoundOff() throws {
        try withSynthesizer {
            bcd_synth_short(0x90, 60, 100)
            try #expect(loudest(3) > 0.005)
            bcd_synth_short(0xB0, 120, 0)
            _ = try loudest(2)
            try #expect(rms(render()) < 0.001)
        }
    }

    @Test("closing frees the engine, the synthesizer and the buffer, each time it was opened")
    func closeFrees() throws {
        for _ in 0..<3 {
            try withSynthesizer {
                try #expect(play(channel: 0, chord).level > 0.01)
                #expect(midi_host_watch() == 3)
            }
            let deadline = Date().addingTimeInterval(5)
            while midi_host_alive() > 0, Date() < deadline { usleep(10_000) }
            #expect(midi_host_alive() == 0)
        }
    }

    @Test("closed: closing again and events are harmless, and nothing is rendered")
    func closed() throws {
        try withSynthesizer {}
        bcd_synth_close()
        bcd_synth_short(0x90, 60, 100)
        #expect(throws: RenderFailed.self) { try render() }
    }

    // In a process of its own: the other tests' memory does not count.
    @Test("the open synthesizer stays below 120 MB, and opening and closing again does not grow the process")
    func memory() async {
        await #expect(processExitsWith: .success) {
            try withSynthesizer { _ = try play(channel: 0, chord) }   // loads Apple's audio frameworks, which stay
            let base = bcd_synth_offline_footprint_mb()
            var open = 0.0
            for _ in 0..<10 {
                try withSynthesizer {
                    _ = try play(channel: 0, chord)
                    open = max(open, bcd_synth_offline_footprint_mb() - base)
                }
            }
            let grown = bcd_synth_offline_footprint_mb() - base
            #expect(open < 120)
            #expect(grown < 40)
        }
    }

    /// The whole chain short of Wine: winmm's messages in mmdevapi's 64-bit argument block through the driver into the synthesizer.
    @Test("winmm's messages make sound, and stop it when told")
    func winmm() throws {
        Bank.use
        try autoreleasepool {
            var instance: UInt64 = 0
            func send(_ data: UInt32) { _ = midi_host_message64(7, instance, UInt64(data), 0) }   // MODM_DATA

            #expect(bcd_midi_init() == 1)
            defer { bcd_midi_release() }
            #expect(midi_host_message64(1, 0, 0, 0) == 1)   // MODM_GETNUMDEVS
            var desc = midi_host_open_desc()
            desc.hmidi = 1
            let opened = withUnsafeMutablePointer(to: &instance) { instance in
                withUnsafeMutablePointer(to: &desc) { desc in
                    midi_host_message64(3, UInt64(UInt(bitPattern: instance)), UInt64(UInt(bitPattern: desc)), 0)
                }
            }
            #expect(opened == 0)

            var reset: [UInt8] = [0xF0, 0x7E, 0x7F, 0x09, 0x01, 0xF7]   // General MIDI, as long data
            reset.withUnsafeMutableBufferPointer { data in
                var header = midi_host_header()
                header.lpData = UInt64(UInt(bitPattern: data.baseAddress))
                header.length = UInt32(data.count)
                withUnsafeMutablePointer(to: &header) { header in
                    for message: UInt32 in [5, 8, 6] {   // MODM_PREPARE, MODM_LONGDATA, MODM_UNPREPARE
                        #expect(midi_host_message64(message, instance, UInt64(UInt(bitPattern: header)),
                                                    UInt64(MemoryLayout<midi_host_header>.size)) == 0)
                    }
                }
            }
            try #expect(loudest(2) < 1e-6)

            send(0x00C0)             // piano on channel 1
            send(0x64_3C90)          // a chord, by running status after the first note
            send(0x6440)
            send(0x6443)
            let chord = try loudest(10)
            #expect(chord > 0.01)

            send(0x64_2499)          // a kick on the percussion channel
            send(0x642A)             // and a hat, by running status
            try #expect(loudest(5) > 0.01)

            #expect(midi_host_message64(11, instance, 0x4000_4000, 0) == 0)   // MODM_SETVOLUME: a quarter
            _ = try loudest(10)      // the gain ramps
            send(0x64_4890)
            try #expect(loudest(10) < chord)

            #expect(midi_host_message64(9, instance, 0, 0) == 0)   // MODM_RESET
            _ = try loudest(10)
            try #expect(loudest(3) < 0.001)

            #expect(midi_host_message64(4, instance, 0, 0) == 0)   // MODM_CLOSE
            send(0x64_3C90)
            #expect(throws: RenderFailed.self) { try render() }
        }
    }
}
