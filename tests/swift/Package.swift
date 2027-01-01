// swift-tools-version: 6.0
// SPDX-License-Identifier: GPL-3.0-or-later
// Tests of the app's plain Swift files, its controller slots, its MIDI output, its fault reports and decisions of its ntdll and wineserver, run on the Mac: swift test --package-path tests/swift
// Sources/MadeiraCore holds symbolic links to the files of app/Madeira under test; Sources/MadeiraWinios builds
// app/Madeira/Winios/WiniosGamepad.c; Sources/MadeiraMidi builds build/ntdll-unix/bcd_midi_ios.c and bcd_midi_synth_ios.m, the
// synthesizer with its offline renderer; Sources/MadeiraFaultDiag builds the fault reports of build/ntdll-unix (ios_*_diag.h);
// Sources/MadeiraNtdll builds decisions of build/ntdll-unix (ios_hint_storm.h, ios_thr_isolate.h, ios_zero_bits.h, ios_exit_code.h,
// ios_exiting_status.h, ios_totalphys_cap.h, ios_va_pressure.h, ios_wow_mono.h, ios_cage_release.h, ios_guard_neighbour.h, ios_audio_period.h,
// ios_jit_image_layout.h, ios_rtcs_cap.h, ios_env_with.h, ios_thin_config.h), one of build/wineserver (map_name_ios.h), one of
// build/win32u-unix (ios_client_edge.h) and the aux-IAT heal (ios_aux_iat_heal.h, ios_jit_translate.h).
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
        .target(name: "MadeiraFaultDiag"),
        .testTarget(name: "MadeiraFaultDiagTests", dependencies: ["MadeiraFaultDiag"]),
        .target(name: "MadeiraNtdll"),
        .testTarget(name: "MadeiraNtdllTests", dependencies: ["MadeiraNtdll"]),
    ],
    swiftLanguageModes: [.v5]
)
