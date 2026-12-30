import Foundation
import Testing
@testable import Poopalz
import PoopalzCore

/// How long a tap could have to wait behind a long log. Other tests share the main thread and add to it, so the limit
/// here is a few frames: enough to notice the app writing out the whole log. `SavedLogTests` checks that a save alone never costs one.
@MainActor @Suite(.serialized) struct LogSaveTimingTests {
    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private let log = GutLog(entries: (0..<1_500).map { GutLogEntry(type: .goodOl, at: Date(timeIntervalSince1970: Double($0) * 3600)) })

    /// The longest the main run loop went without a turn.
    @MainActor private final class Beat {
        private let clock = ContinuousClock()
        private lazy var last = clock.now
        private(set) var longest = Duration.zero

        func beat() {
            let now = clock.now
            (last, longest) = (now, max(longest, now - last))
        }
        func start() { (last, longest) = (clock.now, .zero) }
    }

    /// In milliseconds.
    private func longestHold(_ work: () async throws -> Void) async rethrows -> Double {
        let beat = Beat()
        let timer = Timer(timeInterval: 0.001, repeats: true) { _ in MainActor.assumeIsolated { beat.beat() } }
        RunLoop.main.add(timer, forMode: .common)
        try? await Task.sleep(for: .milliseconds(50))
        beat.start()
        try await work()
        try? await Task.sleep(for: .milliseconds(20))
        timer.invalidate()
        return beat.longest / .milliseconds(1)
    }

    @Test func howLongSavingALongLogHoldsTheMainThread() async throws {
        let file = GutLogFile(url: folder.appendingPathComponent("log.json"))
        try file.save(log)
        // What every change did on the main thread before it was done in pieces.
        let whole = try await longestHold {
            let saved = try file.load()
            try file.save(GutLog.merging(phone: log, server: saved))
        }

        let defaults = try #require(UserDefaults(suiteName: "poopalz.timing.\(UUID().uuidString)"))
        let model = AppModel(api: FakePoopalzService(), tokens: MemoryTokenStore(), logFile: file, defaults: defaults)
        #expect(model.log.count == 1_500)
        var tries: [Double] = []
        for _ in 0..<5 {
            tries.append(await longestHold {
                model.logPrivately(.pizza)
                await model.logSaved()
                guard let newest = model.log.entries.last else { return }
                model.changeDetails(of: newest.id) { $0.ateNote = "corn" }
                await model.logSaved()
                model.deletePoo(newest.id)
                await model.logSaved()
            })
        }
        let pieces = tries.min()!
        #expect(!model.logUnsaved)
        #expect(try file.load().count == 1_500)
        #expect(pieces < whole / 12, "The app holds up taps for the whole log")
        print("Longest hold of the main thread to save 1,500 entries: \(whole) ms whole, \(tries) ms in pieces")
    }

    @Test func howLongABackupOfALongLogHoldsTheMainThread() async throws {
        let account = Account(id: "timing", name: "Test", handle: "timing", inviteCode: "timing")
        let backup = LogBackup(api: FakePoopalzService(account: account), keys: MemoryLogKeyStore(),
                               defaults: try #require(UserDefaults(suiteName: "poopalz.timing.\(UUID().uuidString)")))
        let hold = await longestHold { await backup.sync(accountID: account.id, log: { log }, adopt: { _ in }) }
        #expect(backup.status == .saved)
        print("Longest hold of the main thread to back up 1,500 entries: \(hold) ms")
    }
}
