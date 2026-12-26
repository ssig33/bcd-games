// SPDX-License-Identifier: GPL-3.0-only
// Copyright 2026 thebcd69 (BCD)
// BCD Material: additional terms under GPL-3.0 section 7 apply; see LICENSE-BCD.md.

import Foundation
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

/// An installed game's folder, for the stores that update and repair a game in place: finding a file in it whatever the
/// letter case, and laying a plan's staged files over it one rename at a time, so a file is the old one or the new one,
/// never half. Foundation only (the host checks compile it).
enum BCDContentFolder {
    /// A Windows-cased relative path as the device spells it: the device's files are case-sensitive
    /// and a build may spell a folder differently from an earlier one or from its own manifest. nil when it is
    /// not there.
    static func onDisk(_ relative: String, in folder: URL, directory: Bool) -> String? {
        guard !relative.isEmpty else { return directory ? "" : nil }
        var spelled: [String] = []
        var at = folder
        let pieces = relative.split(separator: "/").map(String.init)
        for (i, piece) in pieces.enumerated() {
            let names = (try? FileManager.default.contentsOfDirectory(atPath: at.path)) ?? []
            guard let name = names.first(where: { $0 == piece }) ?? names.first(where: { $0.lowercased() == piece.lowercased() }) else {
                return nil
            }
            spelled.append(name)
            at = at.appendingPathComponent(name)
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: at.path, isDirectory: &isDirectory),
                  isDirectory.boolValue == (i < pieces.count - 1 || directory) else { return nil }
        }
        return spelled.joined(separator: "/")
    }

    /// The file at `relative` ('/'-separated, letter case free: the device's files are case-sensitive) under `folder`, when it is
    /// a regular file; nil otherwise. Symbolic links are not followed.
    static func existing(_ relative: String, in folder: URL) -> URL? {
        guard let spelled = onDisk(relative, in: folder, directory: false) else { return nil }
        let url = folder.appendingPathComponent(spelled)
        var info = stat()
        guard lstat(url.path, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG else { return nil }
        return url
    }

    struct MergeResult: Equatable {
        var replaced = 0
        var added = 0
        var removed = 0
    }

    /// The files of `plan` in `stage` go into `folder` (a rename each, over the file there, which is replaced atomically); the
    /// files in `remove` ('/'-separated, the old build's, letter case free) are deleted from it. The device's spelling of a
    /// folder or file that is already there is kept. Throws without touching the rest when a file cannot be placed.
    static func merge(_ plan: BCDContentPlan, stage: URL, into folder: URL, remove: [String]) throws -> MergeResult {
        let fm = FileManager.default
        var result = MergeResult()
        for file in plan.files {
            let source = stage.appendingPathComponent(file.path)
            var info = stat()
            guard lstat(source.path, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG, Int64(info.st_size) == file.size else {
                throw BCDContentError.io(ENOENT)
            }
            // The folders: each as the device already spells it, else as the plan does.
            var directory = folder
            let parts = file.path.split(separator: "/").map(String.init)
            for part in parts.dropLast() {
                let names = (try? fm.contentsOfDirectory(atPath: directory.path)) ?? []
                let name = names.first { $0 == part } ?? names.first { $0.lowercased() == part.lowercased() } ?? part
                directory = directory.appendingPathComponent(name, isDirectory: true)
                var isDirectory: ObjCBool = false
                if fm.fileExists(atPath: directory.path, isDirectory: &isDirectory) {
                    guard isDirectory.boolValue else { throw BCDContentError.pathClash }
                } else {
                    try fm.createDirectory(at: directory, withIntermediateDirectories: false)
                }
            }
            let last = parts[parts.count - 1]
            let names = (try? fm.contentsOfDirectory(atPath: directory.path)) ?? []
            let existing = names.first { $0 == last } ?? names.first { $0.lowercased() == last.lowercased() }
            let target = directory.appendingPathComponent(existing ?? last)
            var targetInfo = stat()
            if lstat(target.path, &targetInfo) == 0, (targetInfo.st_mode & S_IFMT) == S_IFDIR { throw BCDContentError.pathClash }
            guard rename(source.path, target.path) == 0 else { throw BCDContentError.io(errno) }
            if existing == nil { result.added += 1 } else { result.replaced += 1 }
        }
        for path in remove {
            guard let url = existing(path, in: folder) else { continue }
            if (try? fm.removeItem(at: url)) != nil { result.removed += 1 }
        }
        return result
    }
}
