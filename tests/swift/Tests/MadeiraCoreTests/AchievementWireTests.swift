// SPDX-License-Identifier: GPL-3.0-only
// Copyright 2026 thebcd69 (BCD)
// BCD Material: additional terms under GPL-3.0 section 7 apply; see LICENSE-BCD.md.
// Steam achievements (app/Madeira/BCDAchievements/BCDAchievementWire.swift): the rows made from a game's schema and the
// user's state, the icon addresses and the request bytes.
import Foundation
import Testing
@testable import MadeiraCore

private let imageBase = "https://shared.fastly.steamstatic.com/community_assets/images/apps/35140/"

private func entry(_ key: UInt32, _ title: String, hidden: Bool = false, group: UInt32 = 0) -> Data {
    var e = ProtobufEncoder()
    e.writeString(fieldNumber: 2, value: title)
    e.writeString(fieldNumber: 3, value: "Description")
    e.writeString(fieldNumber: 4, value: "https://cdn.cloudflare.steamstatic.com/image.jpg")
    e.writeString(fieldNumber: 5, value: "https://cdn.cloudflare.steamstatic.com/gray.jpg")
    e.writeBool(fieldNumber: 6, value: hidden)
    e.writeUInt32(fieldNumber: 8, value: key)
    e.writeUInt32(fieldNumber: 11, value: group)
    return e.data
}

private func state(_ key: UInt32, unlocked: Bool) -> Data {
    var e = ProtobufEncoder()
    e.writeUInt32(fieldNumber: 1, value: key)
    e.writeBool(fieldNumber: 2, value: unlocked)
    if unlocked { e.writeFixed32(fieldNumber: 3, value: 12345) }
    return e.data
}

/// A plain achievement, a secret one, and one of a DLC group.
private func schemaBytes() -> Data {
    var s = ProtobufEncoder()
    s.writeSubmessage(fieldNumber: 1, value: entry(1, "First"))
    s.writeSubmessage(fieldNumber: 1, value: entry(2, "Secret", hidden: true))
    s.writeSubmessage(fieldNumber: 1, value: entry(3, "DLC", group: 9))
    var group = ProtobufEncoder()
    group.writeUInt32(fieldNumber: 1, value: 9)
    group.writeUInt32(fieldNumber: 3, value: 100)
    group.writeBool(fieldNumber: 7, value: true)
    s.writeSubmessage(fieldNumber: 3, value: group.data)
    s.writeUInt32(fieldNumber: 4, value: 42)
    return s.data
}

/// The first is locked, the other two are unlocked.
private func userBytes(achievableDLC: Bool = false) -> Data {
    var u = ProtobufEncoder()
    u.writeSubmessage(fieldNumber: 1, value: state(1, unlocked: false))
    u.writeSubmessage(fieldNumber: 1, value: state(2, unlocked: true))
    u.writeSubmessage(fieldNumber: 1, value: state(3, unlocked: true))
    u.writeUInt32(fieldNumber: 3, value: 42)
    if achievableDLC {
        var group = ProtobufEncoder()
        group.writeUInt32(fieldNumber: 1, value: 9)
        group.writeBool(fieldNumber: 2, value: true)
        u.writeSubmessage(fieldNumber: 4, value: group.data)
    }
    return u.data
}

@Suite("Steam achievements: rows")
struct AchievementRowTests {
    @Test("an unlocked secret is shown, a DLC the user cannot achieve is not")
    func rows() throws {
        let rows = try BCDAchievementWire.rows(schema: BCDAchievementWire.schema(schemaBytes()), user: BCDAchievementWire.user(userBytes()))
        try #require(rows.map(\.key) == [1, 2])
        #expect(rows[0].unlock == .locked)
        #expect(rows[1].unlock == .unlocked(12345))
    }

    @Test("an achievable DLC is shown")
    func achievableDLC() throws {
        let rows = try BCDAchievementWire.rows(schema: BCDAchievementWire.schema(schemaBytes()),
                                               user: BCDAchievementWire.user(userBytes(achievableDLC: true)))
        #expect(rows.map(\.key) == [1, 2, 3])
    }

    @Test("a state of another schema hides secrets and does not invent locked")
    func mismatch() throws {
        var user = try BCDAchievementWire.user(userBytes())
        user.hash = 43
        let rows = try BCDAchievementWire.rows(schema: BCDAchievementWire.schema(schemaBytes()), user: user)
        try #require(rows.count == 1)
        #expect(rows[0].unlock == .unknown)
    }

    @Test("without a state the unlock is unknown")
    func noState() throws {
        let rows = try BCDAchievementWire.rows(schema: BCDAchievementWire.schema(schemaBytes()), user: nil)
        try #require(rows.count == 1)
        #expect(rows[0].unlock == .unknown)
    }

    @Test("a truncated schema is rejected")
    func truncated() {
        #expect(throws: (any Error).self) { try BCDAchievementWire.schema(Data([10, 5, 1])) }
    }

    @Test("a state with one achievement twice is rejected")
    func duplicate() throws {
        let schema = try BCDAchievementWire.schema(schemaBytes())
        var user = try BCDAchievementWire.user(userBytes())
        user.items.append(user.items[0])
        #expect(throws: (any Error).self) { try BCDAchievementWire.rows(schema: schema, user: user) }
    }

    @Test("without a gray icon the row has the color one")
    func bareIcon() throws {
        var e = ProtobufEncoder()
        e.writeString(fieldNumber: 2, value: "Bare")
        e.writeString(fieldNumber: 4, value: "color_icon.jpg")
        e.writeUInt32(fieldNumber: 8, value: 7)
        var s = ProtobufEncoder()
        s.writeSubmessage(fieldNumber: 1, value: e.data)
        let rows = try BCDAchievementWire.rows(schema: BCDAchievementWire.schema(s.data), user: nil, appID: 35140)
        #expect(rows.first?.icon?.absoluteString == imageBase + "color_icon.jpg")
    }
}

@Suite("Steam achievements: icon addresses and requests")
struct AchievementAddressTests {
    @Test("any HTTPS host, http made https for Steam's CDN, no credentials", arguments: [
        ("https://images.example/image", "https://images.example/image"),
        ("https://cdn.cloudflare.steamstatic.com@evil.example/image", nil),
        ("http://cdn.cloudflare.steamstatic.com/image.jpg", "https://cdn.cloudflare.steamstatic.com/image.jpg"),
    ] as [(String, String?)])
    func address(text: String, expected: String?) {
        #expect(BCDAchievementWire.imageURL(text)?.absoluteString == expected)
    }

    @Test("a bare file name is one of the game's images, .jpg by default; a path is rejected", arguments: [
        ("d3c06f9e7f9c0ab24fc9bf793932ad245c5ec4e5.jpg", imageBase + "d3c06f9e7f9c0ab24fc9bf793932ad245c5ec4e5.jpg"),
        ("deadbeef", imageBase + "deadbeef.jpg"),
        ("../evil.jpg", nil),
        ("a/b.jpg", nil),
    ] as [(String, String?)])
    func fileName(text: String, expected: String?) {
        #expect(BCDAchievementWire.imageURL(text, appID: 35140)?.absoluteString == expected)
    }

    @Test("the request bytes")
    func requests() {
        #expect(Array(BCDAchievementWire.schemaRequest(appID: 42, language: "english")) == [8, 42, 18, 7, 101, 110, 103, 108, 105, 115, 104])
        #expect(Array(BCDAchievementWire.userRequest(steamID: 765, appID: 42)) == [8, 253, 5, 16, 42])
    }
}
