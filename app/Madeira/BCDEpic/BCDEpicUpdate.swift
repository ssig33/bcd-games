// SPDX-License-Identifier: GPL-3.0-only
// Copyright 2026 thebcd69 (BCD)
// BCD Material: additional terms under GPL-3.0 section 7 apply; see LICENSE-BCD.md.

import CryptoKit
import Foundation
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

// Updating and repairing an installed Epic game. The plan holds only the files the installed game lacks or has wrong, and of
// those files only the chunks the device does not have are fetched: the others are copied from the game's own files
// (BCDContentLocal). The finished files go into the game's folder one rename at a time (BCDContentFolder.merge).
// Foundation only (the host checks compile it).
//
// What decides whether a file is already right:
// - an update: the installed build's manifest (kept beside the record) and the new one name the same SHA-1 for it, and it is on
//   the disk at its size. The disk is not read. When the kept manifest cannot be read, every file is checked as a repair does.
// - a repair: the file on the disk has the SHA-1 the manifest names.

/// What a job on an Epic game is.
enum BCDEpicJobKind: String, Codable, Equatable {
    case install, update, repair
}

enum BCDEpicUpdate {
    /// The installed game an update or a repair starts from.
    struct Current: Sendable {
        /// `.update` or `.repair`.
        var kind: BCDEpicJobKind
        /// The game's folder on the device.
        var folder: URL
        /// The installed build's manifest file and the SHA-1 its record names.
        var manifestFile: URL
        var manifestHash: String
        /// Bytes read and bytes to read, while files are being checked.
        var report: @Sendable (Int64, Int64) -> Void = { _, _ in }
    }

    /// What a build changes in an installed game.
    struct Delta {
        var kind: BCDEpicJobKind
        var folder: URL
        /// The new manifest's files the game has right already, by folded path, as the device spells them.
        var current: [String: String] = [:]
        var currentBytes: Int64 = 0
        /// The installed build's files the new one no longer has.
        var removed: [String] = []
        /// Where the game's files hold bytes of a chunk, by the chunk's name.
        fileprivate var held: [String: [Held]] = [:]
    }

    /// A slice of a chunk in a file of the game.
    fileprivate struct Held {
        var chunkOffset: Int64
        var length: Int64
        var place: BCDContentLocal.Place
    }

    /// Whether Epic offers another build than the installed one: by the manifest's checksum, or by the version when Epic names none.
    static func isNewer(_ build: BCDEpicBuild, than record: BCDEpicInstallRecord) -> Bool {
        if let hash = build.manifestHash { return hash != record.manifestHash }
        return build.buildVersion != record.buildVersion
    }

    // MARK: Comparing

    /// Compares `manifest` with the installed game. Reads the game's files for a repair, and for an update whose kept manifest
    /// cannot be read. Not on the main thread.
    static func delta(_ manifest: BCDEpicManifest, current: Current) async throws -> Delta {
        var delta = Delta(kind: current.kind, folder: current.folder)
        let disk = files(in: current.folder)
        let installed = keptManifest(current)
        if installed == nil, current.kind == .update {
            BCDEpicLog.write("[epic-install] the installed build's manifest was not read; every file is checked")
        }
        var changed: [BCDEpicManifest.File] = []
        if current.kind == .update, let installed {
            var before: [String: [UInt8]] = [:]
            for file in installed.files where file.symlinkTarget.isEmpty { before[fold(file.name)] = file.sha1 }
            for file in manifest.files where file.symlinkTarget.isEmpty {
                let name = fold(file.name)
                if let there = disk[name], there.size == file.size, hasDigest(file.sha1), before[name] == file.sha1 {
                    delta.current[name] = there.path
                    delta.currentBytes += file.size
                } else {
                    changed.append(file)
                }
            }
            let wanted = chunkIndexes(changed, of: manifest)
            // The old files as the old build cut them. One the game has since changed fails its new file's checksum and is fetched.
            for file in installed.files where file.symlinkTarget.isEmpty {
                guard let there = disk[fold(file.name)], there.size == file.size else { continue }
                delta.hold(file, of: installed, at: there.path, only: wanted) { _, _ in true }
            }
        } else {
            let listed = manifest.files.filter { $0.symlinkTarget.isEmpty }
            let total = listed.reduce(Int64(0)) { $0 + (disk[fold($1.name)] == nil ? 0 : $1.size) }
            var read: Int64 = 0
            var right: [(file: BCDEpicManifest.File, path: String)] = []
            for file in listed {
                try Task.checkCancellation()
                let name = fold(file.name)
                if let there = disk[name], there.size == file.size, hasDigest(file.sha1),
                   try sha1(current.folder.appendingPathComponent(there.path), from: 0, count: file.size) == file.sha1 {
                    delta.current[name] = there.path
                    delta.currentBytes += file.size
                    right.append((file, there.path))
                } else {
                    changed.append(file)
                }
                if disk[name] != nil { read += file.size }
                current.report(read, total)
            }
            let wanted = chunkIndexes(changed, of: manifest)
            for (file, path) in right { delta.hold(file, of: manifest, at: path, only: wanted) { _, _ in true } }
            // A damaged file: the parts that are whole chunks are checked one by one, and the good ones are kept.
            for file in changed {
                guard let there = disk[fold(file.name)] else { continue }
                let url = current.folder.appendingPathComponent(there.path)
                try delta.hold(file, of: manifest, at: there.path, only: wanted) { part, offset in
                    let chunk = manifest.chunks[part.chunk]
                    guard part.offset == 0, part.size == chunk.window, hasDigest(chunk.sha1), offset + part.size <= there.size else { return false }
                    return try sha1(url, from: offset, count: part.size) == chunk.sha1
                }
            }
        }
        if let installed {
            let now = Set(manifest.files.map { fold($0.name) })
            delta.removed = installed.files.filter { $0.symlinkTarget.isEmpty && !now.contains(fold($0.name)) }.map { fold($0.name) }.sorted()
        }
        BCDEpicLog.write("[epic-install] compared kind=\(current.kind.rawValue) files=\(manifest.files.count) right=\(delta.current.count) removed=\(delta.removed.count)")
        return delta
    }

    /// The chunks of `plan` whose every part the game's files hold, for files that have a checksum to prove it.
    static func local(_ plan: BCDContentPlan, _ delta: Delta) -> BCDContentLocal? {
        guard !delta.held.isEmpty else { return nil }
        let index = BCDContentPlan.Index(plan)
        var local = BCDContentLocal(folder: delta.folder, places: [:])
        var bytes: Int64 = 0
        for (c, chunk) in plan.chunks.enumerated() {
            guard let held = delta.held[name(ofLocator: chunk.locator)] else { continue }
            var places: [BCDContentLocal.Place] = []
            let parts = plan.parts[index.partRanges[c]]
            for part in parts {
                guard plan.files[part.file].digest != nil,
                      let from = held.first(where: { $0.chunkOffset <= part.chunkOffset && part.chunkOffset + part.length <= $0.chunkOffset + $0.length })
                else { break }
                places.append(.init(path: from.place.path, offset: from.place.offset + part.chunkOffset - from.chunkOffset))
            }
            guard places.count == parts.count else { continue }
            local.places[c] = places
            bytes += chunk.fetchSize
        }
        BCDEpicLog.write("[epic-install] chunks=\(plan.chunks.count) on-device=\(local.places.count) to-fetch=\(plan.downloadBytes - bytes)")
        return local.places.isEmpty ? nil : local
    }

    // MARK: Helpers

    /// A manifest path as the comparisons key it: '/' between folders, letter case aside.
    static func fold(_ name: String) -> String { BCDContentPaths.fold(name.replacingOccurrences(of: "\\", with: "/")) }

    /// A chunk's file name, the same in every build that uses the chunk.
    fileprivate static func name(ofLocator locator: String) -> String { locator.split(separator: "/").last.map(String.init) ?? locator }

    private static func hasDigest(_ sha1: [UInt8]) -> Bool { sha1.contains { $0 != 0 } }

    private static func chunkIndexes(_ files: [BCDEpicManifest.File], of manifest: BCDEpicManifest) -> Set<String> {
        var indexes = Set<Int>()
        for file in files { for part in file.parts where part.size > 0 { indexes.insert(part.chunk) } }
        return Set(indexes.map { BCDEpicContent.chunkName(manifest.chunks[$0]) })
    }

    /// The installed build's manifest, when the kept file is the one the record names.
    private static func keptManifest(_ current: Current) -> BCDEpicManifest? {
        guard let data = try? Data(contentsOf: current.manifestFile), BCDHasher.hex(.sha1, of: data) == current.manifestHash else { return nil }
        return try? BCDEpicManifest.parse(data)
    }

    /// The regular files under `folder` by folded path: their spelling and size. Symbolic links are not followed.
    private static func files(in folder: URL) -> [String: (path: String, size: Int64)] {
        var out: [String: (path: String, size: Int64)] = [:]
        guard let list = FileManager.default.enumerator(atPath: folder.path) else { return out }
        while let path = list.nextObject() as? String {
            guard let attributes = list.fileAttributes, attributes[.type] as? FileAttributeType == .typeRegular else { continue }
            out[BCDContentPaths.fold(path)] = (path, (attributes[.size] as? NSNumber)?.int64Value ?? 0)
        }
        return out
    }

    /// The SHA-1 of `count` bytes of a file, read in 1 MiB pieces; nil when it cannot be read or ends early. Throws only when cancelled.
    private static func sha1(_ url: URL, from start: Int64, count: Int64) throws -> [UInt8]? {
        let fd = open(url.path, O_RDONLY | O_NOFOLLOW)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        var buffer = [UInt8](repeating: 0, count: Int(min(max(count, 1), 1 << 20)))
        var hasher = Insecure.SHA1()
        var done: Int64 = 0
        while done < count {
            try Task.checkCancellation()
            let n = buffer.withUnsafeMutableBytes { pread(fd, $0.baseAddress!, min($0.count, Int(count - done)), off_t(start + done)) }
            if n < 0, errno == EINTR { continue }
            guard n > 0 else { return nil }
            buffer.withUnsafeBytes { hasher.update(bufferPointer: UnsafeRawBufferPointer(rebasing: $0[0..<n])) }
            done += Int64(n)
        }
        return Array(hasher.finalize())
    }
}

extension BCDEpicUpdate.Delta {
    /// Notes where `file`, on the device at `path`, holds the wanted chunks' bytes: the parts `good` accepts (a part and its offset in the file).
    fileprivate mutating func hold(_ file: BCDEpicManifest.File, of manifest: BCDEpicManifest, at path: String, only wanted: Set<String>,
                                   good: (BCDEpicManifest.Part, Int64) throws -> Bool) rethrows {
        var offset: Int64 = 0
        for part in file.parts {
            defer { offset += part.size }
            guard part.size > 0 else { continue }
            let name = BCDEpicContent.chunkName(manifest.chunks[part.chunk])
            guard wanted.contains(name), try good(part, offset) else { continue }
            held[name, default: []].append(.init(chunkOffset: part.offset, length: part.size, place: .init(path: path, offset: offset)))
        }
    }
}
