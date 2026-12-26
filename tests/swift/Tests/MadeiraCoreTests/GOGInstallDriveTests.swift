// SPDX-License-Identifier: GPL-3.0-only
// Copyright 2026 thebcd69 (BCD)
// BCD Material: additional terms under GPL-3.0 section 7 apply; see LICENSE-BCD.md.
import Foundation
import Testing
@testable import MadeiraCore

/// The tests that finish an install on a drive (in GOGSetupTests.swift and GOGUpdateTests.swift). `BCDInstallRoot.hostDrive` is one
/// variable for the whole process, so they run one at a time, and no other suite may replace it.
@Suite("GOG: finishing on the drive", .serialized)
struct GOGInstallDriveTests {
    let work: TemporaryFolder

    init() throws { work = try TemporaryFolder() }

    /// Runs `body` with every drive letter on `drive`.
    func withDrive(_ drive: URL, _ body: () throws -> Void) rethrows {
        let before = BCDInstallRoot.hostDrive
        BCDInstallRoot.hostDrive = { _ in drive }
        defer { BCDInstallRoot.hostDrive = before }
        try body()
    }
}
