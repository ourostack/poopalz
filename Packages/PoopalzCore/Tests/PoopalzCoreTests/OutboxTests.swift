import Foundation
import Testing
@testable import PoopalzCore

@Suite struct TheOutbox {
    let now = Date(timeIntervalSince1970: 1_797_789_600)

    @Test func itHoldsNoHealthFields() throws {
        let drop = OutboxDrop(id: "c1", type: .baby, audience: .pals(["a"]), at: now)
        let json = String(decoding: try JSONEncoder.poopalz.encode(drop), as: UTF8.self)
        for word in ["bristol", "notice", "blood", "pain", "pale", "black"] { #expect(!json.lowercased().contains(word)) }
        #expect(try JSONDecoder.poopalz.decode(OutboxDrop.self, from: Data(json.utf8)) == drop)
    }

    @Test func audienceRoundTrips() throws {
        for audience in [Audience.all, .pals(["a", "b"])] {
            #expect(try JSONDecoder.poopalz.decode(Audience.self, from: JSONEncoder.poopalz.encode(audience)) == audience)
        }
    }

    @Test func addingTwiceKeepsOne() {
        var outbox = Outbox()
        let drop = OutboxDrop(id: "c1", type: .baby, audience: .all, at: now)
        outbox.add(drop)
        outbox.add(drop)
        #expect(outbox.count == 1)
    }

    @Test func oneThatTurnsIntoAnotherKeepsItsTurn() {
        var outbox = Outbox()
        for id in ["c1", "c2"] { outbox.add(OutboxDrop(id: id, type: .warning, audience: .all, at: now)) }
        outbox.replace("c1", with: OutboxDrop(id: "c3", type: .baby, audience: .all, at: now))
        outbox.replace("gone", with: OutboxDrop(id: "c4", type: .baby, audience: .all, at: now))
        #expect(outbox.items.map(\.id) == ["c3", "c2", "c4"])
    }

    @Test func backoffDoublesUpToFifteenMinutes() {
        #expect(Outbox.backoff(attempts: 1) == 5)
        #expect(Outbox.backoff(attempts: 2) == 10)
        #expect(Outbox.backoff(attempts: 4) == 40)
        #expect(Outbox.backoff(attempts: 30) == 900)
    }

    @Test func aFailureWaitsItsTurnUnlessForced() {
        var outbox = Outbox()
        outbox.add(OutboxDrop(id: "c1", type: .baby, audience: .all, at: now))
        #expect(outbox.due(now: now).map(\.id) == ["c1"])
        outbox.failed("c1", now: now)
        #expect(outbox.due(now: now.addingTimeInterval(4)).isEmpty)
        #expect(outbox.due(now: now.addingTimeInterval(4), force: true).map(\.id) == ["c1"])
        #expect(outbox.due(now: now.addingTimeInterval(5)).map(\.id) == ["c1"])
        #expect(outbox.nextAttempt == now.addingTimeInterval(5))
    }

    @Test func oneThatsDueBringsThoseBeforeIt() {
        var outbox = Outbox()
        for id in ["c1", "c2", "c3"] { outbox.add(OutboxDrop(id: id, type: .baby, audience: .all, at: now)) }
        for _ in 0..<6 { outbox.failed("c1", now: now); outbox.failed("c3", now: now) }
        outbox.failed("c2", now: now)
        #expect(outbox.due(now: now.addingTimeInterval(4)).isEmpty)
        #expect(outbox.due(now: now.addingTimeInterval(5)).map(\.id) == ["c1", "c2"])
    }

    @Test func staleDropsAreLetGo() {
        var outbox = Outbox()
        outbox.add(OutboxDrop(id: "old", type: .baby, audience: .all, at: now.addingTimeInterval(-90_000)))
        outbox.add(OutboxDrop(id: "new", type: .baby, audience: .all, at: now.addingTimeInterval(-60)))
        #expect(outbox.pruneStale(now: now).map(\.id) == ["old"])
        #expect(outbox.items.map(\.id) == ["new"])
    }

    @Test func oneFromEarlierIsNeverTooOld() throws {
        var outbox = Outbox()
        outbox.add(OutboxDrop(id: "earlier", type: .baby, audience: .all, at: now.addingTimeInterval(-9 * 86_400), earlier: true))
        #expect(outbox.pruneStale(now: now).isEmpty)
        #expect(outbox.due(now: now).map(\.id) == ["earlier"])
        // One saved by a build from before there were any reads back as an ordinary one.
        let old = try JSONEncoder.poopalz.encode(OutboxDrop(id: "c1", type: .baby, audience: .all, at: now))
        #expect(!String(decoding: old, as: UTF8.self).contains("earlier"))
    }

    @Test func changingTheTimeOfOneThatWaits() {
        var outbox = Outbox()
        let (news, warning, earlier) = (UUID(), UUID(), UUID())
        outbox.add(OutboxDrop(id: "news", type: .baby, audience: .all, at: now, logEntry: news, too: "theirs"))
        outbox.add(OutboxDrop(id: "warning", type: .warning, audience: .all, at: now, logEntry: warning))
        outbox.add(OutboxDrop(id: "earlier", type: .baby, audience: .all, at: now, logEntry: earlier, earlier: true))
        let before = outbox
        for id in [news, warning] { outbox.move(id, to: now.addingTimeInterval(-86_000)) }
        #expect(outbox == before)
        outbox.move(earlier, to: now.addingTimeInterval(-3 * 86_400))
        #expect(outbox.items.last?.at == now.addingTimeInterval(-3 * 86_400))
        #expect(outbox.pruneStale(now: now.addingTimeInterval(3600)).isEmpty)
    }

    @Test func whatToDoAfterAFailure() {
        #expect(Outbox.disposition(for: PoopalzServiceError.unreachable) == .retry)
        #expect(Outbox.disposition(for: PoopalzServiceError.api(status: 429, code: "rate_limited", message: "")) == .retry)
        #expect(Outbox.disposition(for: PoopalzServiceError.api(status: 401, code: "unauthorized", message: "")) == .retry)
        #expect(Outbox.disposition(for: PoopalzServiceError.api(status: 400, code: "stale_drop", message: "")) == .drop)
        #expect(Outbox.disposition(for: PoopalzServiceError.api(status: 400, code: "not_a_pal", message: "")) == .drop)
    }

    @Test func theFileRoundTrips() throws {
        let file = OutboxFile(url: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathComponent("outbox.json"))
        #expect(file.load() == Outbox())
        var outbox = Outbox()
        outbox.add(OutboxDrop(id: "c1", type: .giant, audience: .pals(["x"]), at: now, logEntry: UUID()))
        try file.save(outbox)
        #expect(file.load() == outbox)
    }

    @Test func eachAccountHasItsOwnFile() throws {
        let file = OutboxFile(url: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathComponent("outbox.json"))
        let ari = Outbox(items: [OutboxDrop(id: "c1", type: .giant, audience: .all, at: now)])
        try file.shelf(for: "ari").save(ari)
        #expect(file.shelf(for: "guest").load().isEmpty)
        #expect(file.load().isEmpty)
        try file.save(Outbox())
        #expect(file.shelved == ["ari"], "The one nobody owns yet isn't anyone's")
        try file.shelf(for: "guest").delete()
        #expect(file.shelf(for: "ari").load() == ari)
        try file.shelf(for: "ari").delete()
        #expect(file.shelf(for: "ari").load().isEmpty)
    }

    @Test func theFakeHonoursClientID() async throws {
        let fake = FakePoopalzService(seed: .crowd())
        _ = try await fake.createAccount(name: "Ari", handle: "ari_m", proof: "p")
        let first = try await fake.sendDrop(type: .goodOl, to: .all, clientID: "c1", at: Date().addingTimeInterval(-60), live: nil, too: nil, loo: nil, says: Says(), brewed: nil)
        let again = try await fake.sendDrop(type: .goodOl, to: .all, clientID: "c1", at: Date().addingTimeInterval(-60), live: nil, too: nil, loo: nil, says: Says(), brewed: nil)
        #expect(first == again)
        #expect(await fake.dropsMade == 1)
    }
}
