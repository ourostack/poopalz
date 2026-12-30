import Foundation
import OuroHX
import SwiftUI
import Testing
import UIKit
@testable import Poopalz
import PoopalzCore

@MainActor
struct PlayRoomTests {
    private let fake = FakePoopalzService(seed: .crowd())
    private let screen = UUID()

    private func until(_ ready: () async -> Bool) async {
        for _ in 0..<300 { if await ready() { return }; try? await Task.sleep(for: .milliseconds(10)) }
        Issue.record("waited three seconds")
    }

    private func model(_ fake: FakePoopalzService? = nil) async throws -> AppModel {
        let fake = fake ?? self.fake
        let suite = "poopalz.tests.\(UUID().uuidString)"
        let model = AppModel(api: fake, tokens: MemoryTokenStore(), logFile: GutLogFile(url: FileManager.default.temporaryDirectory.appendingPathComponent(suite)), defaults: UserDefaults(suiteName: suite)!)
        try await model.signIn(.apple(identityToken: "t", nonce: "n", code: nil))
        try await model.createAccount(name: "Ari", handle: "poopalz_ari")
        await model.refreshFeed()
        return model
    }

    private let you = PlayPerson(seat: 0, poo: true, name: "Ari", kind: .pizza)
    private func pal(_ seat: Int = 1, _ name: String? = "Jordan", poo: Bool = false, through: String? = nil) -> PlayPerson {
        PlayPerson(seat: seat, hue: seat, poo: poo, name: name, kind: poo && name != nil ? .spicy : nil, pal: through)
    }
    private func thing(_ id: String, by: Int, n: Int = 1, held: Bool = false, f: Int = 0) -> PlayThing {
        PlayThing(id: id, kind: .goodOl, n: n, by: by, x: 0.5, y: 0.5, held: held, f: f)
    }

    @Test func playsWithNobodyThereAndNoLine() async {
        let room = PlayRoom(api: fake, dropID: nil, kind: .pizza, isPooping: true)
        room.appeared(on: screen)
        await room.rain()
        #expect(room.count == 9)
        room.chuck(at: 0.5, 0.2)
        #expect(room.count == 10)
        #expect(await fake.lines.isEmpty)
    }

    @Test func goingTogetherIsABadgeForWhoeverIsGoing() async throws {
        let drop = try await model().drop(.pizza, to: .all).dropID
        // Going, only looking, and one that hasn't landed yet.
        for (kind, isPooping, me) in [(PooType.pizza, true, you), (.pizza, false, PlayPerson(seat: 0, poo: false, name: "Ari")), (.warning, true, PlayPerson(seat: 0, poo: false, name: "Ari", kind: .warning))] {
            let before = await fake.lines.count
            var earned: [Badge] = []
            let room = PlayRoom(api: fake, dropID: drop, kind: kind, isPooping: isPooping, earn: { earned.append($0) })
            room.appeared(on: screen)
            await until { await fake.lines.count == before + 1 }
            let line = try #require(await fake.lines.last)
            line.hear(.who([me, pal(poo: true), pal(2, "Dana", poo: true)]))
            await until { room.people.count == 3 }
            #expect(earned == (me.poo ? [.elbowThigh, .hatTrick] : []))
        }
    }

    @Test func countsEachToyOnceAVisitAndNothingItDidByItself() async throws {
        let model = try await model()
        let done = await model.drop(.pizza, to: .all)
        let room = model.celebration(of: .pizza, done, to: .all, dropID: done.dropID).room
        func toys() async -> [ProductEvent] { await fake.counted.filter { [.hadCompany, .chucked, .poured, .flung, .neverConnected].contains($0) } }
        room.appeared(on: screen)
        await until { await !fake.lines.isEmpty }
        await room.rain()
        #expect(await toys().isEmpty)
        let line = await fake.lines[0]
        for _ in 0..<2 {
            line.hear(.who([you, pal()]))
            room.chuck(at: 0.5, 0.2)
            room.chuck(at: 0.5, 0.2, pouring: true)
        }
        await until { await toys().count == 3 }
        try await Task.sleep(for: .milliseconds(100))
        #expect(Set(await toys()) == [.hadCompany, .chucked, .poured])
        #expect(await toys().count == 3)
        room.flush()
    }

    @Test func aPalWhoComesInGetsWhatIsThere() async throws {
        let model = try await model()
        let done = await model.drop(.pizza, to: .all)
        let room = model.celebration(of: .pizza, done, to: .all, dropID: done.dropID).room
        room.appeared(on: screen)
        room.chuck(at: 0.5, 0.2)
        await until { await !fake.lines.isEmpty }
        let line = await fake.lines[0]
        line.hear(.who([you, pal()]))
        line.hear(.hand(to: 1))
        await until { line.said.contains { if case .all(let things, to: 1) = $0 { things.count == 1 } else { false } } }
        #expect(room.others == [pal()])
        // Whoever comes only to look is named too.
        #expect(room.headline == "Jordan is here!")
        #expect(PlayWords.under(room) == "Popped in to keep you company 👀")
        // Theirs shows here, and their face hops.
        line.hear(.put(thing("aaaaaaaa", by: 1)))
        await until { room.count == 2 }
        #expect(room.hops[1] == 1)
        line.hear(.who([you, pal(poo: true)]))
        await until { room.headline == "Poop synced! 🍕🔥" }
        line.hear(.who([you, pal(poo: true), pal(2, nil, poo: true, through: "Jordan")]))
        // Said together with Jordan if it's within the same second.
        await until { ["Jordan's pal is here! TRIPLE POOP!", "Jordan and 1 other are here! TRIPLE POOP!"].contains(room.headline) }
        room.flush()
        #expect(line.said.last == .bye)
        #expect(room.isOver)
        #expect(room.count == 0)
        #expect(!room.flushed.isEmpty)
    }

    @Test func somebodyElsesFlushClearsItAndItGoesOn() async throws {
        let model = try await model()
        let done = await model.drop(.pizza, to: .all)
        let room = model.celebration(of: .pizza, done, to: .all, dropID: done.dropID).room
        room.appeared(on: screen)
        await until { await !fake.lines.isEmpty }
        let line = await fake.lines[0]
        line.hear(.who([you, pal(poo: true)]))
        line.hear(.put(thing("aaaaaaaa", by: 1)))
        await until { room.count == 1 }
        line.hear(.flush(by: 1, f: 1))
        line.hear(.who([you]))
        await until { room.others.isEmpty }
        #expect(room.headline == "Jordan flushed! 🚽")
        #expect(PlayWords.under(room) == "Just you and your poo")
        #expect(room.count == 0)
        #expect(!room.isOver)
        // What was thrown before it never comes back.
        line.hear(.put(thing("aaaaaaaa", by: 1, n: 2)))
        line.hear(.put(thing("bbbbbbbb", by: 1, f: 1)))
        await until { room.count == 1 }
        room.chuck(at: 0.5, 0.2)
        #expect(room.count == 2)
    }

    private func dunk(_ room: PlayRoom, _ id: String) {
        _ = room.grab(at: 0.5, 0.5, in: CGSize(width: 1000, height: 1000))
        room.fling(id, from: 0.5, 0.9, vx: 0, vy: 0)
    }

    @Test func whatYouGetInAddsUpWithEverybodys() async throws {
        let model = try await model()
        let done = await model.drop(.pizza, to: .all)
        let room = model.celebration(of: .pizza, done, to: .all, dropID: done.dropID).room
        room.still = true
        room.appeared(on: screen)
        await until { await !fake.lines.isEmpty }
        let line = await fake.lines[0]
        line.hear(.who([you, pal()]))
        for id in ["aaaaaaaa", "bbbbbbbb"] {
            line.hear(.put(PlayThing(id: id, kind: .goodOl, by: 1, x: 0.5, y: 0.5, held: true)))
            await until { room.count == 1 }
            dunk(room, id)
            room.chuck(at: 0.1, 0.5)
            line.hear(.flush(by: 1, f: 0))
            await until { room.count == 0 }
        }
        await until { line.said.contains(.scored(2)) }
        #expect(room.score == 2)
        line.hear(.score(24))
        await until { room.score == 24 }
        line.hear(.flush(by: 1, f: 1, full: 25))
        await until { room.headline == "25 in the loo! 🚽" }
        line.hear(.splat(by: 1, to: 0))
        await until { room.headline == "Jordan got you! 💩" }
        #expect(room.splats == [0: 1])
        // Somebody else's goes in on this phone too, and it's theirs to say.
        line.hear(.put(PlayThing(id: "cccccccc", kind: .goodOl, by: 1, x: 0.5, y: 0.9, thrown: true, f: 1)))
        // This one hits Jordan, by VoiceOver.
        room.faces = [1: 0.1...0.2]
        room.lob(at: 1)
        room.chuck(at: 0.1, 0.5)
        await until { line.said.contains(.splat(1)) }
        #expect(!line.said.contains(.scored(3)))
        // Back after the line dropped: what the loo missed is said again.
        line.hear(.hi(you: 0, loo: room.loo!, f: 1, people: [you], score: 24, mine: 1))
        await until { line.said.count { $0 == .scored(2) } == 2 }
        room.flush()
    }

    @Test func theFifthTapGoesInByItselfIfNoneHas() async throws {
        let model = try await model()
        let done = await model.drop(.pizza, to: .all)
        let room = model.celebration(of: .pizza, done, to: .all, dropID: done.dropID).room
        room.still = true
        room.appeared(on: screen)
        await until { await !fake.lines.isEmpty }
        for _ in 1...4 { room.chuck(at: 0.1, 0.5) }
        try await Task.sleep(for: .milliseconds(100))
        #expect(room.score == 0)
        for _ in 5...12 { room.chuck(at: 0.1, 0.5) }
        await until { room.score == 1 }
        try await Task.sleep(for: .milliseconds(100))
        #expect(room.score == 1)
        #expect(await !fake.counted.contains(.gotOneIn))
        room.flush()
    }

    @Test func itFillsAndFlushesWithNobodyThereToo() async {
        let room = PlayRoom(api: fake, dropID: nil, kind: .pizza, isPooping: true)
        room.still = true
        for one in 1...25 {
            room.chuck(at: 0.5, 0.5)
            let id = room.grab(at: 0.5, 0.9, in: CGSize(width: 10, height: 10))!
            room.fling(id, from: 0.5, 0.9, vx: 0, vy: 0)
            room.chuck(at: 0.5, 0.5)
            await until { room.score == one }
        }
        #expect(room.headline == "25 in the loo! 🚽")
    }

    /// Unpalled: the second one's phone finds itself in a loo of its own.
    @Test func anotherLooStartsClean() async throws {
        let model = try await model()
        let done = await model.drop(.pizza, to: .all)
        let room = model.celebration(of: .pizza, done, to: .all, dropID: done.dropID).room
        room.appeared(on: screen)
        await until { await !fake.lines.isEmpty }
        let line = await fake.lines[0]
        line.hear(.who([you, pal(poo: true)]))
        line.hear(.put(thing("aaaaaaaa", by: 1)))
        await until { room.count == 1 }
        line.hear(.hi(you: 0, loo: "another", f: 0, people: [you]))
        await until { room.others.isEmpty }
        #expect(room.count == 0)
        #expect(!room.isOver)
    }

    @Test func aDroppedLineComesBackWithTheThingsStillThere() async throws {
        let model = try await model()
        let done = await model.drop(.pizza, to: .all)
        let room = model.celebration(of: .pizza, done, to: .all, dropID: done.dropID).room
        room.appeared(on: screen)
        await until { await fake.lines.count == 1 }
        room.chuck(at: 0.5, 0.2)
        await fake.lines[0].close()
        await until { await fake.lines.count == 2 }
        #expect(room.count == 1)
        #expect(!room.isOver)
        // Told to go, somebody pooping only finds another loo.
        await fake.lines[1].hear(.over)
        try await Task.sleep(for: .milliseconds(50))
        #expect(!room.isOver)
    }

    /// The clock stops while the screen rests. A chuck from a pal then still has to be seen flying.
    @Test func aChuckOntoAQuietScreenFlies() async throws {
        let model = try await model()
        let done = await model.drop(.pizza, to: .all)
        let room = model.celebration(of: .pizza, done, to: .all, dropID: done.dropID).room
        room.appeared(on: screen)
        await until { await !fake.lines.isEmpty }
        _ = room.spots(at: .now)
        try await Task.sleep(for: .seconds(4))
        await fake.lines[0].hear(.put(PlayThing(id: "aaaaaaaa", kind: .goodOl, by: 1, x: 0.5, y: 1, vy: -2)))
        await until { room.count == 1 }
        #expect(try #require(room.spots(at: .now).first).speed > 0.5)
        #expect(room.isAwake)
    }

    /// Folding a Duo can put the new view up before it takes the old one down. Another tab isn't a flush either.
    @Test func aFoldDoesntEndIt() async throws {
        let model = try await model()
        let done = await model.drop(.pizza, to: .all)
        let room = model.celebration(of: .pizza, done, to: .all, dropID: done.dropID).room
        room.appeared(on: screen)
        await until { await !fake.lines.isEmpty }
        let line = await fake.lines[0]
        let opened = UUID()
        room.appeared(on: opened)
        room.disappeared(from: screen)
        try await Task.sleep(for: .seconds(1.3))
        #expect(!line.isClosed)
        room.disappeared(from: opened)
        await until { line.isClosed }
        #expect(!line.said.contains(.bye))
        #expect(!room.isOver)
    }

    @Test func leavingWithTheLineDownStillSaysGoodbye() async throws {
        let model = try await model()
        let done = await model.drop(.pizza, to: .all)
        let room = model.celebration(of: .pizza, done, to: .all, dropID: done.dropID).room
        room.appeared(on: screen)
        await until { await !fake.lines.isEmpty }
        await until { room.isAwake }
        room.hangUp()
        room.leave()
        await until { await fake.stopped == [done.dropID] }
        // Opening a line to say it could sit you down in somebody else's loo.
        #expect(await fake.lines.count == 1)
    }

    /// Two phones of yours don't fight over the place.
    @Test func anotherPhoneOfYoursTakesThePlace() async throws {
        let model = try await model()
        let done = await model.drop(.pizza, to: .all)
        let room = model.celebration(of: .pizza, done, to: .all, dropID: done.dropID).room
        room.appeared(on: screen)
        await until { await !fake.lines.isEmpty }
        await fake.lines[0].hear(.who([you, pal()]))
        await until { room.others.count == 1 }
        await fake.lines[0].hear(.moved)
        await until { room.people.isEmpty }
        try await Task.sleep(for: .milliseconds(700))
        #expect(await fake.lines.count == 1)
        #expect(!room.isOver)
        // Picking this one up again does take it back.
        room.resume()
        await until { await fake.lines.count == 2 }
    }

    @Test func flushingOnAnotherPhoneOfYoursEndsItHereToo() async throws {
        let model = try await model()
        let done = await model.drop(.pizza, to: .all)
        let room = model.celebration(of: .pizza, done, to: .all, dropID: done.dropID).room
        room.appeared(on: screen)
        await until { await !fake.lines.isEmpty }
        await fake.lines[0].hear(.done)
        await until { room.isOver }
        room.resume()
        try await Task.sleep(for: .milliseconds(100))
        #expect(await fake.lines.count == 1)
    }

    /// "False alarm" on your other phone, with this one still brewing. There has to be a way out of it here.
    @Test func aFalseAlarmOnAnotherPhoneOfYoursLetsYouGo() async throws {
        let model = try await model()
        let done = await model.drop(.warning, to: .all)
        let celebration = model.celebration(of: .warning, done, to: .all, dropID: done.dropID)
        let room = celebration.room
        func own() -> [LooButton] { CelebrationView(celebration: celebration, texter: InviteTexter(), isBusy: false, onLand: {}, onDone: {}).buttons.compactMap { $0 } }
        func visit() -> [LooButton] {
            let view = VisitView(room: room, told: nil, isBusy: false, onMeToo: {}, onDone: {})
            return [view.main, view.other].compactMap { $0 }
        }
        room.appeared(on: screen)
        await until { await !fake.lines.isEmpty }
        for buttons in [own(), visit()] { #expect(buttons.map(\.words) == ["It's happening!", "False alarm"]) }
        await fake.lines[0].hear(.done)
        await until { room.isOver }
        #expect(room.isBrewing)
        for buttons in [own(), visit()] {
            #expect(buttons.map(\.words) == ["Done"])
            #expect(!buttons.contains { $0.isOff })
        }
    }

    /// A line that's down can take half a minute to say so.
    @Test func aFlushIsSaidBothWays() async throws {
        let model = try await model()
        let done = await model.drop(.pizza, to: .all)
        let room = model.celebration(of: .pizza, done, to: .all, dropID: done.dropID).room
        room.appeared(on: screen)
        await until { await !fake.lines.isEmpty }
        await until { !room.people.isEmpty }
        room.flush()
        await until { await fake.stopped == [done.dropID] }
        #expect(await fake.lines[0].said.contains(.bye))
    }

    /// You tapped a push from your own loo and went straight back to it.
    @Test func aPushThatLeadsNowherePutsYouBackInYourOwn() async throws {
        let model = try await model()
        let theirs = try #require(model.feed.first { !$0.mine })
        let done = await model.drop(.pizza, to: .all)
        let celebration = model.celebration(of: .pizza, done, to: .all, dropID: done.dropID)
        celebration.room.appeared(on: screen)
        await until { await fake.lines.count == 1 }
        await fake.lines[0].hear(.moved)
        await until { celebration.room.people.isEmpty }
        // They've finished.
        model.open(push: PushRoute(kind: .drop, dropID: theirs.id))
        await until { await fake.lines.count == 2 }
        #expect(!celebration.room.isOver)
    }

    /// The last one flushes while your "me too" is on its way.
    @Test func meTooAfterTheyFlushedIsALooOfYourOwn() async throws {
        let model = try await model()
        let theirs = try #require(model.feed.first { !$0.mine })
        await fake.setLive([theirs.id])
        model.open(push: PushRoute(kind: .drop, dropID: theirs.id))
        await until { model.visiting != nil }
        let room = try #require(model.visiting)
        room.appeared(on: screen)
        await until { !room.others.isEmpty }
        await fake.lines[0].hear(.over)
        await until { room.isOver }
        _ = await model.meToo(.pizza, on: theirs.id, live: true)
        #expect(!room.isOver)
        #expect(room.isPooping)
        await until { await fake.lines.count == 2 }
        await until { room.people.count == 1 }
    }

    /// Whoever is asleep hasn't just started, and neither has somebody waking up again.
    @Test func onlyCheersForSomebodyStarting() async throws {
        let model = try await model()
        let done = await model.drop(.pizza, to: .all)
        let room = model.celebration(of: .pizza, done, to: .all, dropID: done.dropID).room
        room.appeared(on: screen)
        await until { await !fake.lines.isEmpty }
        let line = await fake.lines[0]
        var asleep = pal(poo: true)
        asleep.asleep = true
        line.hear(.who([you, asleep]))
        await until { room.others.count == 1 }
        #expect(room.syncs == 0)
        line.hear(.who([you, pal(poo: true)]))
        await until { room.syncs == 1 }
        line.hear(.who([you, asleep]))
        line.hear(.who([you, pal(poo: true)]))
        line.hear(.who([you, pal(poo: true), pal(2)]))
        await until { room.others.count == 2 }
        #expect(room.syncs == 1)
    }

    /// The wheel beside the feed on an open Duo: a push that isn't about a loo leaves you where you are.
    @Test func otherPushesDontTakeYouOut() async throws {
        let model = try await model()
        let theirs = try #require(model.feed.first { !$0.mine })
        await fake.setLive([theirs.id])
        model.open(push: PushRoute(kind: .drop, dropID: theirs.id))
        await until { model.visiting != nil }
        let room = try #require(model.visiting)
        room.appeared(on: screen)
        await until { !room.others.isEmpty }
        model.open(push: PushRoute(kind: .reaction, dropID: theirs.id))
        #expect(model.visiting === room)
        #expect(await !fake.lines[0].isClosed)
        // A pal who has already gone: back to the one you were in.
        await fake.setLive([])
        let other = try #require(model.feed.first { !$0.mine && $0.id != theirs.id })
        model.open(push: PushRoute(kind: .drop, dropID: other.id))
        await until { await fake.lines[0].isClosed }
        await fake.setLive([theirs.id])
        await until { await fake.lines.count == 2 }
        #expect(model.visiting === room)
        #expect(await fake.backs.last == "loo-\(theirs.id)")
    }

    @Test func somebodyElseCanSnatchIt() async throws {
        let model = try await model()
        let done = await model.drop(.pizza, to: .all)
        let room = model.celebration(of: .pizza, done, to: .all, dropID: done.dropID).room
        room.still = true
        room.appeared(on: screen)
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
        room.appeared(on: screen)
        await until { room.others.first?.name == theirs.from.name && room.count == 5 }

        // "Me too" goes from their screen, and you stay on it.
        let done = await model.meToo(.pizza, on: theirs.id, live: true)
        #expect(await fake.dropsMadeLive == [theirs.id])
        #expect(done.room.dropID == nil)
        #expect(model.visiting === room)
        // It's yours now, so another app or tab doesn't take you out of it.
        #expect(room.isPooping)
        #expect(room.dropID != theirs.id)
        room.flush()
        #expect(await fake.lines[0].said.last == .bye)
        room.chuck(at: 0.5, 0.5)
        #expect(room.count == 0)
        // Back at the wheel, where it asks how that was.
        model.leaveVisit()
        #expect(model.visiting == nil)
        #expect(model.tab == .wheel)
        #expect(model.unasked?.type == .pizza)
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

    /// They'd flushed by the time you tapped, so what you chuck in waits for them.
    @Test func aTapAfterTheyFlushedStillGetsYouIn() async throws {
        let model = try await model()
        let theirs = try #require(model.feed.first { !$0.mine })
        let name = theirs.from.name
        await fake.setFlushed([theirs.id])
        model.open(push: PushRoute(kind: .drop, dropID: theirs.id))
        await until { model.visiting != nil }
        let room = try #require(model.visiting)
        await until { room.awaited == name && room.count == 5 }
        #expect(model.tab == .wheel)
        #expect(await !fake.counted.contains(.cameTooLate))
        let line = await fake.lines[0]
        func chucked() -> Int { line.said.count { if case .put(_, chucked: true) = $0 { true } else { false } } }
        // Five fly up by themselves, and you didn't chuck those.
        #expect(chucked() == 0)
        room.chuck(at: 0.5, 0.2)
        #expect(chucked() == 1)
        // What you pick flies and waits too, but there's no second ping about it.
        room.pick(.chosen("🦄"))
        await until { chucked() == 6 }
        await model.refreshFeed()
        #expect(model.feed.first { $0.id == theirs.id }?.reactions.contains { $0.from.id == model.account?.id } == false)
        #expect(room.overWords == "\(name) is done!")

        // They tapped their ping.
        let me = PlayPerson(seat: 0, name: "Ari"), host = PlayPerson(seat: 1, hue: 1, name: name, host: true)
        line.hear(.who([me, host]))
        await until { room.headline == "\(name) is back!" }
        #expect(room.awaited == nil)
        #expect(PlayWords.doing(room.people, you: 0) == "Back to see you 👀")
        // They've had their ping, so what you pick now is only thrown.
        room.pick(.chosen("🌹"))
        await until { chucked() == 11 }
        await model.refreshFeed()
        #expect(model.feed.first { $0.id == theirs.id }?.reactions.contains { $0.from.id == model.account?.id } == false)
        // And went again. Whatever comes next waits.
        line.hear(.who([me]))
        await until { room.awaited == name }
        model.leaveVisit()
    }

    /// Whoever sent it has flushed, but somebody else is still in that loo.
    @Test func aPushFindsWhoeverIsStillThereBeforeAnEmptyLoo() async throws {
        let model = try await model()
        let pals = model.feed.filter { !$0.mine }
        let (gone, there) = (try #require(pals.first), try #require(pals.dropFirst().first))
        await fake.setFlushed([gone.id])
        await fake.setLive([there.id])
        var push = PushRoute(kind: .drop, dropID: gone.id)
        push.liveDropID = there.id
        model.open(push: push)
        await until { model.visiting?.others.count == 1 }
        #expect(model.visiting?.dropID == there.id)
        #expect(model.visiting?.awaited == nil)
        model.leaveVisit()

        await fake.setLive([])
        model.open(push: push)
        await until { model.visiting?.awaited == gone.from.name }
        #expect(model.visiting?.host == gone.from.name)
        #expect(await !fake.counted.contains(.cameTooLate))
        model.leaveVisit()
    }

    private func visit(_ name: String, _ things: [LateVisit.Thing] = [], on drop: String = "mine", id: String? = nil, here: Bool? = nil) -> LateVisit {
        LateVisit(dropID: drop, type: .coffee, from: PersonRef(id: id ?? name, name: name), came: .now, left: "then \(id ?? name)", things: things, here: here)
    }

    /// Back in your own loo from the ping: nothing about it is another poo.
    @Test func thePingPutsYouBackInWithoutAnotherPoo() async throws {
        let model = try await model()
        let mine = try #require(await model.drop(.coffee, to: .all).dropID)
        let logged = model.log.entries.count
        let jordan = visit("Jordan", [.init(id: "0000000a", kind: .pizza), .init(id: "0000000b", kind: .goodOl, emoji: "🦄")], on: mine)
        let maya = visit("Maya", on: mine)
        await fake.setWaiting([jordan, maya])
        model.open(push: PushRoute(kind: .late, dropID: mine))
        await until { model.visiting != nil }
        let room = try #require(model.visiting)
        room.appeared(on: screen)
        #expect(room.isBack)
        #expect(room.host == nil)
        #expect(await fake.returns == [true])
        #expect(await fake.counted.contains(.pushTapped))
        #expect(await !fake.counted.contains(.cameIn))
        let view = VisitView(room: room, told: nil, isBusy: false, onMeToo: {}, onDone: {})
        #expect([view.main, view.other].compactMap { $0?.words } == ["Bye!"])

        // Jordan had left, so what's there is what was left, and who left it.
        await until { room.visit == jordan && room.count == 2 }
        #expect(room.headline == "Jordan came by!")
        #expect(PlayWords.whoCame(room)?.hasPrefix("Jordan came by at ") == true)
        #expect(room.others.isEmpty)
        // It's nobody else's to have again.
        let line = await fake.lines[0]
        line.hear(.who([PlayPerson(seat: 0, name: "Ari"), pal(1, "Theo")]))
        line.hear(.hand(to: 1))
        await until { !room.others.isEmpty }
        #expect(!line.said.contains { if case .all(let things, _) = $0 { !things.isEmpty } else { false } })
        #expect(!line.said.contains { if case .put = $0 { true } else { false } })
        line.hear(.who([PlayPerson(seat: 0, name: "Ari")]))
        for _ in 0..<150 where room.visit != maya { try await Task.sleep(for: .milliseconds(100)) }
        #expect(room.visit == maya)
        for _ in 0..<8 where await fake.seen.count < 2 || room.visit != nil { try await Task.sleep(for: .seconds(1)) }
        #expect(await fake.seen == [jordan, maya])
        #expect(PlayWords.whoCame(room) == "Jordan chucked in 🍕🦄. Maya came by.")

        // Whoever goes from here hasn't flushed anything.
        model.finishVisit()
        #expect(line.said.last == .bye)
        #expect(await fake.stopped.isEmpty)
        #expect(model.log.entries.count == logged)
        #expect(await fake.dropsMadeLive.count == 1)
        #expect(model.tab == .feed)
        #expect(model.focusedDrop == mine)
    }

    /// Jordan is still there, with everything on the screen already.
    @Test func whatAPalIsStillThereWithIsntShownTwice() async throws {
        let mine = try #require(try await model().drop(.coffee, to: .all).dropID)
        let here = visit("Jordan", [.init(id: "0000000a", kind: .pizza)], on: mine, here: true)
        await fake.setWaiting([here])
        let room = PlayRoom(api: fake, dropID: mine, kind: .coffee, isPooping: false, returning: true)
        room.appeared(on: screen)
        await until { await !fake.lines.isEmpty }
        let line = await fake.lines[0]
        line.hear(.who([PlayPerson(seat: 0, name: "Ari"), pal()]))
        line.hear(.all([thing("0000000a", by: 1)]))
        await until { await fake.seen == [here] }
        #expect(room.count == 1)
        #expect(room.visits.isEmpty)
        #expect(room.headline == "Jordan is here!")
        room.leave()
    }

    /// Never tapped the ping: it's all there the next time you go.
    @Test func whatWasLeftWaitsForYourNextPoo() async throws {
        let model = try await model()
        let jordan = visit("Jordan", [.init(id: "0000000a", kind: .pizza)])
        await fake.setWaiting([jordan])
        let done = await model.drop(.pizza, to: .all)
        let room = model.celebration(of: .pizza, done, to: .all, dropID: done.dropID).room
        room.appeared(on: screen)
        await room.rain()
        // It says how sending this one went first.
        #expect(room.visit == nil)
        for _ in 0..<100 where room.visit == nil { try await Task.sleep(for: .milliseconds(100)) }
        #expect(room.visit == jordan)
        #expect(room.isPooping)
        // Flushed before it could be read, so it waits again.
        room.flush()
        try await Task.sleep(for: .seconds(3))
        #expect(await fake.seen.isEmpty)
    }

    /// What has been shown is deleted, so nothing is shown to an empty screen.
    @Test func whoCameWaitsUntilYouCanSeeIt() async throws {
        let mine = try #require(try await model().drop(.coffee, to: .all).dropID)
        let jordan = visit("Jordan", [.init(id: "0000000a", kind: .pizza)])
        await fake.setWaiting([jordan])
        let room = PlayRoom(api: fake, dropID: mine, kind: .coffee, isPooping: true)
        room.showWhoCame(after: 0)
        try await Task.sleep(for: .milliseconds(500))
        #expect(room.visit == nil)
        room.appeared(on: screen)
        await until { room.visit == jordan }
        // Off to another app before it could be read.
        room.hangUp()
        try await Task.sleep(for: .seconds(3))
        #expect(await fake.seen.isEmpty)
        #expect(room.visits.isEmpty)
        room.resume()
        await until { room.visit == jordan }
        #expect(room.visits == [jordan])
        #expect(room.count == 1)
        for _ in 0..<50 where await fake.seen.isEmpty { try await Task.sleep(for: .milliseconds(100)) }
        #expect(await fake.seen == [jordan])
        room.leave()
    }

    @Test func whoCameIsAskedForAgainAfterAPoorConnection() async throws {
        let mine = try #require(try await model().drop(.coffee, to: .all).dropID)
        let jordan = visit("Jordan", on: mine)
        await fake.setWaiting([jordan])
        let room = PlayRoom(api: fake, dropID: mine, kind: .coffee, isPooping: false, returning: true)
        room.appeared(on: screen)
        await until { room.loo != nil }
        await fake.setOffline(true)
        // Long enough for three tries.
        try await Task.sleep(for: .seconds(9))
        #expect(room.visit == nil)
        await fake.setOffline(false)
        for _ in 0..<120 where room.visit == nil { try await Task.sleep(for: .milliseconds(100)) }
        #expect(room.visit == jordan)
        room.leave()
    }

    /// It can't be read behind a sheet, so it isn't deleted until it has been up with nothing over it.
    @Test func whoCameWaitsUntilTheSheetOverItCloses() async throws {
        let mine = try #require(try await model().drop(.coffee, to: .all).dropID)
        // Two with one ID: neither is there twice after it has been put back.
        let jordan = visit("Jordan", [.init(id: "0000000a", kind: .pizza), .init(id: "0000000a", kind: .goodOl, emoji: "🌹")])
        await fake.setWaiting([jordan])
        let room = PlayRoom(api: fake, dropID: mine, kind: .coffee, isPooping: true)
        room.appeared(on: screen)
        room.isUnderSheet = true
        room.showWhoCame(after: 0)
        try await Task.sleep(for: .seconds(1))
        #expect(room.visit == nil)
        room.isUnderSheet = false
        await until { room.visit == jordan && room.count == 2 }
        room.isUnderRing = true
        try await Task.sleep(for: .seconds(3))
        #expect(await fake.seen.isEmpty)
        #expect(room.visits.isEmpty)
        room.isUnderRing = false
        for _ in 0..<50 where await fake.seen.isEmpty { try await Task.sleep(for: .milliseconds(100)) }
        #expect(await fake.seen == [jordan])
        #expect(room.visits == [jordan])
        #expect(room.count == 2)
        room.leave()
    }

    /// Busy, then broken, then fine.
    @Test func whatYouSawIsSaidAgainUntilItIsHeard() async throws {
        let mine = try #require(try await model().drop(.coffee, to: .all).dropID)
        let jordan = visit("Jordan", on: mine)
        await fake.setWaiting([jordan])
        await fake.setSeenErrors([429, 503].map { .api(status: $0, code: "busy", message: "Try again.") })
        let room = PlayRoom(api: fake, dropID: mine, kind: .coffee, isPooping: false, returning: true)
        room.appeared(on: screen)
        for _ in 0..<250 where await fake.seen.isEmpty { try await Task.sleep(for: .milliseconds(100)) }
        #expect(await fake.seen == [jordan])
        room.leave()
    }

    /// Another Jordan is here. The one who came and left nothing is still said, though only `here` tells them apart.
    @Test func aPalWithTheSameNameAsSomebodyHereIsStillShown() async throws {
        let mine = try #require(try await model().drop(.coffee, to: .all).dropID)
        let gone = visit("Jordan", on: mine, here: false)
        await fake.setWaiting([gone])
        let room = PlayRoom(api: fake, dropID: mine, kind: .coffee, isPooping: false, returning: true)
        room.appeared(on: screen)
        await until { await !fake.lines.isEmpty }
        await fake.lines[0].hear(.who([PlayPerson(seat: 0, name: "Ari"), pal()]))
        await until { room.visit == gone }
        #expect(room.others.count == 1)
        room.leave()
    }

    /// One Jordan is here. Another came and left nothing, and one chucked so much that two have the same ID.
    @Test func everyoneWhoCameIsShownWhateverTheirNameAndEverythingTheyLeft() async throws {
        let mine = try #require(try await model().drop(.coffee, to: .all).dropID)
        let quiet = visit("Jordan", on: mine, id: "j1")
        let busy = visit("Jordan", [.init(id: "0000000a", kind: .pizza), .init(id: "0000000a", kind: .goodOl, emoji: "🌹")], on: mine, id: "j2")
        await fake.setWaiting([quiet, busy])
        let room = PlayRoom(api: fake, dropID: mine, kind: .coffee, isPooping: false, returning: true)
        room.appeared(on: screen)
        await until { await !fake.lines.isEmpty }
        await fake.lines[0].hear(.who([PlayPerson(seat: 0, name: "Ari"), pal()]))
        await until { room.visit == quiet }
        for _ in 0..<100 where room.count < 2 { try await Task.sleep(for: .milliseconds(100)) }
        #expect(room.visit == busy)
        #expect(room.count == 2)
        room.leave()
    }

    /// You've gone again by the time you tap it: it's that loo you're in, and still a poo.
    @Test func thePingDuringAnotherPooKeepsYouPooping() async throws {
        let model = try await model()
        let mine = try #require(await model.drop(.coffee, to: .all).dropID)
        let jordan = visit("Jordan", [.init(id: "0000000a", kind: .pizza)], on: mine)
        await fake.setWaiting([jordan])
        model.open(push: PushRoute(kind: .late, dropID: mine))
        await until { model.visiting != nil }
        let room = try #require(model.visiting)
        room.appeared(on: screen)
        await fake.lines[0].hear(.hi(you: 0, loo: "another", f: 0, people: [PlayPerson(seat: 0, poo: true, name: "Ari", kind: .beer)], drop: "newer"))
        await until { room.isPooping }
        #expect(!room.isBack)
        #expect(room.dropID == "newer")
        let view = VisitView(room: room, told: nil, isBusy: false, onMeToo: {}, onDone: {})
        #expect([view.main, view.other].compactMap { $0?.words } == ["Flush 🚽"])
        await until { room.visit == jordan }
        room.leave()
    }

    @Test func saysWhoCameAndWhen() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
        let came = Date(timeIntervalSince1970: 1_798_537_320) // Tuesday 29 December 2026, 9:42
        var one = LateVisit(dropID: "d", type: .coffee, from: PersonRef(id: "j", name: "Jordan"), came: came, left: "", things: [.init(id: "1", kind: .pizza), .init(id: "2", kind: .pizza)])
        func says(_ days: Double) -> String { PlayWords.came(one, now: came + days * 86400, calendar: calendar) }
        #expect(says(0).hasPrefix("Jordan came by at 9:42"))
        #expect(says(0).hasSuffix(", after your coffee one, and chucked these in."))
        #expect(says(1).hasPrefix("Jordan came by yesterday at 9:42"))
        #expect(says(3).hasPrefix("Jordan came by on Tuesday at 9:42"))
        (one.type, one.things) = (.brick, [])
        #expect(says(0).hasSuffix(", after your brick."))
        let others = ["Maya", "Theo", "Sam", "Noa"].map { LateVisit(dropID: "d", type: .pizza, from: PersonRef(id: $0, name: $0), came: came, left: "") }
        #expect(PlayWords.came([one] + others) == "Jordan came by. Maya came by. Theo came by. 2 more came by.")
        #expect(PlayWords.came([]) == nil)
    }

    @Test func aVisitorIsToldWhenEverybodyIsDone() async throws {
        let model = try await model()
        let theirs = try #require(model.feed.first { !$0.mine })
        await fake.setLive([theirs.id])
        model.open(push: PushRoute(kind: .drop, dropID: theirs.id))
        await until { model.visiting != nil }
        let room = try #require(model.visiting)
        await until { room.others.count == 1 }
        let line = await fake.lines[0]
        line.hear(.flush(by: 0, f: 1))
        line.hear(.over)
        await until { room.isOver }
        #expect(PlayWords.over(room.lastOut) == "\(theirs.from.name) is done!")
    }

    /// Tapping the push of a pal you're already in the loo with is no flush.
    @Test func aPushFromTheSameLooKeepsYouPooping() async throws {
        let model = try await model()
        let theirs = try #require(model.feed.first { !$0.mine })
        await fake.setLive([theirs.id])
        model.open(push: PushRoute(kind: .drop, dropID: theirs.id))
        await until { model.visiting != nil }
        let room = try #require(model.visiting)
        await until { !room.others.isEmpty }
        await fake.lines[0].hear(.hi(you: 1, loo: "loo-\(theirs.id)", f: 0, people: [pal(0, poo: true), PlayPerson(seat: 1, hue: 1, poo: true, name: "Ari", kind: .beer)], drop: "mine"))
        await until { room.isPooping }
        // Its own way back in, for when that pal has flushed.
        #expect(room.dropID == "mine")
        #expect(room.kind == .beer)
        model.open(push: PushRoute(kind: .drop, dropID: theirs.id))
        await until { await fake.lines.count == 2 }
        await until { model.visiting !== room }
        #expect(await !fake.lines[0].said.contains(.bye))
        #expect(await fake.stopped.isEmpty)
    }

    /// The real tabs, on the feed: a loo is put up on the wheel's tab while that's still hidden.
    private func show(_ model: AppModel) async throws -> UIWindow {
        let window = UIWindow(windowScene: try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first))
        window.rootViewController = UIHostingController(rootView: MainStage().environment(model).ouroTheme(.poopalz).ouroToaster())
        window.makeKeyAndVisible()
        try await Task.sleep(for: .seconds(1))
        model.tab = .feed
        try await Task.sleep(for: .seconds(1))
        return window
    }

    @Test func theirScreenStaysUpUntilYouGo() async throws {
        let model = try await model()
        let window = try await show(model)
        defer { window.isHidden = true }
        let theirs = try #require(model.feed.first { !$0.mine })
        await fake.setLive([theirs.id])
        model.open(push: PushRoute(kind: .drop, dropID: theirs.id))
        await until { model.visiting != nil }
        let line = try #require(await fake.lines.last)
        try await Task.sleep(for: .seconds(2))
        #expect(model.visiting != nil)
        #expect(!line.isClosed)
        model.tab = .pals
        await until { model.visiting == nil }
    }

    @Test func bargesInFromTheFeed() async throws {
        let model = try await model()
        let theirs = try #require(model.feed.first { !$0.mine })
        #expect(theirs.here == false)
        await fake.setLive([theirs.id])
        await model.refreshFeed()
        #expect(model.feed.filter { $0.here == true }.map(\.id) == [theirs.id])
        // Beside the feed on an open Duo is the wheel, with a sheet up.
        model.tab = .wheel
        let sheet = model.visit
        model.bargeIn(on: theirs.id) { Issue.record("they're there") }
        #expect(model.tab == .feed)
        await until { model.visiting != nil }
        #expect(model.tab == .wheel)
        #expect(model.visit != sheet)
        await until { await fake.counted.contains(.bargedIn) }
        #expect(await !fake.counted.contains(.pushTapped))
        #expect(await !fake.counted.contains(.cameIn))
        model.finishVisit()
        #expect(model.focusedDrop == theirs.id)

        await fake.setLive([])
        var missed = false
        model.bargeIn(on: theirs.id) { missed = true }
        await until { missed }
        #expect(model.visiting == nil)
        #expect(model.tab == .feed)
    }

    /// The totals say why a tap on a push didn't get anybody in.
    @Test func aTapThatMissesSaysWhy() async throws {
        let model = try await model()
        let theirs = try #require(model.feed.first { !$0.mine })
        await fake.setLive([])
        model.open(push: PushRoute(kind: .drop, dropID: theirs.id))
        await until { await fake.counted.contains(.cameTooLate) }
        #expect(model.visiting == nil)
        #expect(await !fake.counted.contains(.couldntComeIn))
    }

    @Test func aTapWithNoSignalSaysWhy() async throws {
        let model = try await model()
        let theirs = try #require(model.feed.first { !$0.mine })
        await fake.setOffline(true)
        model.open(push: PushRoute(kind: .drop, dropID: theirs.id))
        // It tries three times first. Then the count waits on the phone, and is told once there's signal.
        try await Task.sleep(for: .seconds(3))
        #expect(await !fake.counted.contains(.couldntComeIn))
        await fake.setOffline(false)
        await until {
            model.telemetry.used(.app)
            return await fake.counted.contains(.couldntComeIn)
        }
        #expect(await !fake.counted.contains(.cameTooLate))
    }

    @Test func aDropFromTheFeedStaysAwake() async throws {
        let model = try await model()
        let window = try await show(model)
        defer { window.isHidden = true }
        let theirs = try #require(model.feed.first { !$0.mine })
        model.landed = await model.meToo(.pizza, on: theirs.id, live: false)
        model.tab = .wheel
        await until { await !fake.lines.isEmpty }
        let line = await fake.lines[0]
        try await Task.sleep(for: .seconds(2))
        #expect(!line.isClosed)
        model.tab = .pals
        await until { line.isClosed }
    }

    @Test func blocksSomebodyByWhereTheySit() async throws {
        let model = try await model()
        let done = await model.drop(.pizza, to: .all)
        let room = model.celebration(of: .pizza, done, to: .all, dropID: done.dropID).room
        room.appeared(on: screen)
        await until { !room.people.isEmpty }
        let mine = try #require(done.dropID)
        #expect(room.loo == "loo-\(mine)")
        try await model.block(pal(3, nil), in: "loo-\(mine)", report: true)
        #expect(await fake.blockedSeats == ["loo-\(mine) 3"])
    }

    /// In a pal's loo what you pick is your reaction to theirs as well. In your own there's nobody to react to.
    @Test func whatYouPickFliesAndIsYourReaction() async throws {
        let model = try await model()
        let theirs = try #require(model.feed.first { !$0.mine })
        await fake.setLive([theirs.id])
        model.open(push: PushRoute(kind: .drop, dropID: theirs.id))
        await until { model.visiting != nil }
        let room = try #require(model.visiting)
        room.appeared(on: screen)
        await until { !room.others.isEmpty }
        // Coming in throws five by itself.
        await until { room.count == 5 }
        room.pick(.chosen("🦄"))
        await until { room.count == 10 }
        let line = await fake.lines[0]
        #expect(line.said.count { if case .put(let thing, _) = $0 { thing.emoji == "🦄" } else { false } } == 5)
        await model.refreshFeed()
        #expect(model.feed.first { $0.id == theirs.id }?.reactions.contains { $0.emoji == "🦄" && $0.from.id == model.account?.id } == true)

        let done = await model.drop(.pizza, to: .all)
        let mine = model.celebration(of: .pizza, done, to: .all, dropID: done.dropID).room
        mine.appeared(on: screen)
        mine.pick(.chosen("🦄"))
        await until { mine.count == 5 }
        #expect(mine.count == 5)
    }

    /// A picture is sent once, and everything thrown after names it. Whoever can't see it sees a 💩.
    @Test func aPictureFliesAndIsYourReaction() async throws {
        let model = try await model()
        let theirs = try #require(model.feed.first { !$0.mine })
        await fake.setLive([theirs.id])
        model.open(push: PushRoute(kind: .drop, dropID: theirs.id))
        await until { model.visiting != nil }
        let room = try #require(model.visiting)
        room.appeared(on: screen)
        await until { room.count == 5 }
        let png = try #require(Pictures.small(UIImage(systemName: "star")!))
        room.pick(.picture(png))
        await until { room.count == 10 }
        let name = try #require(room.picked?.picture)
        #expect(model.pictures[name] != nil)
        let line = await fake.lines[0]
        #expect(line.said.count { if case .put(let thing, _) = $0 { thing.picture == name && thing.emoji == nil } else { false } } == 5)
        await until { await (try? fake.feed(before: nil, limit: 50))?.items.contains { $0.reactions.contains { $0.picture == name } } == true }
        // One that won't go says so, and nothing flies.
        await fake.setOffline(true)
        room.pick(.picture(png))
        await until { room.headline == "That one didn't go. Try again?" }
        #expect(room.picked?.picture == name)
    }

    @Test func theFeedSaysOnceWhoReactedWhileYouWereAway() async throws {
        let start = Date.now
        func from(_ name: String, _ emoji: Chosen, _ minute: Double) -> Reaction { Reaction(from: PersonRef(id: name, name: name), emoji: emoji, at: start + minute * 60) }
        var seed = FakePoopalzService.Seed.crowd()
        seed.feed.append(FeedItem(id: "mine", from: PersonRef(id: "me", name: "Ari"), type: .pizza, at: start, mine: true, reactions: [from("Sam", "👏", -1)]))
        let fake = FakePoopalzService(seed: seed)
        let model = try await model(fake)
        func news() -> [Chosen] { model.newlyReacted.flatMap(\.reactions).map(\.chosen) }
        // What was there before this phone looked isn't news.
        model.tab = .feed
        model.lookedAtFeed()
        #expect(news().isEmpty)
        model.tab = .wheel
        await fake.add(from("Riley", "🦄", 1), to: "mine")
        // Heard of on another page, so not seen yet.
        await model.refreshFeed()
        model.tab = .feed
        model.lookedAtFeed()
        #expect(news() == ["🦄"])
        // Still there while you look, and gone the next time.
        await model.refreshFeed()
        #expect(news() == ["🦄"])
        model.lookedAtFeed()
        #expect(news().isEmpty)
    }

    /// It's from the feed, and it's about this poo, so it does land here. But she isn't in the loo.
    @Test func aReactionToThisPooDoesntSoundAsIfTheyreHere() async throws {
        let model = try await model()
        let done = await model.drop(.pizza, to: .all)
        let room = model.celebration(of: .pizza, done, to: .all, dropID: done.dropID).room
        room.appeared(on: screen)
        await until { await !fake.lines.isEmpty }
        await fake.lines[0].hear(.react(name: "Nina", emoji: "🦖", at: .now))
        await until { room.headline == "Nina reacted 🦖" }
        #expect(PlayWords.under(room) == "Just you and your poo")
        room.flush()
    }

    @Test func aStreakThatWentUpIsShownOnceAndNotTheOnesYouCameWith() async throws {
        let model = try await model()
        await model.refreshPals()
        #expect(await model.streaksUp().isEmpty)
        let theirs = try #require(model.feed.first { $0.from.name == "Felix" })
        try await model.react(to: theirs, with: "🔥")
        let up = await model.streaksUp()
        #expect(up.map(\.name) == ["Felix"])
        #expect(await model.streaksUp().isEmpty)
        // Seven is one of the numbers that get a party.
        let room = PlayRoom(api: fake, dropID: nil, kind: .pizza, isPooping: true)
        room.appeared(on: screen)
        room.fired(up)
        #expect(room.headline == "🔥 7-day streak with Felix! A whole week!")
        #expect(room.parties == 1)
        // Felix isn't here, so nothing lands as if he were.
        #expect(room.count == 0)
        // However it got there, your next poo has the badge for it.
        _ = await model.drop(.pizza, to: .all)
        #expect(model.log.badges == [.regulars])
    }

    /// The first day isn't a streak yet.
    @Test func goingTooFromTheFeedIsAnAnswer() async throws {
        let model = try await model()
        await model.refreshPals()
        let theirs = try #require(model.feed.first { $0.from.name == "Maya" })
        _ = await model.meToo(.pizza, on: theirs.id, live: false)
        #expect(await model.streaksUp().isEmpty)
        #expect(model.pals.first { $0.name == "Maya" }?.streak == 1)
    }

    @Test func saysWhoseStreakWentUp() {
        func pal(_ name: String, _ streak: Int) -> Pal { Pal(id: name, name: name, streak: streak) }
        #expect(PlayWords.fired([pal("Nina", 12)]) == "🔥 12-day streak with Nina!")
        #expect(PlayWords.fired([pal("Nina", 12), pal("Dana", 3)]) == "🔥 Streaks: Nina 12, Dana 3 It's a thing now!")
        #expect(PlayWords.fired(["a", "b", "c", "d"].map { pal($0, 2) }) == "🔥 Streaks: a 2, b 2, c 2 and 1 more")
    }

    @Test func saysWhoReactedAndToWhichPoo() {
        // A Sunday, at midday.
        let now = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 27, hour: 12))!
        func poo(_ days: Int, _ from: [String], _ emoji: Chosen = "😂") -> FeedItem {
            FeedItem(id: "\(days)", from: PersonRef(id: "me", name: "Ari"), type: .goodOl, at: Calendar.current.date(byAdding: .day, value: -days, to: now)! - 3600, mine: true,
                     reactions: from.enumerated().map { Reaction(from: PersonRef(id: $1, name: $1), emoji: emoji, at: now - Double($0)) })
        }
        let today = (now - 3600).formatted(date: .omitted, time: .shortened)
        #expect(NewlyReacted.words([poo(0, ["Nina"])], now: now) == "Nina reacted to your \(today) poo with 😂")
        #expect(NewlyReacted.words([poo(1, ["Nina"], Chosen(picture: "ninas"))], now: now) == "Nina reacted to your poo yesterday with a picture")
        #expect(NewlyReacted.words([poo(2, ["Nina", "Dana"])], now: now) == "Nina and Dana reacted to your poo on Friday")
        #expect(NewlyReacted.words([poo(15, ["Nina", "Dana", "Riley", "Sam"])], now: now) == "Nina and 3 others reacted to your poo on Dec 12")
        #expect(NewlyReacted.words([poo(0, ["Nina"]), poo(1, ["Nina"])], now: now) == "Nina reacted to your earlier poos")
    }

    @Test func saysWhoIsHere() {
        let (jordan, friend, somebody) = (pal(poo: true), pal(2, nil, through: "Jordan"), pal(3, nil))
        #expect(PlayWords.here([jordan]) == "Jordan is here!")
        #expect(PlayWords.here([somebody]) == "Somebody is here!")
        #expect(PlayWords.here([jordan, friend, somebody]) == "Jordan, Jordan's pal, and somebody are here!")
        #expect(PlayWords.here([friend, pal(4, nil, through: "Jordan"), somebody, pal(5, nil)]) == "2 of Jordan's pals and 2 others are here!")
        #expect(PlayWords.row([you, jordan, friend], you: 0) == "Here: you, Jordan, having a spicy one, and Jordan's pal")
        #expect(PlayWords.inOrder([somebody, friend, jordan, you], you: 0).map(\.seat) == [0, 1, 2, 3])
    }

    @Test func saysWhetherYoureAloneAndIfNotWithWhom() {
        let (jordan, maya, dana) = (pal(poo: true), pal(2, "Maya"), pal(3, "Dana"))
        func says(_ people: [PlayPerson], you: Int = 0) -> [String] { [PlayWords.company(people, you: you), PlayWords.doing(people, you: you)] }
        #expect(says([you]) == ["Just you and your poo", "If a pal pops in, you'll see their name up there."])
        #expect(says([you, maya]) == ["Maya is in here with you", "Popped in to keep you company 👀"])
        #expect(says([you, jordan]) == ["Jordan is in here with you", "Poop synced! 🍕🔥"])
        #expect(says([jordan, maya], you: 2) == ["Jordan is in here with you", "Having a spicy one 🔥"])
        #expect(says([you, jordan, maya]) == ["Jordan and Maya are in here with you", "2 pooping, 1 watching"])
        #expect(says([you, jordan, maya, dana]) == ["Jordan and 2 others are in here with you", "2 pooping, 2 watching"])
        // Nobody's name or kind is given away.
        #expect(says([you, pal(2, nil, poo: true)]) == ["Somebody is in here with you", "Poop synced! 🍕💩"])
        #expect(says([you, pal(2, nil), pal(3, nil)])[0] == "2 people are in here with you")
        #expect(says([you, jordan, pal(2, nil, through: "Jordan")])[0] == "Jordan and 1 other are in here with you")
        // A phone in a pocket keeps its place, but nobody is looking.
        var pocketed = jordan
        pocketed.asleep = true
        #expect(says([you, pocketed]) == ["Just you for now", "Jordan's phone is away 💤"])
        #expect(says([you, pocketed, maya])[0] == "Maya is in here with you")
        var brewing = jordan
        (brewing.poo, brewing.kind) = (false, .warning)
        #expect(says([brewing, maya], you: 2) == ["Jordan is in here with you", "Has one brewing 🚨"])
        #expect(PlayWords.emoji(brewing) == "🚨")
        #expect(PlayWords.emoji(pal(2, nil, poo: true)) == "💩")
        #expect(PlayWords.emoji(pal(2)) == "👀")
        #expect(PlayWords.synced([you, jordan, jordan]) == "TRIPLE POOP!")
        #expect(PlayWords.synced([you, jordan, jordan, jordan]) == "FOUR ON THE THRONE!")
        #expect(PlayWords.over(nil, [brewing, maya]) == "False alarm! 🚨")
    }
}
