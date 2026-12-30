// SPDX-License-Identifier: GPL-3.0-only
// Copyright 2026 thebcd69 (BCD)
// BCD Material: additional terms under GPL-3.0 section 7 apply; see LICENSE-BCD.md.

// The period the audio driver reports, and where an image and its trampolines lie in the JIT pool (Sources/MadeiraNtdll).
import Foundation
import MadeiraNtdll
import Testing

/// env.MADEIRA_AUDIO_IO_MS and MADEIRA_AUDIO_PERIOD_MS: a client that keeps one engine period queued (a Godot 4 game) must cover a whole
/// RemoteIO slice, or each render callback empties its queue and plays silence for the rest.
struct AudioPeriodTests {
    /// The period and its minimum in 100 ns units, and what was logged, in a process of its own: the switches are read once.
    private func expect(_ period: Int64, minimum: Int64, logged: String?, periodMS: String?, sliceUS: String?,
                        sourceLocation: SourceLocation = #_sourceLocation) async throws {
        let result = try await #require(processExitsWith: .success, observing: [\.standardErrorContent], sourceLocation: sourceLocation) {
            [period = period as Int64, minimum = minimum as Int64, periodMS = periodMS as String?, sliceUS = sliceUS as String?] in
            if let periodMS { setenv("MADEIRA_AUDIO_PERIOD_MS", periodMS, 1) } else { unsetenv("MADEIRA_AUDIO_PERIOD_MS") }
            if let sliceUS { setenv("MADEIRA_AUDIO_IO_US", sliceUS, 1) } else { unsetenv("MADEIRA_AUDIO_IO_US") }
            #expect(engine_period() == period)
            #expect(engine_period() == period, "asked again")
            #expect(engine_min_period(period) == minimum)
        }
        let lines = String(decoding: result.standardErrorContent, as: UTF8.self).split(separator: "\n").filter { $0.hasPrefix("[audio]") }
        #expect(lines.count == (logged == nil ? 0 : 1), sourceLocation: sourceLocation)
        if let logged { #expect(lines.first?.contains(logged) == true, sourceLocation: sourceLocation) }
    }

    @Test(arguments: [(nil, nil), ("", ""), ("10", nil), ("0.5", nil), ("500", nil), (nil, "abc"), (nil, "2000")] as [(String?, String?)])
    func tenMillisecondsWithoutALine(periodMS: String?, sliceUS: String?) async throws {
        try await expect(100_000, minimum: 50_000, logged: nil, periodMS: periodMS, sliceUS: sliceUS)
    }

    @Test(arguments: [("21333", 426_660, "42.67 ms"), ("5333", 106_660, "10.67 ms")] as [(String, Int64, String)])
    func twoSlicesOfTheGrantedBuffer(sliceUS: String, period: Int64, logged: String) async throws {
        try await expect(period, minimum: period, logged: logged, periodMS: nil, sliceUS: sliceUS)
    }

    @Test(arguments: [("20", nil, 200_000, "20.00 ms"), ("15", "21333", 150_000, "15.00 ms")] as [(String, String?, Int64, String)])
    func aPeriodThatWasAskedForWins(periodMS: String, sliceUS: String?, period: Int64, logged: String) async throws {
        try await expect(period, minimum: period, logged: logged, periodMS: periodMS, sliceUS: sliceUS)
    }
}

/// An image's first writable section starts on a 16 KB page of its own, and its x18 trampolines on the page after the image: the last page
/// of vkd3d-proton's d3d12.dll holds .data, which has no exec, and the first patched instruction faulted there.
struct JITImageLayoutTests {
    private static let page = 0x4000

    /// The headers of a PE image with a code section at 0x1000 and one more section.
    private func headers(section: UInt32, size: UInt32 = 0x1000, characteristics: UInt32 = 0x8000_0000,
                         dos: UInt16 = 0x5a4d, nt: UInt32 = 0x4550) -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: 0x1000)
        func put<T: FixedWidthInteger>(_ value: T, at offset: Int) {
            withUnsafeBytes(of: value.littleEndian) { bytes.replaceSubrange(offset..<offset + $0.count, with: $0) }
        }
        let ntHeaders = 0x40, optionalHeader = 0xf0, sections = ntHeaders + 24 + optionalHeader
        put(dos, at: 0)
        put(UInt32(ntHeaders), at: 0x3c)
        put(nt, at: ntHeaders)
        put(UInt16(2), at: ntHeaders + 6)                       // NumberOfSections
        put(UInt16(optionalHeader), at: ntHeaders + 20)         // SizeOfOptionalHeader
        for (index, header) in [(UInt32(0x1000), UInt32(0x1000), UInt32(0x6000_0020)), (section, size, characteristics)].enumerated() {
            put(header.1, at: sections + 40 * index + 8)        // VirtualSize
            put(header.0, at: sections + 40 * index + 12)       // VirtualAddress
            put(header.2, at: sections + 40 * index + 36)       // Characteristics
        }
        return bytes
    }

    private func delta(_ headers: [UInt8], imageSize: Int) -> Int { headers.withUnsafeBytes { jit_data_align_delta($0.baseAddress, imageSize) } }

    @Test func dataAndTrampolinesHavePagesOfTheirOwn() {
        let page = Self.page, base = 0xdf38000, trampolines = 2 * page
        var shifted = 0, shared = 0
        for size in stride(from: 0x4000, through: 0x40000, by: 0x1000) {
            for data in stride(from: 0x2000, to: size, by: 0x1000) {
                let delta = delta(headers(section: UInt32(data)), imageSize: size), imageAllocation = (size + page - 1) & ~(page - 1)
                let end = base + imageAllocation + trampolines + (delta != 0 ? page : 0)     // the pool allocation's
                let offset = base + delta, start = jit_tramp_offset(offset, imageAllocation, delta)
                let layout = "image \(String(size, radix: 16)), .data \(String(data, radix: 16))"
                #expect((offset + data) % page == 0, "\(layout): .data's page")
                #expect(start % page == 0, "\(layout): the trampolines' page")
                #expect(start / page > (offset + size - 1) / page, "\(layout): past the image's last page")
                #expect(start + trampolines <= end, "\(layout): inside the allocation")
                if delta == 0 { #expect(start == offset + imageAllocation, "\(layout): not shifted") }
                if delta != 0 {
                    shifted += 1
                    if (offset + imageAllocation) / page == (offset + size - 1) / page { shared += 1 }
                }
            }
        }
        #expect(shifted > 0)
        #expect(shared > 0, "layouts whose trampolines right behind the image would share its last page")
    }

    @Test func theLayoutOfVkd3dProtonsD3D12() {
        #expect(delta(headers(section: 0x22000), imageSize: 0x24000) == 0x2000)
        #expect(jit_tramp_offset(0xdf3a000, 0x24000, 0x2000) == 0xdf60000)
    }

    @Test func anImageWithoutWritableDataOrWithoutHeadersIsNotShifted() {
        #expect(delta(headers(section: 0x22000, characteristics: 0x4000_0000), imageSize: 0x24000) == 0, "read-only")
        #expect(delta(headers(section: 0x22000, size: 0), imageSize: 0x24000) == 0, "an empty section")
        #expect(delta(headers(section: 0x22000, dos: 0), imageSize: 0x24000) == 0)
        #expect(delta(headers(section: 0x22000, nt: 0), imageSize: 0x24000) == 0)
        #expect(delta(headers(section: 0x22000), imageSize: 0xfff) == 0, "too small for headers")
        #expect(jit_data_align_delta(nil, 0x24000) == 0)
    }
}
