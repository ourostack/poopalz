import Foundation
import PoopalzCore
import Testing
@testable import Poopalz

@MainActor @Suite struct SharedSendsTests {
    private func drop(_ id: String) -> OutboxDrop {
        var drop = OutboxDrop(id: id, type: .coffee, audience: .all, at: Date(timeIntervalSince1970: 1_800_000_000), logEntry: UUID())
        (drop.attempts, drop.nextAttempt) = (1, .now)
        return drop
    }

    private func outbox(_ drops: [OutboxDrop]) throws -> Data { try JSONEncoder.poopalz.encode(Outbox(items: drops)) }

    private func request(to server: OneAnswer) -> @MainActor (OutboxDrop) throws -> URLRequest {
        { drop in
            var request = URLRequest(url: server.url)
            (request.httpMethod, request.httpBody) = ("POST", Data(drop.id.utf8))
            return request
        }
    }

    /// What iOS has and could still send.
    private func held(by sends: SharedSends) async -> [String?] {
        await sends.iPhoneSends.session.allTasks.filter { $0.state == .running || $0.state == .suspended }.map(\.taskDescription)
    }

    /// iOS sends the first, and isn't told the app is done until it has the second.
    @Test func iOSHasTheNextOneBeforeTheAppSleepsAgain() async throws {
        let server = try await OneAnswer()
        let (first, second) = (drop("first"), drop("second"))
        var (errands, hasNext, sleptWithNext): ([Data], Bool, Bool?) = ([], false, nil)
        var sends: SharedSends!
        sends = SharedSends(name: "test-\(UUID().uuidString)", request: request(to: server), wakes: { true }, leave: { errands.append($0) }) {
            try? await Task.sleep(for: .milliseconds(300))
            try? await sends.keep(self.outbox([second]))
            hasNext = true
        }
        try await sends.keep(outbox([first, second]))
        for _ in 0..<600 where errands.isEmpty { try await Task.sleep(for: .milliseconds(100)) }
        sends.woken { sleptWithNext = hasNext }
        sends.iPhoneSends.urlSessionDidFinishEvents(forBackgroundURLSession: sends.iPhoneSends.session)
        for _ in 0..<600 where errands.count < 2 || sleptWithNext == nil { try await Task.sleep(for: .milliseconds(100)) }
        #expect(await server.bodies == ["first", "second"])
        #expect(sleptWithNext == true)
        let told = try errands.map { try JSONDecoder.poopalz.decode(SharedSends.Errand.self, from: $0).sentAsleep.drop }
        #expect(told.map(IPhoneSends.label) == [first, second].map(IPhoneSends.label))
    }

    /// The host can hold an errand until the app is updated. When it lets go, that doesn't end a later wake.
    @Test func theAppSleepsEvenIfTheSharedCodeNeverCatchesUp() async throws {
        let server = try await OneAnswer()
        var (slept, waiting): ([String], [CheckedContinuation<Void, Never>]) = ([], [])
        let sends = SharedSends(name: "test-\(UUID().uuidString)", limit: .seconds(3), request: request(to: server), wakes: { true }, leave: { _ in }) {
            await withCheckedContinuation { waiting.append($0) }
        }
        func wake(_ name: String) {
            sends.woken { slept.append(name) }
            sends.iPhoneSends.urlSessionDidFinishEvents(forBackgroundURLSession: sends.iPhoneSends.session)
        }
        wake("first")
        for _ in 0..<600 where slept.isEmpty { try await Task.sleep(for: .milliseconds(100)) }
        #expect(slept == ["first"])
        wake("second")
        for _ in 0..<600 where waiting.count < 2 { try await Task.sleep(for: .milliseconds(10)) }
        try #require(waiting.count == 2)
        waiting[0].resume()
        for _ in 0..<10 { await Task.yield() }
        #expect(slept == ["first"])
        waiting[1].resume()
        for _ in 0..<600 where slept.count < 2 { try await Task.sleep(for: .milliseconds(100)) }
        #expect(slept == ["first", "second"])
    }

    /// Somebody is signed out as soon as `keep` returns, so by then iOS has nothing of theirs.
    @Test func iOSHasNothingElseOnceKeepReturns() async throws {
        let server = try await OneAnswer()
        let sends = SharedSends(name: "test-\(UUID().uuidString)", request: request(to: server), wakes: { true }, leave: { _ in }, caughtUp: {})
        var waiting = drop("c1")
        waiting.nextAttempt = .now + 600
        // iOS lets go at once most times, so once wouldn't show it.
        for _ in 0..<40 {
            try await sends.keep(outbox([waiting]))
            #expect(await held(by: sends) == [IPhoneSends.label(waiting)])
            try await sends.keep(outbox([]))
            #expect(await held(by: sends).isEmpty)
        }

        // One the host gave up on doesn't put it back.
        let old = try outbox([waiting])
        let late = Task { try await sends.keep(old) }
        late.cancel()
        _ = await late.result
        #expect(await held(by: sends).isEmpty)
    }

    /// Only one the API took can be crossed off.
    @Test func theSharedCodeHearsWhetherItGotThere() throws {
        let waiting = drop("c1")
        let made = Drop(id: "d1", type: waiting.type, at: waiting.at, recipientCount: 2)
        let answer = try JSONEncoder.poopalz.encode(["drop": made])
        func heard(_ answer: Data?) throws -> Drop? {
            let errand = try #require(SharedSends.errand(IPhoneSends.label(waiting), answer))
            return try JSONDecoder.poopalz.decode(SharedSends.Errand.self, from: errand).sentAsleep.answer
        }
        #expect(try heard(answer) == made)
        #expect(try heard(nil) == nil)
        #expect(SharedSends.errand("not a drop", answer) == nil)
    }
}
