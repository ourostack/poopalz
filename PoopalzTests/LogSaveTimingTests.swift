import Foundation
import Testing
@testable import Poopalz
import PoopalzCore

@MainActor @Suite struct LogSaveTimingTests {
    private func longestPause(_ work: @escaping @MainActor () async -> Void) async -> Duration {
        let clock = ContinuousClock()
        var finished = false
        var longest = Duration.zero
        let heartbeat = Task { @MainActor in
            var previous = clock.now
            while !finished {
                try? await Task.sleep(for: .milliseconds(1))
                let current = clock.now
                longest = max(longest, previous.duration(to: current))
                previous = current
            }
        }
        await Task.yield()
        await work()
        finished = true
        await heartbeat.value
        return longest
    }

    private func milliseconds(_ duration: Duration) -> Double {
        let parts = duration.components
        return Double(parts.seconds) * 1_000 + Double(parts.attoseconds) / 1_000_000_000_000_000
    }

    @Test func printsLongestMainThreadPauseFor1500Entries() async throws {
        let log = GutLog(entries: (0..<1_500).map {
            GutLogEntry(type: .goodOl, at: Date(timeIntervalSince1970: Double($0)))
        })
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let beforeFile = GutLogFile(url: folder.appendingPathComponent("before/log.json"))
        let afterFile = GutLogFile(url: folder.appendingPathComponent("after/log.json"))
        try beforeFile.save(log)
        try afterFile.save(log)

        let before = await longestPause {
            _ = try? beforeFile.add(log)
        }

        let saved = SavedLog(file: afterFile, log: log, piece: 32)
        let after = await longestPause {
            let extra = GutLogEntry(type: .pizza, at: Date())
            saved.change { $0.add(extra) }
            _ = await saved.saved()
        }

        let account = Account(id: "timing", name: "Test", handle: "timing", inviteCode: "timing")
        let backup = LogBackup(
            api: FakePoopalzService(account: account),
            keys: MemoryLogKeyStore(),
            defaults: UserDefaults(suiteName: "poopalz.timing.\(UUID().uuidString)")!
        )
        let backupPause = await longestPause {
            await backup.sync(accountID: account.id, log: { log }, adopt: { _ in })
        }

        print("1500-entry longest main-actor pause: GutLogFile.add before \(milliseconds(before)) ms; SavedLog after \(milliseconds(after)) ms; LogBackup \(milliseconds(backupPause)) ms")
    }
}
