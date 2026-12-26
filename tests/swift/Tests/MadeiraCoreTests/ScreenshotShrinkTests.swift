// SPDX-License-Identifier: GPL-3.0-only
// Copyright 2026 thebcd69 (BCD)
// BCD Material: additional terms under GPL-3.0 section 7 apply; see LICENSE-BCD.md.

// The small copy of a screenshot that goes with Send Log (app/Madeira/BCDScreenshotShrink.swift, with the rules of BCDSessionCore.swift):
// the steps, the search with a stand-in encoder, and the real ImageIO copy of generated pictures.
import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import MadeiraCore

private let target = BCDScreenshotRules.uploadTargetBytes

@Suite("Screenshot copy: the steps")
struct ScreenshotStepTests {
    private func sizes(_ steps: [(edge: Int, quality: Double)]) -> [Int] { Set(steps.map { $0.edge }).sorted(by: >) }

    @Test("a large picture: 6 sizes by 4 qualities, from 1280 px at 0.75 to 640 px at 0.4")
    func large() throws {
        let big = BCDScreenshotShrink.steps(sourceLongEdge: 2000)
        #expect(big.count == 24)
        #expect(try #require(big.first) == (1280, 0.75))
        #expect(try #require(big.last) == (640, 0.4))
        #expect(sizes(big) == [1280, 1120, 960, 800, 720, 640])
    }

    @Test("the best quality at a size comes first, and no size comes back to a larger one")
    func order() {
        let big = BCDScreenshotShrink.steps(sourceLongEdge: 2000)
        #expect(zip(big, big.dropFirst()).allSatisfy { $0.edge > $1.edge || ($0.edge == $1.edge && $0.quality > $1.quality) })
    }

    @Test("a 900 px picture starts at its own size and never goes above it")
    func medium() {
        let mid = BCDScreenshotShrink.steps(sourceLongEdge: 900)
        #expect(mid.first?.edge == 900)
        #expect(mid.allSatisfy { $0.edge <= 900 })
        #expect(sizes(mid) == [900, 800, 720, 640])
    }

    @Test("a 320 px picture is one size at four qualities (never made larger)")
    func tiny() {
        let tiny = BCDScreenshotShrink.steps(sourceLongEdge: 320)
        #expect(tiny.count == 4)
        #expect(tiny.allSatisfy { $0.edge == 320 })
    }

    @Test("a picture of no size does not make a 0 px step")
    func nothing() {
        #expect(BCDScreenshotShrink.steps(sourceLongEdge: 0).allSatisfy { $0.edge >= 1 })
    }
}

@Suite("Screenshot copy: the search, with a stand-in encoder")
struct ScreenshotSearchTests {
    private let steps = BCDScreenshotShrink.steps(sourceLongEdge: 2000)
    private func size(_ edge: Int, _ q: Double) -> Int { Int(Double(edge * edge) * q / 4) }   // 1280 px at 0.75 = 307 KB ... 640 px at 0.4 = 40 KB

    private func search(target: Int) -> (copy: BCDScreenshotShrink.Copy?, asked: Int) {
        var asked = 0
        let copy = BCDScreenshotShrink.search(steps: steps, target: target) { edge, q in
            asked += 1
            return (Data(count: size(edge, q)), edge, edge / 2)
        }
        return (copy, asked)
    }

    @Test("it stops at the first copy at or under the target, and reports its size, quality and the steps it took")
    func stops() throws {
        let (copy, asked) = search(target: target)
        let won = try #require(copy)
        let expected = try #require(steps.firstIndex { size($0.edge, $0.quality) <= target })
        #expect(won.fits)
        #expect(won.data.count <= target)
        #expect(asked == expected + 1)
        #expect(won.tries == expected + 1)
        try #require(expected > 0)
        #expect(size(steps[expected - 1].edge, steps[expected - 1].quality) > target)   // the copy before it was over
        #expect(won.width == steps[expected].edge)
        #expect(won.quality == steps[expected].quality)
    }

    @Test("a picture that already fits is made once, at quality 0.75")
    func first() {
        let (copy, asked) = search(target: 10 << 20)
        #expect(copy?.tries == 1)
        #expect(asked == 1)
        #expect(copy?.quality == 0.75)
        #expect(copy?.fits == true)
    }

    @Test("when nothing fits, the floor's picture is what comes back, marked as over the target")
    func never() throws {
        let (copy, asked) = search(target: 100)
        let floor = try #require(copy)
        #expect(!floor.fits)
        #expect(floor.width == 640)
        #expect(floor.quality == 0.4)
        #expect(floor.tries == steps.count)
        #expect(asked == steps.count)
    }

    @Test("a step that could not be encoded is skipped, not counted")
    func skipped() {
        var calls = 0
        let copy = BCDScreenshotShrink.search(steps: steps, target: target) { edge, _ in
            calls += 1
            return calls < 3 ? nil : (Data(count: 10), edge, edge)
        }
        #expect(copy?.tries == 1)
        #expect(copy?.fits == true)
        #expect(calls == 3)
    }

    @Test("when nothing could be made, there is no copy")
    func noCopy() {
        #expect(BCDScreenshotShrink.search(steps: steps, target: target, encode: { _, _ in nil }) == nil)
    }
}

@Suite("Screenshot copy: generated pictures")
final class ScreenshotPictureTests {
    private let dir: URL

    init() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("bcd-shrink-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    deinit { try? FileManager.default.removeItem(at: dir) }

    /// The file of a picture of `w` x `h` pixels: a smooth gradient plus noise of the given strength (0 = none, 255 = white noise). Deterministic.
    private func picture(_ w: Int, _ h: Int, noise: Int, quality: Double = 0.85) throws -> URL {
        var state: UInt64 = 0x9E3779B97F4A7C15
        var pixels = [UInt8](repeating: 255, count: w * h * 4)
        for y in 0..<h {
            for x in 0..<w {
                let i = (y * w + x) * 4
                for c in 0..<3 {
                    state = state &* 6364136223846793005 &+ 1442695040888963407
                    let n = noise == 0 ? 0 : Int((state >> 33) % UInt64(noise + 1)) - noise / 2
                    let base = c == 0 ? 255 * x / w : (c == 1 ? 255 * y / h : 128)
                    pixels[i + c] = UInt8(max(0, min(255, base + n)))
                }
            }
        }
        let image = try pixels.withUnsafeMutableBytes {
            try #require(CGContext(data: $0.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                   space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)?.makeImage())
        }
        let url = dir.appendingPathComponent("picture.jpg")
        let out = try #require(CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(out, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        try #require(CGImageDestinationFinalize(out))
        return url
    }

    private func isWholeJPEG(_ d: Data) -> Bool {
        d.count > 4 && d[0] == 0xFF && d[1] == 0xD8 && d[2] == 0xFF && d[d.count - 2] == 0xFF && d[d.count - 1] == 0xD9
    }

    /// A phone's screen as a game shows it, 2000 px wide: smooth with a little grain.
    @Test("a 2000 px picture with grain becomes a whole JPEG of 100 KB or less, its shape kept, without metadata; the kept file is not touched")
    func grain() throws {
        let url = try picture(2000, 922, noise: 60)
        let before = try Data(contentsOf: url)
        let copy = try #require(BCDScreenshotShrink.smallCopy(of: url))
        #expect(copy.fits)
        #expect(copy.data.count <= target)
        #expect(isWholeJPEG(copy.data))
        #expect((640...1280).contains(max(copy.width, copy.height)))
        #expect(abs(Double(copy.width) / Double(copy.height) - 2000.0 / 922.0) < 0.02)
        #expect(try Data(contentsOf: url) == before)

        // It decodes as the size it says and carries no GPS, TIFF (make, model, time), IPTC or Apple block; the only Exif is its size and
        // colour space.
        let source = try #require(CGImageSourceCreateWithData(copy.data as CFData, nil))
        let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] ?? [:]
        #expect(props[kCGImagePropertyPixelWidth] as? Int == copy.width)
        #expect(props[kCGImagePropertyPixelHeight] as? Int == copy.height)
        for block in [kCGImagePropertyGPSDictionary, kCGImagePropertyTIFFDictionary, kCGImagePropertyIPTCDictionary, kCGImagePropertyMakerAppleDictionary] {
            #expect(props[block] == nil, "\(block)")
        }
        let exif = (props[kCGImagePropertyExifDictionary] as? [CFString: Any] ?? [:]).keys.map { $0 as String }
        #expect(Set(exif).isSubset(of: ["PixelXDimension", "PixelYDimension", "ColorSpace"]))
    }

    @Test("a smooth picture is made once, at 1280 px and quality 0.75")
    func smooth() throws {
        let copy = try #require(BCDScreenshotShrink.smallCopy(of: picture(2000, 922, noise: 0)))
        #expect(copy.tries == 1)
        #expect(copy.quality == 0.75)
        #expect(max(copy.width, copy.height) == 1280)
        #expect(copy.fits)
    }

    @Test("a portrait picture is limited on its height")
    func portrait() throws {
        let copy = try #require(BCDScreenshotShrink.smallCopy(of: picture(922, 2000, noise: 60)))
        #expect(copy.height <= 1280)
        #expect(copy.width < copy.height)
        #expect(copy.fits)
    }

    @Test("a picture smaller than the first step is never made larger")
    func small() throws {
        let copy = try #require(BCDScreenshotShrink.smallCopy(of: picture(320, 200, noise: 30)))
        #expect(copy.width == 320)
        #expect(copy.height == 200)
    }

    /// White noise is the hardest picture there is, and even it is under 100 KB at 640 px: the floor is not reached by a real screenshot.
    @Test("white noise 1600 px square ends under the target, at a lower size and quality; a target it cannot reach ends at the floor")
    func whiteNoise() throws {
        let url = try picture(1600, 1600, noise: 255, quality: 0.9)
        let hard = try #require(BCDScreenshotShrink.smallCopy(of: url))
        #expect(hard.fits)
        #expect(hard.data.count <= target)
        #expect(isWholeJPEG(hard.data))
        #expect(hard.tries > 1)

        // A target of 1 KB: 640 px, quality 0.4, marked over the target, every step tried.
        let floor = try #require(BCDScreenshotShrink.smallCopy(of: url, target: 1024))
        #expect(!floor.fits)
        #expect(floor.width == 640)
        #expect(floor.height == 640)
        #expect(floor.quality == 0.4)
        #expect(floor.data.count > 1024)
        #expect(isWholeJPEG(floor.data))
        #expect(floor.tries == BCDScreenshotShrink.steps(sourceLongEdge: 1600).count)
        #expect(floor.data.count <= BCDScreenshotRules.maxSendBytes)   // what the intake takes
    }

    @Test("a file that is not a picture, and one that is not there, give no copy")
    func noPicture() throws {
        let text = dir.appendingPathComponent("text.jpg")
        try Data("not a picture".utf8).write(to: text)
        #expect(BCDScreenshotShrink.smallCopy(of: text) == nil)
        #expect(BCDScreenshotShrink.smallCopy(of: dir.appendingPathComponent("gone.jpg")) == nil)
    }
}
