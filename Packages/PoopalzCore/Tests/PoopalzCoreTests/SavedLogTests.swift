import Foundation
import Testing
@testable import PoopalzCore

@MainActor @Suite struct SavedLogTests {
    private let file = GutLogFile(url: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathComponent("log.json"))

    private func entry(_ n: Int) -> GutLogEntry { GutLogEntry(type: .perfect, at: Date(timeIntervalSince1970: Double(n))) }

    private func ids(_ log: GutLog) -> Set<UUID> { Set(log.entries.map(\.id)) }

    /// The disk, which can fail, or hold a write until it's told to go on.
    private actor Disk {
        private(set) var reads = 0, writes = 0
        private var failing = (writes: false, deletes: false), holding = false
        private var held: CheckedContinuation<Void, Never>?

        func fail(writes: Bool = false, deletes: Bool = false) { failing = (writes, deletes) }
        func holdNextWrite() { holding = true }
        func letGo() { held?.resume(); held = nil }
        func hasOne() async { while held == nil { await Task.yield() } }

        func read() { reads += 1 }
        func write() async throws {
            writes += 1
            if holding {
                holding = false
                await withCheckedContinuation { held = $0 }
            }
            if failing.writes { throw CocoaError(.fileWriteOutOfSpace) }
        }
        func delete() throws { if failing.deletes { throw CocoaError(.fileWriteNoPermission) } }
    }

    private func io(_ disk: Disk) -> SavedLog.IO {
        let real = SavedLog.IO(file)
        var io = real
        io.read = { await disk.read(); return try await real.read() }
        io.write = { try await disk.write(); try await real.write($0) }
        io.delete = { try await disk.delete(); try await real.delete() }
        return io
    }

    /// Saves a log of five and one more, and does `then` at one step of it after another, on a new file each time.
    private func atEveryStep(_ then: @escaping (SavedLog) -> Void, check: (SavedLog, GutLogFile, _ old: GutLog, _ added: GutLogEntry) async throws -> Void) async throws {
        let old = GutLog(entries: (0..<5).map(entry)), added = entry(20)
        var step = 0
        while true {
            let file = GutLogFile(url: file.url.deletingLastPathComponent().appendingPathComponent("\(step).json"))
            try file.save(old)
            var (seen, one) = (0, SavedLog?.none)
            let saved = SavedLog(file, piece: 1, io: .init(file), onStep: { _ in
                if seen == step { then(one!) }
                seen += 1
            })
            one = saved
            saved.change { $0.add(added) }
            #expect(await saved.saved())
            #expect(!saved.busy)
            // What's done can change how many steps are left, so only a save that never got this far is past the end.
            guard seen > step else { break }
            try await check(saved, file, old, added)
            step += 1
        }
        #expect(step > 10)
    }

    @Test func aChangeAtAnyPointOfASaveIsKept() async throws {
        let late = entry(30)
        try await atEveryStep { $0.change { $0.add(late) } } check: { saved, file, old, added in
            #expect(ids(saved.log) == ids(old).union([added.id, late.id]))
            let kept = try file.load()
            #expect(kept == saved.log)
        }
    }

    @Test func aLogErasedAtAnyPointOfASaveIsGone() async throws {
        try await atEveryStep { $0.erase() } check: { saved, file, _, _ in
            #expect(saved.log == GutLog())
            #expect(!file.exists)
        }
    }

    @Test func aChangeRightAfterAnEraseStartsANewLog() async throws {
        let new = entry(30)
        try await atEveryStep { $0.erase(); $0.change { $0.add(new) } } check: { saved, file, _, _ in
            #expect(ids(saved.log) == [new.id])
            let kept = try file.load()
            #expect(kept == saved.log)
        }
    }

    @Test func aFailedWriteKeepsTheLogAndTheNextSavePutsItRight() async throws {
        let disk = Disk(), one = entry(1), two = entry(2)
        let saved = SavedLog(file, piece: 2, io: io(disk))
        await disk.fail(writes: true)
        saved.change { $0.add(one) }
        #expect(!saved.failed, "Saving isn't failing")
        #expect(await !saved.saved())
        #expect(saved.failed)
        #expect(ids(saved.log) == [one.id])
        await disk.fail()
        saved.change { $0.add(two) }
        #expect(saved.failed, "Not until it has worked")
        #expect(await saved.saved())
        #expect(!saved.failed)
        #expect(ids(try file.load()) == [one.id, two.id])
    }

    @Test func aFailedWriteIsPutRightByTryingAgain() async throws {
        let disk = Disk(), one = entry(1)
        let saved = SavedLog(file, piece: 2, io: io(disk))
        await disk.fail(writes: true)
        saved.change { $0.add(one) }
        #expect(await !saved.saved())
        await disk.fail()
        saved.retry()
        #expect(await saved.saved())
        #expect(ids(try file.load()) == [one.id])
    }

    @Test func anEraseDuringAWriteLeavesNoFile() async throws {
        let disk = Disk(), one = entry(1)
        let saved = SavedLog(file, piece: 1, io: io(disk))
        await disk.holdNextWrite()
        saved.change { $0.add(one) }
        await disk.hasOne()
        saved.erase()
        #expect(saved.log == GutLog(), "Gone from sight at once")
        saved.erase()
        await disk.letGo()
        #expect(await saved.saved())
        #expect(saved.log == GutLog())
        #expect(!file.exists)
    }

    @Test func aLogThatCannotBeDeletedNeverComesBack() async throws {
        try file.save(GutLog(entries: [entry(1)]))
        let disk = Disk(), new = entry(2)
        let saved = SavedLog(file, piece: 1, io: io(disk))
        await disk.fail(deletes: true)
        var filesWhenErased: [Bool] = []
        saved.erase { filesWhenErased.append(self.file.exists) }
        #expect(await !saved.saved())
        #expect(saved.failed && saved.erasing && filesWhenErased.isEmpty)
        saved.change { $0.add(new) }
        #expect(await !saved.saved())
        #expect(ids(saved.log) == [new.id])
        #expect(await disk.writes == 0)
        await disk.fail()
        saved.retry()
        #expect(await saved.saved())
        #expect(ids(saved.log) == [new.id])
        #expect(ids(try file.load()) == [new.id])
        #expect(filesWhenErased == [false], "Told once, before the new log was written")
    }

    @Test func tenChangesInOneTurnReadAndWriteAtMostTwice() async throws {
        let disk = Disk()
        let saved = SavedLog(file, piece: 1, io: io(disk))
        for n in 0..<10 {
            let one = entry(n)
            saved.change { $0.add(one) }
        }
        #expect(await saved.saved())
        #expect(await disk.reads <= 2)
        #expect(await disk.writes <= 2)
        #expect(try file.load().count == 10)
    }

    @Test func aDamagedFileIsSetAside() async throws {
        let (folder, broken, one) = (file.url.deletingLastPathComponent(), Data("damaged".utf8), entry(1))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try broken.write(to: file.url)
        let saved = SavedLog(file)
        #expect(saved.unread)
        saved.change { $0.add(one) }
        #expect(await saved.saved())
        #expect(!saved.unread)
        #expect(ids(try file.load()) == [one.id])
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        #expect(files.contains { (try? Data(contentsOf: $0)) == broken })
    }

    /// As before the phone's first unlock.
    @Test func aFileThatCannotBeReadYetIsAddedToLater() async throws {
        let old = entry(1), new = entry(2)
        try file.save(GutLog(entries: [old]))
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: file.url.path)
        let saved = SavedLog(file)
        #expect(saved.unread)
        saved.change { $0.add(new) }
        #expect(await !saved.saved())
        #expect(saved.unread)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.url.path)
        saved.retry()
        #expect(await saved.saved())
        #expect(!saved.unread)
        #expect(ids(saved.log) == [old.id, new.id])
        #expect(try file.load() == saved.log)
    }

    /// Whoever listens can hold on to something for as long as there's saving to do.
    @Test func aSaveIsHeardOfFromItsStartToItsEnd() async {
        var heard: [Bool] = []
        let saved = SavedLog(file, changed: { heard.append($0.busy) })
        let one = entry(1)
        saved.change { $0.add(one) }
        #expect(heard == [true])
        #expect(await saved.saved())
        #expect(heard.last == false)
        #expect(!heard.dropLast().contains(false))
    }

    /// Takes a turn whenever it can, and notes the longest this thread worked in between, in milliseconds of its own time.
    @MainActor private final class Turns {
        private(set) var longest = 0.0, started = false
        var going = true
        private var worked: UInt64 { clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) }

        func take() async {
            var last = worked
            started = true
            while going {
                await Task.yield()
                let now = worked
                (longest, last) = (max(longest, Double(now - last) / 1_000_000), now)
            }
        }
    }

    /// The longest a tap would wait while a log of 3,000 is added to, edited and deleted from.
    private func longestHold(_ open: (GutLogFile) -> SavedLog) async throws -> Double {
        let old = (0..<3_000).map(entry), new = entry(7_000), (edited, removed) = (old[1_000].id, old[2_000].id)
        try file.save(GutLog(entries: old))
        let (saved, turns) = (open(file), Turns())
        let taking = Task { await turns.take() }
        while !turns.started { await Task.yield() }
        let changes: [(inout GutLog) -> Void] = [{ $0.add(new) }, { $0.edit(edited) { $0.ateNote = "corn" } }, { $0.remove(removed) }]
        for change in changes {
            saved.change(change)
            #expect(await saved.saved())
        }
        turns.going = false
        await taking.value
        #expect(ids(try file.load()) == Set(old.map(\.id)).union([new.id]).subtracting([removed]))
        return turns.longest
    }

    /// Twice the longest log we promise this for. Other tests can work on this thread between two turns, so the middle try counts.
    @Test func aLongSaveNeverHoldsUpATap() async throws {
        let frame = 16.0
        var tries: [Double] = []
        for _ in 0..<5 { tries.append(try await longestHold { SavedLog($0) }) }
        tries.sort()
        let whole = try await longestHold { SavedLog($0, piece: .max / 3, io: .init($0)) }
        print("Longest hold to save 3,000 entries: \(tries) ms in pieces, \(whole) ms whole")
        #expect(tries[2] < frame, "A tap can miss a frame")
        #expect(whole > frame, "This would not notice a save done whole")
    }

    /// The time above leaves out waiting for a slow disk. Only opening a log reads its file on the main thread.
    @Test func aSaveStartsItsFileWorkOffTheMainThread() async throws {
        actor Seen {
            private(set) var work: [String: Bool] = [:]
            func note(_ name: String, onMain: Bool) { work[name] = onMain || work[name] == true }
        }
        let (seen, folder, one) = (Seen(), file.url.deletingLastPathComponent(), entry(1))
        let real = SavedLog.IO(file)
        var io = real
        io.read = { await seen.note("read", onMain: pthread_main_np() != 0); return try await real.read() }
        io.write = { await seen.note("write", onMain: pthread_main_np() != 0); try await real.write($0) }
        io.setAside = { await seen.note("set aside", onMain: pthread_main_np() != 0); try await real.setAside() }
        io.delete = { await seen.note("delete", onMain: pthread_main_np() != 0); try await real.delete() }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("damaged".utf8).write(to: file.url)
        let saved = SavedLog(file, piece: 1, io: io)
        saved.change { $0.add(one) }
        #expect(await saved.saved())
        saved.erase()
        #expect(await saved.saved())
        #expect(await seen.work == ["read": false, "write": false, "set aside": false, "delete": false])
    }
}
