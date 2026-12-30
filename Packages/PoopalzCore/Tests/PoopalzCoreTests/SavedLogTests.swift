import Foundation
import Testing
@testable import PoopalzCore

@MainActor @Suite struct SavedLogTests {
    private func file() -> GutLogFile {
        GutLogFile(url: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathComponent("log.json"))
    }

    private func entry(_ n: Int) -> GutLogEntry {
        GutLogEntry(type: .perfect, at: Date(timeIntervalSince1970: Double(n)))
    }

    @Test func changesAtEverySaveStepAreKept() async throws {
        let original = GutLog(entries: (0..<5).map(entry))
        var steps = 0
        let first = file()
        try first.save(original)
        let count = SavedLog(file: first, log: GutLog(), piece: 1, io: .init(first), onStep: { _ in steps += 1 })
        let initialCount = entry(20)
        count.change { $0.add(initialCount) }
        #expect(await count.saved())

        for step in 0..<steps {
            let disk = file()
            try disk.save(original)
            let extra = entry(30)
            var seen = 0
            var saved: SavedLog!
            saved = SavedLog(file: disk, log: GutLog(), piece: 1, io: .init(disk), onStep: { _ in
                if seen == step { saved.change { $0.add(extra) } }
                seen += 1
            })
            let initial = entry(20)
            saved.change { $0.add(initial) }
            #expect(await saved.saved())
            #expect(saved.log == (try disk.load()))
            #expect(Set(saved.log.entries.map(\.id)).isSuperset(of: [initial.id, extra.id]))
            #expect(Set(saved.log.entries.map(\.id)).isSuperset(of: original.entries.map(\.id)))
        }
    }

    actor Writes {
        var count = 0
        var reads = 0
        var fail = false
        var hold = false
        var started = false
        var waiting: CheckedContinuation<Void, Never>?
        var release: CheckedContinuation<Void, Never>?

        func read() { reads += 1 }
        func write() async throws {
            count += 1
            if fail { fail = false; throw CocoaError(.fileWriteUnknown) }
            if hold {
                hold = false
                started = true
                let waiting = waiting
                self.waiting = nil
                waiting?.resume()
                await withCheckedContinuation { release = $0 }
            }
        }
        func failNext() { fail = true }
        func holdNext() { hold = true }
        func waitForWrite() async {
            if !started { await withCheckedContinuation { waiting = $0 } }
        }
        func resume() { release?.resume(); release = nil }
        func counts() -> (Int, Int) { (reads, count) }
    }

    @Test func failedWriteKeepsTheLogAndTheNextSaveRepairsIt() async throws {
        let disk = file()
        let writes = Writes()
        var io = SavedLog.IO(disk)
        let write = io.write
        io.write = { bytes in try await writes.write(); try await write(bytes) }
        await writes.failNext()
        let saved = SavedLog(file: disk, log: GutLog(), piece: 2, io: io)
        let one = entry(1), two = entry(2)
        saved.change { $0.add(one) }
        #expect(!(await saved.saved()))
        #expect(saved.failed)
        #expect(saved.log.entries.map(\.id) == [one.id])
        saved.change { $0.add(two) }
        #expect(saved.failed)
        #expect(await saved.saved())
        #expect(!saved.failed)
        #expect(try disk.load() == saved.log)
    }

    @Test func eraseWaitsForAWriteAlreadyHandedOut() async throws {
        let disk = file()
        let writes = Writes()
        var io = SavedLog.IO(disk)
        let write = io.write
        io.write = { bytes in try await writes.write(); try await write(bytes) }
        let saved = SavedLog(file: disk, log: GutLog(), piece: 1, io: io)
        await writes.holdNext()
        let one = entry(1)
        saved.change { $0.add(one) }
        await writes.waitForWrite()
        let erased = Task { try await saved.erase() }
        while !saved.erasing { await Task.yield() }
        do {
            try await saved.erase()
            Issue.record("A second erase must not report success while the first is in progress")
        } catch SavedLog.EraseError.alreadyErasing {
        }
        await writes.resume()
        try await erased.value
        #expect(!disk.exists)
        #expect(saved.log.entries.isEmpty)
    }

    @Test func aChangeDuringEraseStartsANewLog() async throws {
        let disk = file()
        let writes = Writes()
        var io = SavedLog.IO(disk)
        let write = io.write
        io.write = { bytes in try await writes.write(); try await write(bytes) }
        let saved = SavedLog(file: disk, log: GutLog(), piece: 1, io: io)
        await writes.holdNext()
        let old = entry(1), new = entry(2)
        saved.change { $0.add(old) }
        await writes.waitForWrite()
        let erased = Task { try await saved.erase() }
        while !saved.erasing { await Task.yield() }
        saved.change { $0.add(new) }
        await writes.resume()
        try await erased.value
        #expect(await saved.saved())
        #expect(saved.log.entries.map(\.id) == [new.id])
        #expect(try disk.load() == saved.log)
    }

    @Test func failedEraseKeepsTheLog() async throws {
        let disk = file()
        var io = SavedLog.IO(disk)
        io.delete = { throw CocoaError(.fileWriteUnknown) }
        let saved = SavedLog(file: disk, log: GutLog(), piece: 1, io: io)
        let one = entry(1)
        saved.change { $0.add(one) }
        #expect(await saved.saved())
        do {
            try await saved.erase()
            Issue.record("The delete should have failed")
        } catch {}
        #expect(await saved.saved())
        #expect(saved.log.entries.map(\.id) == [one.id])
        #expect(try disk.load() == saved.log)
    }

    @Test func damagedFileIsSetAside() async throws {
        let disk = file()
        try FileManager.default.createDirectory(at: disk.url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("damaged".utf8).write(to: disk.url)
        let saved = SavedLog(file: disk, piece: 1)
        let one = entry(1)
        saved.change { $0.add(one) }
        #expect(await saved.saved())
        #expect(try disk.load() == saved.log)
        let names = try FileManager.default.contentsOfDirectory(atPath: disk.url.deletingLastPathComponent().path)
        #expect(names.contains { $0.hasPrefix("log.json.damaged-") })
    }

    @Test func tenChangesInOneTurnShareAWrite() async throws {
        let disk = file()
        let writes = Writes()
        var io = SavedLog.IO(disk)
        let (read, write) = (io.read, io.write)
        io.read = { await writes.read(); return try await read() }
        io.write = { bytes in try await writes.write(); try await write(bytes) }
        let saved = SavedLog(file: disk, log: GutLog(), piece: 1, io: io)
        for n in 0..<10 {
            let one = entry(n)
            saved.change { $0.add(one) }
        }
        #expect(await saved.saved())
        let (reads, count) = await writes.counts()
        #expect(reads <= 2)
        #expect(count <= 2)
        #expect(try disk.load() == saved.log)
        #expect(saved.log.entries.count == 10)
    }
}
