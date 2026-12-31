import CryptoKit
import Foundation
import Testing
@testable import PoopalzCore

/// The examples both apps must pass, from api/test/log-vectors.json.
private struct Vectors: Decodable {
    struct Seal: Decodable { var accountId, key, keyId, plaintext, blob: String }
    struct Merge: Decodable { var name: String; var phone, server, merged: GutLog }
    var seal: Seal
    var merges: [Merge]

    static let shared: Vectors = {
        let file = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../../../api/test/log-vectors.json")
        return try! JSONDecoder.poopalz.decode(Vectors.self, from: Data(contentsOf: file))
    }()
}

@MainActor @Suite struct LogBackupTests {
    let account = "acct-1"

    @Test func opensTheSharedExample() throws {
        let example = Vectors.shared.seal
        let key = SymmetricKey(data: try #require(Data(base64URL: example.key)))
        #expect(LogSeal.keyID(key) == example.keyId)
        let log = try LogSeal.open(example.blob, key: key, accountID: example.accountId)
        #expect(try log == JSONDecoder.poopalz.decode(GutLog.self, from: Data(example.plaintext.utf8)))
        #expect(try LogSeal.open(LogSeal.lock(log, key: key, accountID: "a"), key: key, accountID: "a") == log)
        #expect(throws: (any Error).self) { try LogSeal.open(example.blob, key: key, accountID: "someone-else") }
        #expect(throws: LogSeal.TooNew.self) { try LogSeal.open("Aw" + example.blob.dropFirst(2), key: key, accountID: example.accountId) }
    }

    /// The first app can't read a log with a brick in it, so that log says to update. Until there is one, both can read it.
    @Test func onlyALogWithANewerKindNeedsAnUpdate() throws {
        let key = SymmetricKey(size: .bits256)
        var log = GutLog(entries: PooType.allCases.filter { $0 != .brick && $0 != .splash }.map { GutLogEntry(type: $0, at: .now) })
        #expect(try Data(base64URL: LogSeal.lock(log, key: key, accountID: "a"))?.first == 1)
        for kind in [PooType.brick, .splash] {
            log = GutLog(entries: [GutLogEntry(type: kind, at: .now)])
            let blob = try LogSeal.lock(log, key: key, accountID: "a")
            #expect(Data(base64URL: blob)?.first == 2)
            #expect(try LogSeal.open(blob, key: key, accountID: "a") == log)
        }
    }

    @Test func aKindFromANewerAppIsKeptAsItWas() throws {
        let json = #"{"entries":[{"at":"2026-12-22T10:00:00.000Z","id":"00000000-0000-4000-8000-000000000002","notices":[],"type":"fromTheFuture"}]}"#
        let log = try JSONDecoder.poopalz.decode(GutLog.self, from: Data(json.utf8))
        #expect(log.entries[0].type == .goodOl)
        #expect(log.entries[0].form == nil, "it may not be a healthy one")
        #expect(LogExport.csv(log).contains(",Other,,,"))
        #expect(String(decoding: try JSONEncoder.poopalz.encode(log), as: UTF8.self).contains(#""type":"fromTheFuture""#))
    }

    @Test(arguments: Vectors.shared.merges.indices) func mergesLikeTheSharedExamples(_ index: Int) {
        let example = Vectors.shared.merges[index]
        #expect(GutLog.merging(phone: example.phone, server: example.server) == example.merged, "\(example.name)")
    }

    @Test func aTimeStaysTheSameEachTimeItsWrittenDown() {
        for ms in stride(from: 0, to: 1000, by: 7) {
            let text = String(format: "2026-12-22T14:05:09.%03dZ", ms)
            #expect(ISO8601Format.string(ISO8601Format.parse(text)!) == text)
        }
        let edited = Date().toTheMillisecond
        var log = GutLog(entries: [GutLogEntry(type: .perfect, at: edited)])
        log.edit(log.entries[0].id, now: edited) { $0.bristol = .four }
        log.edit(log.entries[0].id, now: edited) { $0.bristol = .five }
        #expect(log.entries[0].editedAt! > edited, "Two edits in one millisecond still have an order")
    }

    /// A phone: its own log and what it remembers, sharing the server and maybe the keychain.
    @MainActor final class Phone {
        var log = GutLog()
        var now = Date()
        private(set) var backup: LogBackup!
        private let start: (Phone) -> LogBackup
        init(_ api: FakePoopalzService, _ keys: any LogKeyStore) {
            let name = "poopalz.test.\(UUID())"
            start = { phone in LogBackup(api: api, keys: keys, defaults: UserDefaults(suiteName: name)!, now: { [unowned phone] in phone.now }) }
            relaunch()
        }
        func relaunch() { backup = start(self) }
        func drop(_ type: PooType = .perfect) { log.add(GutLogEntry(type: type, at: Date())) }
        func sync() async { await backup.sync(accountID: "acct-1", log: { self.log }, adopt: { self.log = $0 }) }
    }

    @Test func aNewPhoneGetsTheLogBack() async throws {
        let (api, keys) = (FakePoopalzService(account: Account(id: "acct-1", name: "Ari", handle: "ari_g", inviteCode: "x")), MemoryLogKeyStore())
        let old = Phone(api, keys)
        old.drop()
        old.drop(.spicy)
        old.log.edit(old.log.entries[0].id) { $0.notices = [.pain] }
        await old.sync()
        #expect(old.backup.status == .saved)
        #expect(await api.lockedLog?.blob.contains("spicy") == false)
        let new = Phone(api, keys)
        await new.sync()
        #expect(new.log == old.log)
        // Both keep going, and nothing is lost either way.
        old.drop()
        new.drop()
        await old.sync()
        await new.sync()
        await old.sync()
        #expect(old.log == new.log)
        #expect(old.log.count == 4)
        // Clearing it on one clears it on both.
        new.log.removeAll()
        await new.sync()
        await old.sync()
        #expect(old.log.count == 0)
    }

    @Test func aFailedSaveIsOnlyTroubleOnceItLasts() async {
        let api = FakePoopalzService(account: Account(id: "acct-1", name: "Ari", handle: "ari_g", inviteCode: "x"))
        let phone = Phone(api, MemoryLogKeyStore())
        await api.setOffline(true)
        await phone.sync()
        #expect(phone.backup.trouble(accountID: account) == nil, "No signal for a moment is nothing to say")
        phone.now += 90_000
        await phone.sync()
        #expect(phone.backup.trouble(accountID: account) == .notSaving)
        await api.setOffline(false)
        await phone.sync()
        #expect(phone.backup.trouble(accountID: account) == nil)
        await api.setOffline(true)
        await phone.sync()
        #expect(phone.backup.trouble(accountID: account) == nil, "It worked in between, so the day starts again")
    }

    @Test func withoutTheKeyTheBackupIsLeftAlone() async throws {
        let api = FakePoopalzService(account: Account(id: "acct-1", name: "Ari", handle: "ari_g", inviteCode: "x"))
        let old = Phone(api, MemoryLogKeyStore())
        old.drop()
        await old.sync()
        let saved = await api.lockedLog
        let new = Phone(api, MemoryLogKeyStore())
        new.drop()
        await new.sync()
        #expect(new.backup.status == .needsKey)
        #expect(await api.lockedLog == saved)
        #expect(try !new.backup.paste("not a key", accountID: account))
        #expect(try new.backup.paste(#require(old.backup.keyToCopy(accountID: account)), accountID: account))
        await new.sync()
        #expect(new.log.count == 2)
    }

    /// Pasting a key asks for a sync and reads the status when that returns, also when another sync is already going.
    @Test(arguments: [true, false]) func aKeyPastedDuringASyncIsJudgedWhenItsDone(_ right: Bool) async throws {
        let api = FakePoopalzService(account: Account(id: "acct-1", name: "Ari", handle: "ari_g", inviteCode: "x"))
        let old = Phone(api, MemoryLogKeyStore())
        old.drop()
        await old.sync()
        let new = Phone(api, MemoryLogKeyStore())
        await new.sync()
        #expect(new.backup.status == .needsKey)
        await api.holdBackups(true)
        let going = Task { await new.sync() }
        for _ in 0..<2000 where await api.heldBackupCount == 0 { try await Task.sleep(for: .milliseconds(1)) }
        #expect(await api.heldBackupCount == 1)
        let key = right ? try #require(old.backup.keyToCopy(accountID: account)) : String(repeating: "A", count: 43)
        #expect(try new.backup.paste(key, accountID: account))
        let pasted = Task {
            await new.sync()
            return new.backup.status
        }
        // Time for it to ask while the first one is still waiting on the server.
        try await Task.sleep(for: .milliseconds(50))
        await api.holdBackups(false)
        #expect(await pasted.value == (right ? .saved : .needsKey))
        await going.value
        #expect(new.log.count == (right ? 1 : 0))
    }

    @Test func startingOverMakesANewKey() async throws {
        let api = FakePoopalzService(account: Account(id: "acct-1", name: "Ari", handle: "ari_g", inviteCode: "x"))
        let old = Phone(api, MemoryLogKeyStore())
        old.drop()
        await old.sync()
        let lost = await api.lockedLog?.keyId
        let new = Phone(api, MemoryLogKeyStore())
        new.drop()
        await new.sync()
        try await new.backup.turnOn(accountID: account, droppingBackup: true)
        await new.sync()
        #expect(new.backup.status == .saved)
        #expect(await api.lockedLog?.keyId != lost)
    }

    /// A sync has asked for the backup, and its answer comes only after you've deleted that one.
    @Test func startingOverDuringASyncStillBacksUp() async throws {
        let api = FakePoopalzService(account: Account(id: "acct-1", name: "Ari", handle: "ari_g", inviteCode: "x"))
        let old = Phone(api, MemoryLogKeyStore())
        old.drop()
        await old.sync()
        let lost = await api.lockedLog?.keyId
        let new = Phone(api, MemoryLogKeyStore())
        new.drop()
        await api.holdBackups(true)
        let syncing = Task { await new.sync() }
        for _ in 0..<2000 where await api.heldBackupCount != 1 { try await Task.sleep(for: .milliseconds(1)) }
        #expect(await api.heldBackupCount == 1)
        await api.holdNoMoreBackups()
        try await new.backup.turnOn(accountID: account, droppingBackup: true)
        await new.sync()
        await api.letBackupsGo()
        await syncing.value
        #expect(new.backup.status == .saved)
        let saved = await api.lockedLog?.keyId
        #expect(saved != nil && saved != lost)
    }

    /// A phone that has backed up before, then another phone started a backup over with a key this one doesn't have.
    private func phoneWithoutTheKey(_ api: FakePoopalzService) async throws -> (phone: Phone, other: Phone, keyIDs: [String]) {
        let (phone, other) = (Phone(api, MemoryLogKeyStore()), Phone(api, MemoryLogKeyStore()))
        phone.drop()
        await phone.sync()
        let first = try #require(await api.lockedLog?.keyId)
        try await other.backup.turnOn(accountID: account, droppingBackup: true)
        await other.sync()
        await phone.sync()
        #expect(phone.backup.status == .needsKey)
        return (phone, other, [first, try #require(await api.lockedLog?.keyId)])
    }

    /// The old backup is deleted but the phone doesn't hear. That isn't another phone turning backup off.
    @Test(arguments: [FakePoopalzService.DeleteTrouble.replyLost, .signalGone])
    func losingTheReplyToStartingOverStillBacksUp(_ trouble: FakePoopalzService.DeleteTrouble) async throws {
        let api = FakePoopalzService(account: Account(id: "acct-1", name: "Ari", handle: "ari_g", inviteCode: "x"))
        let (phone, _, keyIDs) = try await phoneWithoutTheKey(api)
        await api.failNextDelete(trouble)
        if trouble == .replyLost {
            try await phone.backup.turnOn(accountID: account, droppingBackup: true)
        } else {
            await #expect(throws: PoopalzServiceError.self) { try await phone.backup.turnOn(accountID: account, droppingBackup: true) }
            await api.setOffline(false)
            phone.relaunch()
        }
        #expect(await api.lockedLog == nil)
        await phone.sync()
        #expect(phone.backup.status == .saved)
        let saved = try #require(await api.lockedLog?.keyId)
        #expect(!keyIDs.contains(saved), "Starting over makes a new key")
    }

    /// Starting over deleted nothing, so another phone turning backup off afterwards still counts.
    @Test(arguments: [FakePoopalzService.DeleteTrouble.refused, .neverArrives])
    func startingOverThatDeletedNothingStillHearsAnotherPhoneTurnBackupOff(_ trouble: FakePoopalzService.DeleteTrouble) async throws {
        let api = FakePoopalzService(account: Account(id: "acct-1", name: "Ari", handle: "ari_g", inviteCode: "x"))
        let (phone, other, _) = try await phoneWithoutTheKey(api)
        await api.failNextDelete(trouble)
        await #expect(throws: PoopalzServiceError.self) { try await phone.backup.turnOn(accountID: account, droppingBackup: true) }
        #expect(await api.lockedLog != nil)
        phone.relaunch()
        try await other.backup.turnOff(accountID: account)
        await phone.sync()
        #expect(phone.backup.status == .off)
        #expect(await api.lockedLog == nil)
        #expect(phone.log.count == 1)
    }

    @Test func turnedOffOnOnePhoneIsOffOnBoth() async throws {
        let (api, keys) = (FakePoopalzService(account: Account(id: "acct-1", name: "Ari", handle: "ari_g", inviteCode: "x")), MemoryLogKeyStore())
        let (one, two) = (Phone(api, keys), Phone(api, keys))
        one.drop()
        await one.sync()
        await two.sync()
        try await one.backup.turnOff(accountID: account)
        #expect(await api.lockedLog == nil)
        await two.sync()
        #expect(two.backup.status == .off)
        #expect(await api.lockedLog == nil)
        #expect(two.log.count == 1)
        try await two.backup.turnOn(accountID: account)
        await two.sync()
        #expect(two.backup.status == .saved)
    }

    @Test func aHeldAnswerIsLetGoByItself() async throws {
        let api = FakePoopalzService(account: Account(id: "acct-1", name: "Ari", handle: "ari_g", inviteCode: "x"))
        await api.holdBackups(true, limit: .milliseconds(50))
        #expect(try await api.backedUpLog() == nil)
    }

    /// The first save is still on its way when backup is turned off. It lands after there was nothing to delete.
    @Test func turningItOffDuringTheFirstSaveLeavesNoBackup() async throws {
        let api = FakePoopalzService(account: Account(id: "acct-1", name: "Ari", handle: "ari_g", inviteCode: "x"))
        let phone = Phone(api, MemoryLogKeyStore())
        phone.drop()
        func held(_ count: Int) async throws {
            for _ in 0..<2000 where await api.heldBackupCount != count { try await Task.sleep(for: .milliseconds(1)) }
            #expect(await api.heldBackupCount == count)
        }
        await api.holdBackups(true)
        let saving = Task { await phone.sync() }
        try await held(1)
        await api.letBackupsGo()
        try await held(1)
        await api.holdNoMoreBackups()
        try await phone.backup.turnOff(accountID: account)
        await api.letBackupsGo()
        await saving.value
        #expect(await api.lockedLog == nil)
        #expect(phone.backup.status == .off)
        #expect(phone.backup.isOff(accountID: account))
        #expect(phone.log.count == 1)
    }

    @Test func aBackupFromANewerAppIsNeverReplaced() async throws {
        let (api, keys) = (FakePoopalzService(account: Account(id: "acct-1", name: "Ari", handle: "ari_g", inviteCode: "x")), MemoryLogKeyStore())
        let phone = Phone(api, keys)
        phone.drop()
        await phone.sync()
        var newer = try #require(await api.lockedLog)
        newer.blob = "Aw" + newer.blob.dropFirst(2)
        await api.setLockedLog(newer)
        phone.drop()
        await phone.sync()
        #expect(phone.backup.status == .needsUpdate)
        #expect(await api.lockedLog == newer)
    }
}
