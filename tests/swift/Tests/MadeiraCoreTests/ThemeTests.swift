// SPDX-License-Identifier: GPL-3.0-only
// Copyright 2026 creeper4004
// BCD Material: additional terms under GPL-3.0 section 7 apply; see LICENSE-BCD.md.
// Modified by BCD on 2026-12-03 to cover in-place design switches and existing 727 profiles.

// The colour profiles (app/Madeira/BCDThemeCore.swift, BCDTheme.swift) with the app's own BCDThemes.json: presets, generated palettes,
// observation, what is kept in the preferences, the Arcade design's bar and dark mode, import, and invalid input.
import Foundation
import Observation
import Testing
@testable import MadeiraCore

private let root = (0..<5).reduce(URL(fileURLWithPath: #filePath)) { url, _ in url.deletingLastPathComponent() }

private func bundledPresets() throws -> [BCDThemeProfile] {
    try JSONDecoder().decode([BCDThemeProfile].self, from: Data(contentsOf: root.appendingPathComponent("app/Madeira/BCDThemes.json")))
}

private let profileKey = "bcd.appearance.v1"
private let steps = [0.0, 0.25, 0.5, 0.75, 1.0]
private let everyMainColor = steps.flatMap { r in steps.flatMap { g in steps.map { b in BCDThemeRGB(red: r, green: g, blue: b) } } }

private final class Counter { var value = 0 }

/// Preferences of its own for each test, in a temporary folder (a suite's name may be a path), removed with it.
@MainActor private final class Preferences {
    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent("bcd-theme-\(UUID().uuidString)")
    let suite: String
    let defaults: UserDefaults
    let presets: [BCDThemeProfile]

    init() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        suite = folder.appendingPathComponent("preferences").path
        defaults = try #require(UserDefaults(suiteName: suite))
        presets = try bundledPresets()
    }

    deinit {
        UserDefaults.standard.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: folder)
    }

    /// The design and the store as an app start reads them.
    func design(systemDark: Bool? = nil) -> BCDInterfaceDesign { BCDInterfaceDesign(defaults: defaults, systemDark: systemDark) }
    func store(_ design: BCDInterfaceDesign) -> BCDThemeStore { BCDThemeStore(defaults: defaults, presets: presets, design: design) }
    /// A store read back from the preferences, with the shared design.
    func reloaded() -> BCDThemeStore { BCDThemeStore(defaults: defaults, presets: presets) }
}

/// How often what `read` reads changes while `change` runs (observation reports the first change only).
@MainActor private func updates(of read: () -> Void, during change: () -> Void) -> Int {
    let counter = Counter()
    withObservationTracking(read) { counter.value += 1 }
    change()
    return counter.value
}

@Suite("Colour profiles: the palettes")
struct ThemePaletteTests {
    @Test("every bundled profile round-trips through its file")
    func roundTrip() throws {
        let presets = try bundledPresets()
        #expect(!presets.isEmpty)
        for p in presets { #expect(try BCDThemeProfile.decode(p.encoded()) == p, "\(p.name)") }
    }

    @Test("both Arcade palettes are valid, with strong contrast for highlights", arguments: [BCDThemeProfile.edition, .editionDark])
    func arcade(profile: BCDThemeProfile) throws {
        _ = try profile.validated()
        #expect(profile.rgb("ground").contrast(with: profile.rgb("accentSoft")) >= 7)
        #expect(profile.arcadeBackdropTint != profile.rgb("ground"))   // a visible gradient
    }

    @Test("text stays readable all across the backdrop's gradient")
    func backdrop() throws {
        for profile in try bundledPresets() + [.edition, .editionDark] {
            for amount in stride(from: 0.0, through: 1.0, by: 0.05) {
                let background = profile.rgb("ground").mixed(with: profile.arcadeBackdropTint, amount: amount)
                for role in ["text", "textSoft", "accentSoft"] {
                    #expect(background.contrast(with: profile.rgb(role)) >= 4.5, "\(profile.name), \(role), \(amount)")
                }
            }
        }
    }

    @Test("a palette generated from any main colour is valid")
    func generated() throws {
        #expect(everyMainColor.count == 125)
        for main in everyMainColor {
            #expect(throws: Never.self, "\(main.hex)") { try BCDThemeProfile.generated(main: main).validated() }
        }
    }

    @Test("a file that is not a profile, or is over 64 KB, is refused",
          arguments: [Data("{}".utf8), Data(repeating: 32, count: 65_537), Data("not json".utf8)])
    func badFile(data: Data) {
        #expect(throws: (any Error).self) { try BCDThemeProfile.decode(data) }
    }

    @Test("a bad hex colour is refused", arguments: ["accent", "surface", "text"])
    func badHex(field: String) throws {
        var p = try #require(bundledPresets().first)
        p.colors[field] = "#GG0000"
        #expect(throws: (any Error).self) { try p.validated() }
    }

    @Test("a future format and invisible text are refused")
    func badProfile() {
        var unsupported = BCDThemeProfile.original
        unsupported.version = 2
        #expect(throws: (any Error).self) { try unsupported.validated() }
        var invisible = BCDThemeProfile.original
        invisible.colors["text"] = invisible.colors["surface"]
        #expect(throws: (any Error).self) { try invisible.validated() }
    }
}

@Suite("Colour profiles: the Arcade design") @MainActor
struct ThemeDesignTests {
    private let preferences: Preferences
    private let design: BCDInterfaceDesign
    private let store: BCDThemeStore
    private var defaults: UserDefaults { preferences.defaults }

    init() throws {
        preferences = try Preferences()
        design = preferences.design()
        store = preferences.store(design)
    }

    @Test("first start: Arcade Paper over the original look, the bar on the right, the library as a list, and nothing written")
    func firstStart() {
        #expect(store.current == .original)
        #expect(design.edition)
        #expect(store.displayed == .edition)
        #expect(defaults.persistentDomain(forName: preferences.suite)?.isEmpty != false)
        #expect(design.railPosition == .right)
        #expect(store.railColor.hex == "#234AE3")
        #expect(design.libraryLayout == .list)
    }

    @Test("a bar position and its layout survive a restart", arguments: [
        (BCDInterfaceDesign.RailPosition.top, true), (.bottom, true), (.system, false),
    ])
    func railPosition(position: BCDInterfaceDesign.RailPosition, horizontal: Bool) {
        design.railPosition = position
        let saved = preferences.design().railPosition
        #expect(saved == position)
        #expect(saved.isHorizontal == horizontal)
    }

    @Test("the gallery and an explicitly selected right bar survive a restart, and so does the left one")
    func layout() {
        design.railPosition = .system
        design.libraryLayout = .gallery
        design.railPosition = .right
        let existing = preferences.design()
        #expect(existing.libraryLayout == .gallery)
        #expect(existing.railPosition == .right)
        design.railPosition = .left
        #expect(preferences.design().railPosition == .left)
    }

    @Test("the bar's colour is kept for Light and Dark apart, with icons that can be read on it")
    func railColor() throws {
        design.setRail(BCDThemeRGB(hex: "#F9E95E"), dark: false)
        #expect(store.railInk.hex == "#000000")            // light fills get dark icons
        store.setArcadeDark(true)
        #expect(store.railOverride == nil)
        #expect(store.railColor.hex == "#23252A")          // dark defaults to graphite
        #expect(store.railInk.hex == "#FFFFFF")
        #expect(store.railIconBacking == nil)              // which needs no patch under the icons
        design.setRail(BCDThemeRGB(hex: "#777777"), dark: true)
        #expect(try #require(store.railIconBacking).contrast(with: store.railInk) >= 6)
        design.setRail(BCDThemeRGB(hex: "#530B48"), dark: true)
        store.setArcadeDark(false)
        #expect(store.railColor.hex == "#F9E95E")          // changing Dark leaves Light's alone
        design.setRail(nil, dark: false)
        #expect(store.railColor.hex == "#234AE3")          // a reset is for the current one only
        #expect(preferences.design().darkRail?.hex == "#530B48")
    }

    @Test("icons are readable on a bar of any colour", arguments: [false, true])
    func railInk(dark: Bool) {
        store.setArcadeDark(dark)
        #expect(store.isDark == dark)
        for fill in everyMainColor {
            design.setRail(fill, dark: dark)
            #expect(store.railColor.contrast(with: store.railInk) >= 4.5, "\(fill.hex)")
            if let backing = store.railIconBacking { #expect(backing.contrast(with: store.railInk) >= 5.5, "\(fill.hex)") }
        }
    }

    @Test("invalid preferences use the defaults")
    func invalid() {
        design.railPosition = .left
        design.libraryLayout = .gallery
        defaults.set("bad", forKey: "bcd.interface.arcade.rail.light")
        defaults.set("unknown", forKey: "bcd.interface.arcade.rail.position")
        defaults.set("unknown", forKey: "bcd.interface.arcade.library.layout")
        let repaired = preferences.design()
        #expect(repaired.railPosition == .right)
        #expect(repaired.lightRail == nil)
        #expect(repaired.libraryLayout == .list)
    }

    @Test("Classic shows the profile again, redraws once, survives a restart and writes no profile")
    func classic() {
        #expect(updates(of: { _ = store.displayed }, during: { design.edition = false }) == 1)
        #expect(store.displayed == .original)
        #expect(!preferences.design().edition)
        #expect(defaults.data(forKey: profileKey) == nil)
    }

    @Test("a profile saved without the Arcade palette key: Paper is shown over it, and Classic brings back its exact colours")
    func savedProfile() {
        store.select("ocean")
        let originalState = defaults.data(forKey: profileKey)
        defaults.removeObject(forKey: "bcd.appearance.useEditionPalette")
        let upgraded = preferences.store(design)
        #expect(upgraded.current.id == "ocean")
        #expect(upgraded.displayed == .edition)
        upgraded.select("bcd-arcade")
        #expect(upgraded.displayed == .edition)
        design.edition = false
        #expect(upgraded.displayed.id == "ocean")
        #expect(defaults.data(forKey: profileKey) == originalState)

        design.edition = true
        upgraded.setArcadeDark(true)
        #expect(upgraded.displayed == .editionDark)
        #expect(preferences.design().dark)
        #expect(preferences.store(preferences.design()).displayed == .editionDark)   // after a cold start
        design.edition = false
        #expect(upgraded.displayed.id == "ocean")
        #expect(defaults.data(forKey: profileKey) == originalState)
        design.edition = true
        #expect(upgraded.displayed == .editionDark)
        upgraded.setArcadeDark(false)
        #expect(upgraded.displayed == .edition)
        #expect(!preferences.design().dark)
    }
}

@Suite("Colour profiles: following the system's appearance") @MainActor
struct ThemeSystemAppearanceTests {
    private let preferences: Preferences
    private let design: BCDInterfaceDesign
    private let store: BCDThemeStore
    private let darkKey = "bcd.interface.arcade.dark"

    init() throws {
        preferences = try Preferences()
        design = preferences.design(systemDark: true)
        store = preferences.store(design)
    }

    @Test("a first launch in system dark uses Arcade Dark with the graphite bar, without writing a choice")
    func firstLaunch() {
        #expect(store.displayed == .editionDark)
        #expect(store.isDark)
        #expect(store.railColor.hex == "#23252A")
        #expect(preferences.defaults.object(forKey: darkKey) == nil)
    }

    @Test("without a choice, Arcade follows the system live, both ways")
    func follows() {
        #expect(updates(of: { _ = store.displayed }, during: { design.systemDark = false }) == 1)
        #expect(store.displayed == .edition)
        #expect(!store.isDark)
        #expect(store.railColor.hex == "#234AE3")
        design.systemDark = true
        #expect(store.displayed == .editionDark)
        #expect(store.isDark)
    }

    @Test("an explicit Light is kept, and stays when the system is dark; Classic ignores the system")
    func explicit() {
        store.setArcadeDark(false)
        #expect(preferences.defaults.object(forKey: darkKey) as? Bool == false)
        #expect(store.displayed == .edition)
        design.systemDark = true
        #expect(store.displayed == .edition)
        #expect(!preferences.design(systemDark: true).dark)
        design.edition = false
        #expect(store.displayed == .original)
        #expect(store.isDark)
    }
}

@Suite("Colour profiles: choosing, saving, importing") @MainActor
struct ThemeStoreTests {
    private let preferences: Preferences
    private let store: BCDThemeStore

    init() throws {
        preferences = try Preferences()
        store = preferences.store(preferences.design())
    }

    /// A file with these bytes while `body` runs.
    private func withFile(_ data: Data, _ body: (URL) throws -> Void) throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".json")
        try data.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        try body(url)
    }

    @Test("selecting a profile redraws once, sets the bar's brightness and is kept")
    func select() {
        #expect(updates(of: { _ = store.current.rgb("accent").hex }, during: { store.select("ocean") }) == 1)
        #expect(store.isDark)
        #expect(store.railColor.hex == "#23252A")
        #expect(preferences.reloaded().current.id == "ocean")
    }

    @Test("a main colour becomes a draft that is kept, and a saved profile that can be selected")
    func custom() async throws {
        store.select("ocean")
        store.setMainColor(try #require(BCDThemeRGB(hex: "#FFFF00")))
        // The write waits 0.2 s for the next change of a colour wheel.
        for _ in 0..<100 where preferences.reloaded().current.seed != "#FFFF00" { try await Task.sleep(for: .milliseconds(50)) }
        #expect(preferences.reloaded().current.seed == "#FFFF00")
        try store.saveAs("My yellow")
        let savedID = store.current.id
        store.select("forest")
        #expect(store.current.id == "forest")
        store.select(savedID)
        #expect(store.current.name == "My yellow")
    }

    @Test("an import does not take a bundled profile's place, and deleting it leaves the other saved ones")
    func importAndDelete() throws {
        try store.saveAs("Mine")
        let bundled = preferences.presets[0]
        try withFile(bundled.encoded()) { try store.importProfile($0) }
        #expect(store.current.id != bundled.id)
        #expect(store.current.name == bundled.name)
        store.deleteCurrent()
        #expect(store.current == .original)
        #expect(store.saved.count == 1)
    }

    @Test("a failed import leaves the current palette as it is")
    func badImport() throws {
        store.select("ocean")
        let old = store.current
        try withFile(Data("{}".utf8)) { url in
            #expect(throws: (any Error).self) { try store.importProfile(url) }
        }
        #expect(store.current == old)
    }

    @Test("corrupt preferences start with the original look")
    func corrupt() {
        store.select("ocean")
        preferences.defaults.set(Data("corrupted".utf8), forKey: profileKey)
        #expect(preferences.reloaded().current == .original)
    }
}
