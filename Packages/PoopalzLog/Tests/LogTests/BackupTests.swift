import BackupRules
import Foundation
import Locks
import PoopalzRules
import Testing

/// A made-up server that keeps versions as ours does.
private final class Server {
    var log: Backup.Locked?
    /// A first version is the time in milliseconds.
    static let start: Int64 = 1_798_742_374_471
    var latest = start - 1

    func upload(_ blob: String, _ keyID: String, base: Int64, startOver: Bool) -> Backup.Answer {
        guard (log?.version ?? 0) == base, startOver || log == nil || log!.keyId == keyID else { return .changed }
        latest += 1
        log = Backup.Locked(version: latest, keyId: keyID, blob: blob)
        return .uploaded(version: latest)
    }

    func delete(_ version: Int64) -> Backup.Answer {
        guard log?.version == version else { return .changed }
        log = nil
        return .done
    }
}

/// A made-up phone, tablet or browser.
private final class Device {
    let server: Server
    var log: GutLog?
    var memory: Backup.Memory?
    var keys: [String: Data] = [:]
    var asked: [Backup.Ask] = []
    /// Answers instead of the device or the server, when it gives one.
    var instead: (Backup.Ask) -> Backup.Answer? = { _ in nil }
    /// Runs after each thing it did.
    var after: (Backup.Ask) -> Void = { _ in }

    init(_ server: Server, _ entries: [GutLogEntry] = []) { (self.server, log) = (server, GutLog(entries: entries)) }

    @discardableResult func run(_ job: Backup.Job, accountID: String = "acct-1") -> Backup.Ending {
        var backup = Backup(job, accountID: accountID), next = Backup.Next.ask(.recall)
        while true {
            switch next {
            case .finished(let ending): return ending
            case .ask(let ask):
                asked.append(ask)
                let answer = instead(ask) ?? self.answer(ask)
                after(ask)
                next = backup.hear(answer, log: log)
            }
        }
    }

    private func answer(_ ask: Backup.Ask) -> Backup.Answer {
        switch ask {
        case .recall: return .recalled(memory)
        case .remember(let memory): self.memory = memory
        case .readKey(let id): return .key(keys[id])
        case .writeKey(let id, let key): keys[id] = key
        case .random(let count): return .random(Data((0..<count).map { _ in UInt8.random(in: 0...255) }))
        case .fetch: return .fetched(server.log)
        case .upload(let blob, let keyID, let base, let startOver): return server.upload(blob, keyID, base: base, startOver: startOver)
        case .delete(let version): return server.delete(version)
        case .keep(let saved): self.log = self.log.map { GutLog.merging(phone: $0, server: saved) }
        }
        return .done
    }

    var uploaded: Bool { asked.contains { if case .upload = $0 { true } else { false } } }
}

private let (v1, v2, v3) = (Server.start, Server.start + 1, Server.start + 2)

private func poo(_ hour: Int, _ type: PooType = .perfect) -> GutLogEntry { GutLogEntry(type: type, at: Date(timeIntervalSince1970: 1_798_000_000 + Double(hour) * 3600)) }

private struct Merges: Decodable {
    struct Merge: Decodable { var name: String; var phone, server, merged: GutLog }
    var merges: [Merge]
    static let all = try! JSONDecoder.poopalz.decode(Merges.self, from: Examples.file).merges
}

@Suite struct BackupTests {
    private let server = Server()

    /// Each example, all the way: the backup is opened, merged, locked and saved, then opened by another device.
    @Test func bringsEveryExampleTogether() throws {
        #expect(!Merges.all.isEmpty)
        for example in Merges.all {
            let server = Server(), old = Device(server), new = Device(server)
            old.log = example.server
            old.run(.sync)
            (new.log, new.keys) = (example.phone, old.keys)
            #expect(new.run(.sync) == .saved(again: false), "\(example.name)")
            #expect(new.log == example.merged, "\(example.name)")
            old.run(.sync)
            #expect(old.log == example.merged, "\(example.name)")
            #if canImport(PoopalzCore)
            let saved = try #require(server.log), key = try #require(new.keys[saved.keyId])
            #expect(try TodaysApp.open(saved.blob, key: key, accountID: "acct-1") == example.merged, "\(example.name), in today's iPhone app")
            #endif
        }
    }

    @Test func timesReadAndWriteTheSameEverywhere() throws {
        for (text, same) in [("2026-12-22T08:00:00.120Z", "2026-12-22T08:00:00.120Z"), ("2026-12-22T08:00:00Z", "2026-12-22T08:00:00.000Z"),
                             ("2026-12-22T09:30:00.120+01:30", "2026-12-22T08:00:00.120Z"), ("1969-12-31T23:59:59.999Z", "1969-12-31T23:59:59.999Z")] {
            let date = try JSONDecoder.poopalz.decode([Date].self, from: Data("[\"\(text)\"]".utf8))
            #expect(String(decoding: try JSONEncoder.poopalz.encode(date), as: UTF8.self) == "[\"\(same)\"]")
        }
    }

    @Test func theFirstKeyIsKeptBeforeAnythingIsLocked() throws {
        let phone = Device(server, [poo(1)])
        #expect(phone.run(.sync) == .saved(again: false))
        let wrote = try #require(phone.asked.firstIndex { if case .writeKey = $0 { true } else { false } })
        let sent = try #require(phone.asked.firstIndex { if case .upload = $0 { true } else { false } })
        #expect(wrote < sent)

        let other = Device(Server(), [poo(1)])
        other.instead = { if case .writeKey = $0 { .failed("full") } else { nil } }
        #expect(other.run(.sync) == .failed("full"))
        #expect(!other.uploaded)
    }

    @Test func aFirstBackupThatFailedUsesItsKeyAgain() {
        let phone = Device(server, [poo(1)])
        phone.instead = { if case .upload = $0 { .failed("offline") } else { nil } }
        #expect(phone.run(.sync) == .failed("offline"))
        phone.instead = { _ in nil }
        #expect(phone.run(.sync) == .saved(again: false))
        #expect(phone.keys.count == 1)
    }

    @Test func aBackupItCantOpenIsNeverReplaced() throws {
        let phone = Device(server, [poo(1)])
        phone.run(.sync)
        let backup = try #require(server.log)

        let browser = Device(server, [poo(2)])
        #expect(browser.run(.sync) == .needsKey(version: v1))
        browser.instead = { if case .readKey = $0 { .failed("busy") } else { nil } }
        #expect(browser.run(.sync) == .failed("busy"), "It may have the key after all")
        browser.instead = { _ in nil }
        browser.keys = [backup.keyId: Data(repeating: 7, count: 32)]
        #expect(browser.run(.sync) == .failed("The backup didn't open."))
        browser.keys = phone.keys
        #expect(browser.run(.sync, accountID: "acct-2") == .failed("The backup didn't open."), "Somebody else's")
        server.log?.blob = "Aw" + backup.blob.dropFirst(2)
        #expect(browser.run(.sync) == .needsUpdate)
        browser.instead = { if case .fetch = $0 { .failed("offline") } else { nil } }
        #expect(browser.run(.sync) == .failed("offline"))
        browser.instead = { if case .recall = $0 { .failed("busy") } else { nil } }
        #expect(browser.run(.sync) == .failed("busy"))

        #expect(!browser.uploaded)
        #expect(browser.log?.count == 1)
        server.log = backup
        #expect(phone.run(.sync) == .saved(again: false))
    }

    @Test func whatYouLogDuringASaveIsKeptAndSavedNext() {
        let phone = Device(server, [poo(1)])
        phone.after = { if case .upload = $0 { phone.log?.add(poo(3)) } }
        #expect(phone.run(.sync) == .saved(again: true))
        #expect(phone.log?.count == 2)
        phone.after = { _ in }
        #expect(phone.run(.sync) == .saved(again: false))
        let other = Device(server)
        other.keys = phone.keys
        other.run(.sync)
        #expect(other.log == phone.log)
    }

    /// Saving takes a moment on Android and the web, so a drop can come in between.
    @Test func whatYouLogWhileItsKeptIsSavedNext() {
        let phone = Device(server, [poo(1)])
        phone.after = { if case .keep = $0 { phone.log?.add(poo(3)) } }
        #expect(phone.run(.sync) == .saved(again: true))
        #expect(phone.log?.count == 2)
    }

    @Test func twoDevicesSavingAtOnceKeepBoth() {
        let one = Device(server, [poo(1)])
        one.run(.sync)
        let two = Device(server, [poo(2)])
        two.keys = one.keys
        one.log?.add(poo(3))
        var isFirst = true
        two.after = { ask in
            guard ask == .fetch, isFirst else { return }
            isFirst = false
            one.run(.sync)
        }
        #expect(two.run(.sync) == .saved(again: false))
        #expect(two.log?.count == 3)

        two.log?.add(poo(4))
        two.instead = { if case .upload = $0 { .changed } else { nil } }
        #expect(two.run(.sync) == .failed("Your other phone keeps saving. We'll try again soon."))
    }

    @Test func turningItOffReachesEveryDevice() {
        let one = Device(server, [poo(1)])
        one.run(.sync)
        let two = Device(server)
        two.keys = one.keys
        two.run(.sync)
        let locked = Device(server)
        locked.run(.sync)

        #expect(one.run(.turnOff) == .off)
        #expect(server.log == nil)
        #expect(one.log?.count == 1)
        for device in [one, two, locked] {
            #expect(device.run(.sync) == .off)
            #expect(device.run(.startOver(losing: v1)) == .stopped)
        }
        #expect(server.log == nil)

        #expect(two.run(.turnOn) == .ready)
        #expect(two.run(.sync) == .saved(again: false))
        #expect(one.run(.sync) == .off)
    }

    @Test func turningItOffThatFailsIsntOff() {
        let phone = Device(server, [poo(1)])
        phone.run(.sync)
        phone.instead = { if case .delete = $0 { .failed("offline") } else { nil } }
        #expect(phone.run(.turnOff) == .failed("offline"))
        #expect(phone.memory?.off == false)
        #expect(server.log != nil)
    }

    @Test func stoppingWhoseAnswersGotLostStaysOff() {
        let phone = Device(server, [poo(1)])
        phone.instead = { ask in
            guard case .upload(let blob, let keyID, let base, let startOver) = ask else { return nil }
            _ = server.upload(blob, keyID, base: base, startOver: startOver)
            return .failed("timed-out")
        }
        phone.run(.sync)
        phone.instead = { ask in
            guard case .delete(let version) = ask else { return nil }
            _ = server.delete(version)
            return .failed("timed-out")
        }
        #expect(phone.run(.turnOff) == .failed("timed-out"))
        phone.instead = { _ in nil }
        #expect(phone.run(.sync) == .off)
        #expect(server.log == nil)
    }

    @Test func anotherDevicesFirstBackupThatWasStoppedStaysOff() {
        let one = Device(server, [poo(1)]), two = Device(server, [poo(2)])
        var fetches = 0
        two.instead = { ask in
            guard ask == .fetch else { return nil }
            fetches += 1
            return fetches == 1 ? nil : .failed("offline")
        }
        two.after = { if $0 == .fetch, fetches == 1 { one.run(.sync) } }
        #expect(two.run(.sync) == .failed("offline"))
        one.run(.turnOff)
        two.instead = { _ in nil }
        two.after = { _ in }
        #expect(two.run(.sync) == .off)
        #expect(server.log == nil)
    }

    @Test func startingOverOnlyLosesTheBackupYouSaidYesTo() throws {
        let old = Device(server, [poo(1)])
        old.run(.sync)
        let new = Device(server, [poo(2)])
        #expect(new.run(.sync) == .needsKey(version: v1))
        old.log?.add(poo(3))
        old.run(.sync)
        #expect(new.run(.startOver(losing: v1)) == .newer(version: v2))
        #expect(!new.uploaded)
        #expect(new.run(.startOver(losing: v2)) == .saved(again: false))
        #expect(new.log?.count == 1)
        #expect(server.log?.version == v3)
        #expect(new.run(.sync) == .saved(again: false))
        #expect(old.run(.sync) == .needsKey(version: v3), "Its own log stays where it is")
        #expect(old.log?.count == 2)
    }

    @Test func startingOverWithTheKeyLosesNothing() {
        let old = Device(server, [poo(1)])
        old.run(.sync)
        let new = Device(server, [poo(2)])
        new.keys = old.keys
        #expect(new.run(.startOver(losing: v1)) == .ready)
        #expect(new.run(.sync) == .saved(again: false))
        #expect(new.log?.count == 2)
    }

    @Test func startingOverSurvivesALostAnswer() {
        let old = Device(server, [poo(1)])
        old.run(.sync)
        let new = Device(server, [poo(2)]), server = server
        new.instead = { ask in
            guard case .upload(let blob, let keyID, let base, let startOver) = ask else { return nil }
            _ = server.upload(blob, keyID, base: base, startOver: startOver)
            return .failed("timed-out")
        }
        #expect(new.run(.startOver(losing: v1)) == .ready)
        new.instead = { _ in nil }
        #expect(new.run(.sync) == .saved(again: false))

        let third = Device(server, [poo(4)])
        third.instead = { if case .upload = $0 { .failed("offline") } else { nil } }
        #expect(third.run(.startOver(losing: v2)) == .failed("offline"))
        #expect(server.log?.version == v2)
    }

    /// Older iPhone apps deleted the backup first, and wrote that down.
    @Test func aPhoneUpdatedWhileStartingOverGoesOn() {
        let phone = Device(server, [poo(1)])
        phone.memory = Backup.Memory(version: v1)
        phone.memory?.deleting = v1
        #expect(phone.run(.sync) == .saved(again: false), "It was gone because this phone deleted it")

        let other = Device(server, [poo(2)])
        other.memory = Backup.Memory(version: v1)
        other.memory?.deleting = v1
        #expect(other.run(.sync) == .needsKey(version: v1))
        phone.run(.turnOff)
        #expect(other.run(.sync) == .off, "Gone later means somebody stopped it")

        let stopping = Device(server, [poo(3)])
        stopping.run(.turnOn)
        #expect(stopping.run(.sync) == .saved(again: false))
        let saved = stopping.memory?.version
        stopping.memory?.deleting = saved
        stopping.instead = { ask in
            guard case .delete(let version) = ask else { return nil }
            _ = self.server.delete(version)
            return .failed("timed-out")
        }
        #expect(stopping.run(.turnOff) == .failed("timed-out"))
        stopping.instead = { _ in nil }
        #expect(stopping.run(.sync) == .off, "A Stop whose answer got lost is still a Stop")
    }

    @Test func aBackupSavedWhileStartingOverIsKept() {
        let old = Device(server, [poo(1)])
        old.run(.sync)
        let new = Device(server, [poo(2)])
        new.after = { ask in
            guard case .writeKey = ask else { return }
            old.log?.add(poo(3))
            old.run(.sync)
        }
        #expect(new.run(.startOver(losing: v1)) == .newer(version: v2))
        #expect(old.run(.sync) == .saved(again: false))
    }

    @Test func signingOutStopsIt() {
        let phone = Device(server, [poo(1)])
        phone.after = { if $0 == .fetch { phone.log = nil } }
        #expect(phone.run(.sync) == .signedOut)
        #expect(!phone.uploaded)
    }

    @Test func whatLandedAsTheySignedOutIsRemembered() {
        let one = Device(server, [poo(1)])
        one.after = { if case .upload = $0 { one.log = nil } }
        #expect(one.run(.sync) == .signedOut)
        #expect(one.memory?.version == v1)
        let two = Device(server)
        two.run(.turnOff)
        one.after = { _ in }
        one.log = GutLog(entries: [poo(1)])
        #expect(one.run(.sync) == .off, "It was stopped, so it doesn't come back")

        let first = Device(server, [poo(2)]), late = Device(server, [poo(3)])
        late.after = { ask in
            if ask == .fetch { first.run(.sync) }
            if case .upload = ask { late.log = nil }
        }
        #expect(late.run(.sync) == .signedOut)
        first.run(.turnOff)
        late.after = { _ in }
        late.log = GutLog(entries: [poo(3)])
        #expect(late.run(.sync) == .off)
    }

    @Test func stoppingGoesOnAfterSigningOut() {
        let phone = Device(server, [poo(1)])
        phone.run(.sync)
        phone.after = { if $0 == .fetch { phone.log = nil } }
        #expect(phone.run(.turnOff) == .off)
        #expect(server.log == nil)
        #expect(phone.memory?.off == true)
    }
}
