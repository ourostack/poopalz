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
        #expect(throws: LogSeal.TooNew.self) { try LogSeal.open("Ag" + example.blob.dropFirst(2), key: key, accountID: example.accountId) }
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
        init(_ api: FakePoopalzService, _ keys: any LogKeyStore) {
            let name = "poopalz.test.\(UUID())"
            backup = LogBackup(api: api, keys: keys, defaults: UserDefaults(suiteName: name)!, now: { [unowned self] in now })
        }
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
        newer.blob = "Ag" + newer.blob.dropFirst(2)
        await api.setLockedLog(newer)
        phone.drop()
        await phone.sync()
        #expect(phone.backup.status == .needsUpdate)
        #expect(await api.lockedLog == newer)
    }
}
