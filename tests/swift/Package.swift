// swift-tools-version: 6.0
// SPDX-License-Identifier: GPL-3.0-or-later
// Tests of the app's plain Swift files, run on the Mac: swift test --package-path tests/swift
// Sources/MadeiraCore holds symbolic links to the files of app/Madeira under test.
import PackageDescription

let package = Package(
    name: "MadeiraCore",
    platforms: [.macOS(.v15)],
    targets: [
        .target(name: "MadeiraCore"),
        .testTarget(name: "MadeiraCoreTests", dependencies: ["MadeiraCore"]),
    ],
    swiftLanguageModes: [.v5]
)
