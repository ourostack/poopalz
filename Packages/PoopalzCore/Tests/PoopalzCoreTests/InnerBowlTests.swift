import CryptoKit
import Foundation
import Testing
@testable import PoopalzCore

@MainActor @Suite struct InnerBowlTests {
    let entry = GutLogEntry(type: .spicy, at: .now, bristol: .six, notices: [.bloating], ate: [.spicy, .booze])

    private func defaults() -> UserDefaults { UserDefaults(suiteName: "poopalz.test.\(UUID())")! }
    private func fake() -> FakePoopalzService { FakePoopalzService(seed: .crowd(), account: Account(id: "acct-1", name: "Ari", handle: "ari_g", inviteCode: "x")) }

    @Test func showsEverythingButWhatYouTyped() throws {
        var entry = entry
        entry.ateNote = "Vindaloo at Dave's"
        let shown = try #require(ShownDetails(entry))
        #expect(shown.words == "Type 6: mushy, fluffy pieces · Bloated · 🌶️🍺")
        #expect(try !String(decoding: JSONEncoder.poopalz.encode(shown), as: UTF8.self).contains("Vindaloo"))
        #expect(ShownDetails(GutLogEntry(type: .spicy, at: .now)) == nil)
    }

    @Test func aPalSeesEverythingYouTapped() throws {
        var shown = try #require(ShownDetails(GutLogEntry(type: .baby, at: .now, bristol: .one, notices: [.strained, .cramps], ate: [.fizzy])))
        #expect(shown.words == "Type 1: separate hard lumps · Had to strain · Belly pain · 🥤")
        // Their app is older than something you tapped, so they see the rest.
        shown.notices?.append("sparkles")
        #expect(shown.words == "Type 1: separate hard lumps · Had to strain · Belly pain · 🥤")
    }

    @Test func onlyThatPalOpensThatPoo() throws {
        let (sams, kims) = (BowlSeal.Private(), BowlSeal.Private())
        let details = try #require(ShownDetails(entry))
        let blob = try BowlSeal.lock(details, for: sams.publicKey, from: "ari", to: "sam", drop: "d1")
        #expect(try BowlSeal.open(blob, with: sams, from: "ari", to: "sam", drop: "d1") == details)
        #expect(throws: (any Error).self) { try BowlSeal.open(blob, with: kims, from: "ari", to: "sam", drop: "d1") }
        #expect(throws: (any Error).self) { try BowlSeal.open(blob, with: sams, from: "ari", to: "sam", drop: "d2") }
        #expect(throws: (any Error).self) { try BowlSeal.open(blob, with: sams, from: "kim", to: "sam", drop: "d1") }
        // Its length says nothing.
        let less = try BowlSeal.lock(#require(ShownDetails(GutLogEntry(type: .baby, at: .now, bristol: .one))), for: sams.publicKey, from: "ari", to: "sam", drop: "d1")
        #expect(less.count == blob.count)
    }

    @Test(arguments: Vectors.shared.locked.indices) func opensWhatAndroidAndTheWebLocked(_ index: Int) throws {
        let (made, bowl) = (Vectors.shared.locked[index], Vectors.shared.bowl)
        let key = try BowlSeal.Private(rawRepresentation: #require(Data(base64URL: bowl.key)))
        let details = try BowlSeal.open(made.bowl, with: key, from: bowl.from, to: bowl.to, drop: bowl.drop)
        #expect(try details == JSONDecoder.poopalz.decode(ShownDetails.self, from: Data(bowl.plaintext.utf8)), "\(made.by)")
    }

    @Test func aSecondPhoneUsesTheKeyTheFirstOneMade() async throws {
        let (api, keychain) = (fake(), MemoryLogKeyStore())
        for _ in 0..<2 { try await InnerBowl(keys: keychain, defaults: defaults()).refresh(accountID: "acct-1", api: api) { true } }
        #expect(try await api.bowlKeys().mine.count == 1)
        // One that iCloud Keychain doesn't reach makes its own, and pals lock for both.
        try await InnerBowl(keys: MemoryLogKeyStore(), defaults: defaults()).refresh(accountID: "acct-1", api: api) { true }
        #expect(try await api.bowlKeys().mine.count == 2)
    }

    @Test func aPalsDetailsOpenInTheFeedUntilTheAccountIsGone() async throws {
        let (api, bowl) = (fake(), InnerBowl(keys: MemoryLogKeyStore(), defaults: defaults()))
        let details = try #require(ShownDetails(entry))
        await api.palShows(details, of: "d1")
        try await bowl.refresh(accountID: "acct-1", api: api) { true }
        let page = try await api.feed(before: nil, limit: 10)
        #expect(page.items.map { bowl.details(of: $0) } == [details, nil, nil])
        bowl.forget(accountID: "acct-1")
        try await bowl.refresh(accountID: "acct-1", api: api) { true }
        #expect(bowl.details(of: page.items[0]) == nil)
    }
}
