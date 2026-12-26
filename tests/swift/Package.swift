// swift-tools-version: 6.0
// SPDX-License-Identifier: GPL-3.0-or-later
// Tests of the app's plain Swift files, its controller slots and its MIDI output, run on the Mac: swift test --package-path tests/swift
// Sources/MadeiraCore holds symbolic links to the files of app/Madeira under test; Sources/MadeiraWinios builds
// app/Madeira/Winios/WiniosGamepad.c; Sources/MadeiraMidi builds build/ntdll-unix/bcd_midi_ios.c and bcd_midi_synth_ios.m, the
// synthesizer with its offline renderer.
import PackageDescription

let package = Package(
    name: "MadeiraCore",
    platforms: [.macOS(.v15)],
    targets: [
        .target(name: "MadeiraCore"),
        .testTarget(name: "MadeiraCoreTests", dependencies: ["MadeiraCore", "MadeiraWinios"]),
        .target(name: "MadeiraWinios", cSettings: [.unsafeFlags(["-Wall", "-Wextra", "-Werror"])]),
        .target(name: "MadeiraMidi", cSettings: [.define("BCD_SYNTH_OFFLINE")],
                linkerSettings: [.linkedFramework("AVFoundation"), .linkedFramework("AudioToolbox")]),
        .testTarget(name: "MadeiraMidiTests", dependencies: ["MadeiraMidi"]),
    ],
    swiftLanguageModes: [.v5]
)
