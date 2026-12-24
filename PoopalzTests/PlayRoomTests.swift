import Foundation
import Testing
@testable import Poopalz
import PoopalzCore

@MainActor
struct PlayRoomTests {
    private let fake = FakePoopalzService(seed: .crowd())

    private func until(_ ready: () async -> Bool) async {
        for _ in 0..<300 { if await ready() { return }; try? await Task.sleep(for: .milliseconds(10)) }
        Issue.record("waited three seconds")
    }

    private func model() async throws -> AppModel {
        let suite = "poopalz.tests.\(UUID().uuidString)"
        let model = AppModel(api: fake, tokens: MemoryTokenStore(), logFile: GutLogFile(url: FileManager.default.temporaryDirectory.appendingPathComponent(suite)), defaults: UserDefaults(suiteName: suite)!)
        try await model.signIn(.apple(identityToken: "t", nonce: "n", code: nil))
        try await model.createAccount(name: "Ari", handle: "poopalz_ari")
        await model.refreshFeed()
        return model
    }

    private func pal(_ seat: Int = 1, _ name: String? = "Jordan") -> PlayPerson { PlayPerson(seat: seat, name: name) }
    private func thing(_ id: String, by: Int, n: Int = 1, held: Bool = false) -> PlayThing {
        PlayThing(id: id, kind: .goodOl, n: n, by: by, x: 0.5, y: 0.5, held: held)
    }

    @Test func playsWithNobodyThereAndNoLine() async {
        let room = PlayRoom(api: fake, dropID: nil, kind: .pizza, isHost: true)
        room.appeared()
        await room.rain()
        #expect(room.count == 9)
        room.chuck(at: 0.5, 0.2)
        #expect(room.count == 10)
        #expect(await fake.lines.isEmpty)
    }

    @Test func aPalWhoComesInGetsWhatIsThere() async throws {
        let model = try await model()
        let done = await model.drop(.pizza, to: .all)
        let room = model.celebration(of: .pizza, done, to: .all, dropID: done.dropID).room
        room.appeared()
        room.chuck(at: 0.5, 0.2)
        await until { await !fake.lines.isEmpty }
        let line = await fake.lines[0]
        line.hear(.came(pal()))
        await until { line.said.contains { if case .all(let things, to: 1) = $0 { things.count == 1 } else { false } } }
        #expect(room.people == [pal()])
        // Theirs shows here, and leaving says so.
        line.hear(.put(thing("aaaaaaaa", by: 1)))
        await until { room.count == 2 }
        line.hear(.too(pal(), .spicy))
        await until { room.synced?.kind == .spicy }
        room.leave()
        #expect(line.said.last == .bye)
    }

    @Test func aDroppedLineComesBackWithTheThingsStillThere() async throws {
        let model = try await model()
        let done = await model.drop(.pizza, to: .all)
        let room = model.celebration(of: .pizza, done, to: .all, dropID: done.dropID).room
        room.appeared()
        await until { await fake.lines.count == 1 }
        room.chuck(at: 0.5, 0.2)
        await fake.lines[0].close()
        await until { await fake.lines.count == 2 }
        #expect(room.count == 1)
        #expect(!room.isOver)
        // Losing sight of the sender's phone doesn't end their own drop.
        await fake.lines[1].hear(.over)
        try await Task.sleep(for: .milliseconds(50))
        #expect(!room.isOver)
    }

    /// The clock stops while the screen rests. A chuck from a pal then still has to be seen flying.
    @Test func aChuckOntoAQuietScreenFlies() async throws {
        let model = try await model()
        let done = await model.drop(.pizza, to: .all)
        let room = model.celebration(of: .pizza, done, to: .all, dropID: done.dropID).room
        room.appeared()
        await until { await !fake.lines.isEmpty }
        _ = room.spots(at: .now)
        try await Task.sleep(for: .seconds(4))
        await fake.lines[0].hear(.put(PlayThing(id: "aaaaaaaa", kind: .goodOl, by: 1, x: 0.5, y: 1, vy: -2)))
        await until { room.count == 1 }
        #expect(try #require(room.spots(at: .now).first).speed > 0.5)
        #expect(room.isAwake)
    }

    /// Folding a Duo can put the new view up before it takes the old one down.
    @Test func aFoldDoesntEndIt() async throws {
        let model = try await model()
        let done = await model.drop(.pizza, to: .all)
        let room = model.celebration(of: .pizza, done, to: .all, dropID: done.dropID).room
        room.appeared()
        await until { await !fake.lines.isEmpty }
        let line = await fake.lines[0]
        room.appeared()
        room.disappeared()
        try await Task.sleep(for: .seconds(1.3))
        #expect(!line.said.contains(.bye))
        room.disappeared()
        await until { line.said.contains(.bye) }
    }

    @Test func leavingWithTheLineDownStillSaysGoodbye() async throws {
        let model = try await model()
        let done = await model.drop(.pizza, to: .all)
        let room = model.celebration(of: .pizza, done, to: .all, dropID: done.dropID).room
        room.appeared()
        await until { await !fake.lines.isEmpty }
        await until { room.isAwake }
        room.hangUp()
        room.leave()
        await until { await fake.lines.last?.said == [.bye] }
        #expect(await fake.lines.count == 2)
    }

    @Test func somebodyElseCanSnatchIt() async throws {
        let model = try await model()
        let done = await model.drop(.pizza, to: .all)
        let room = model.celebration(of: .pizza, done, to: .all, dropID: done.dropID).room
        room.still = true
        room.appeared()
        await until { await !fake.lines.isEmpty }
        let line = await fake.lines[0]
        line.hear(.put(thing("aaaaaaaa", by: 1)))
        await until { room.count == 1 }
        let spot = try #require(room.spots(at: .now).first)
        #expect(room.grab(at: spot.x, spot.y, in: CGSize(width: 400, height: 500)) == "aaaaaaaa")
        #expect(room.carry("aaaaaaaa", to: 0.2, 0.2))
        line.hear(.put(thing("aaaaaaaa", by: 1, n: 40, held: true)))
        await until { !room.carry("aaaaaaaa", to: 0.3, 0.3) }
    }

    @Test func aTapOnThePushOpensTheirScreenWhileTheyAreThere() async throws {
        let model = try await model()
        let theirs = try #require(model.feed.first { !$0.mine })
        await fake.setLive([theirs.id])
        model.open(push: PushRoute(kind: .drop, dropID: theirs.id))
        await until { model.visiting != nil }
        let room = try #require(model.visiting)
        #expect(model.tab == .wheel)
        room.appeared()
        await until { room.hostName == theirs.from.name }

        // "Me too" goes from their screen, and you stay on it.
        let done = await model.meToo(.pizza, on: theirs.id, live: true)
        #expect(await fake.dropsMadeLive == [theirs.id])
        #expect(done.room.dropID == nil)
        #expect(model.visiting === room)

        await fake.lines[0].hear(.over)
        await until { room.isOver }
        room.chuck(at: 0.5, 0.5)
        #expect(room.count == 0)
        model.finishVisit()
        #expect(model.visiting == nil)
        #expect(model.tab == .feed)
        #expect(model.focusedDrop == theirs.id)
    }

    @Test func aTapAfterTheyLeftStaysOnTheFeed() async throws {
        let model = try await model()
        let theirs = try #require(model.feed.first { !$0.mine })
        model.open(push: PushRoute(kind: .drop, dropID: theirs.id))
        try await Task.sleep(for: .milliseconds(200))
        #expect(model.visiting == nil)
        #expect(model.tab == .feed)
        #expect(model.tappedDrop == theirs.id)
        // Said from the feed it's a drop with a screen of its own.
        let done = await model.meToo(.pizza, on: theirs.id, live: false)
        #expect(await fake.dropsMadeLive == [nil])
        #expect(done.room.dropID != nil)
        #expect(model.joinedIn == [theirs.id])
    }

    @Test func namesOnlyPals() {
        #expect(PlayWords.here([pal()]) == "Jordan is here!")
        #expect(PlayWords.here([pal(1, nil)]) == "Somebody is here!")
        #expect(PlayWords.here([pal(), pal(2, nil)]) == "Jordan and somebody are here!")
        #expect(PlayWords.here([pal(), pal(2, nil), pal(3, nil)]) == "Jordan and 2 others are here!")
    }
}
