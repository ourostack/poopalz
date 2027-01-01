import Foundation
import PoopalzCore

/// `IPhoneSends` for the pages every platform shares (#618). Their code runs only while the app does, so it says what waits
/// in a job of the app's own, and hears what iOS did in an errand, which is kept until it has. Today's app doesn't use this.
@MainActor final class SharedSends {
    /// The job's name in Ouro's host.
    static let job = "App.SendAsleep"

    /// What the errand holds, under `sentAsleep`.
    struct Errand: Codable, Equatable {
        struct Sent: Codable, Equatable {
            /// What iOS sent, with its tries set back to none. Only that can be crossed off: a 🚨 can have become something
            /// else since, under the same key.
            var drop: OutboxDrop
            /// Nil when it never got there, so it's the shared code's to try.
            var answer: Drop?
        }

        var sentAsleep: Sent
    }

    private(set) var iPhoneSends: IPhoneSends!
    private let caughtUp: @MainActor () async -> Void
    private let limit: Duration

    /// `leave` writes an errand down. `caughtUp` returns once the shared code is done with them and has said what waits now.
    ///
    /// The session has the name today's app gives it, so the copies that app gave iOS before an update are found here, and
    /// taken back if they no longer wait. iOS gives a woken app about 30 seconds, so `limit` is less.
    init(name: String = IPhoneSends.name, limit: Duration = .seconds(20), request: @escaping @MainActor (OutboxDrop) throws -> URLRequest, wakes: @escaping @MainActor () -> Bool = IPhoneSends.iOSWakesUs,
         leave: @escaping @MainActor (Data) -> Void, caughtUp: @escaping @MainActor () async -> Void) {
        (self.limit, self.caughtUp) = (limit, caughtUp)
        iPhoneSends = IPhoneSends(name: name, request: request, wakes: wakes) { label, answer in
            if let errand = Self.errand(label, answer) { leave(errand) }
        }
    }

    /// Does the job. It's given the whole outbox, as its file has it, each time that changes and when the app opens. iOS has
    /// nothing else once this returns.
    ///
    /// The host doesn't keep jobs in order, so the shared code asks for one at a time, and signs somebody out only after the
    /// one with nothing in it has ended. Otherwise an older outbox could land last, and a drop go as whoever signs in next.
    func keep(_ outbox: Data) async throws {
        let drops = try JSONDecoder.poopalz.decode(Outbox.self, from: outbox).items
        // The shared code has stopped waiting for this one, and may have asked for a newer.
        try Task.checkCancellation()
        iPhoneSends.keep(drops)
        await iPhoneSends.settled()
    }

    /// iOS woke the app for this. `done` lets it sleep again, so first the next drop has to be with iOS.
    func woken(_ done: @escaping () -> Void) {
        iPhoneSends.woken = { [caughtUp, limit] in
            let wake = Wake(done)
            Task {
                await caughtUp()
                wake.end()
            }
            Task {
                try? await Task.sleep(for: limit)
                wake.end()
            }
        }
    }

    /// Ends once, so a wait left over from one wake can't end the next.
    @MainActor private final class Wake {
        private var done: (() -> Void)?
        init(_ done: @escaping () -> Void) { self.done = done }

        func end() {
            let done = done
            self.done = nil
            done?()
        }
    }

    static func errand(_ label: String, _ answer: Data?) -> Data? {
        guard let drop = try? JSONDecoder.poopalz.decode(OutboxDrop.self, from: Data(label.utf8)) else { return nil }
        return try? JSONEncoder.poopalz.encode(Errand(sentAsleep: .init(drop: drop, answer: answer.flatMap(HTTPPoopalzService.drop))))
    }
}
