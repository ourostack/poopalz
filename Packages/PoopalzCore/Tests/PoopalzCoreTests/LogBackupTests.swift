import CryptoKit
import Foundation
import Testing
@testable import PoopalzCore

/// The examples both apps must pass, from api/test/log-vectors.json.
struct Vectors: Decodable {
    struct Seal: Decodable { var accountId, key, keyId, plaintext, blob: String }
    struct Merge: Decodable { var name: String; var phone, server, merged: GutLog }
    struct Bowl: Decodable { var key, from, to, drop, plaintext: String }
    /// The same log and details, locked by the shared code on each platform.
    struct Locked: Decodable { var by, log, bowl: String }
    var seal: Seal
    var bowl: Bowl
    var locked: [Locked]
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

    @Test(arguments: Vectors.shared.locked.indices) func opensWhatEachPlatformLocked(_ index: Int) throws {
        let (made, example) = (Vectors.shared.locked[index], Vectors.shared.seal)
        let key = SymmetricKey(data: try #require(Data(base64URL: example.key)))
        #expect(try LogSeal.open(made.log, key: key, accountID: example.accountId) == LogSeal.open(example.blob, key: key, accountID: example.accountId), "\(made.by)")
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
        func startOver(losing version: Int) async throws { try await backup.startOver(accountID: "acct-1", losing: version) { self.log } }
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
        try await new.startOver(losing: #require(new.backup.lockedOut))
        await new.sync()
        #expect(new.backup.status == .saved)
        #expect(new.backup.lockedOut == nil)
        #expect(await api.lockedLog?.keyId != lost)
    }

    /// A sync has asked for the backup, and its answer comes only after you've replaced that one.
    @Test func startingOverDuringASyncStillBacksUp() async throws {
        let api = FakePoopalzService(account: Account(id: "acct-1", name: "Ari", handle: "ari_g", inviteCode: "x"))
        let old = Phone(api, MemoryLogKeyStore())
        old.drop()
        await old.sync()
        let lost = try #require(await api.lockedLog)
        let new = Phone(api, MemoryLogKeyStore())
        new.drop()
        await api.holdBackups(true)
        let syncing = Task { await new.sync() }
        for _ in 0..<2000 where await api.heldBackupCount != 1 { try await Task.sleep(for: .milliseconds(1)) }
        #expect(await api.heldBackupCount == 1)
        await api.holdNoMoreBackups()
        try await new.startOver(losing: lost.version)
        // It waits for the sync that's held, so waiting for it here would hold both.
        let again = Task { await new.sync() }
        await Task.yield()
        await api.letBackupsGo()
        await syncing.value
        await again.value
        #expect(new.backup.status == .saved)
        let saved = await api.lockedLog?.keyId
        #expect(saved != nil && saved != lost.keyId)
    }

    /// A phone that has backed up before, then another phone started a backup over with a key this one doesn't have.
    private func phoneWithoutTheKey(_ api: FakePoopalzService) async throws -> (phone: Phone, other: Phone, keyIDs: [String]) {
        let (phone, other) = (Phone(api, MemoryLogKeyStore()), Phone(api, MemoryLogKeyStore()))
        phone.drop()
        await phone.sync()
        let first = try #require(await api.lockedLog?.keyId)
        await other.sync()
        try await other.startOver(losing: #require(other.backup.lockedOut))
        await other.sync()
        await phone.sync()
        #expect(phone.backup.status == .needsKey)
        return (phone, other, [first, try #require(await api.lockedLog?.keyId)])
    }

    /// The backup is replaced but the phone doesn't hear.
    @Test(arguments: [FakePoopalzService.StartOverTrouble.replyLost, .signalGone])
    func losingTheReplyToStartingOverStillBacksUp(_ trouble: FakePoopalzService.StartOverTrouble) async throws {
        let api = FakePoopalzService(account: Account(id: "acct-1", name: "Ari", handle: "ari_g", inviteCode: "x"))
        let (phone, _, keyIDs) = try await phoneWithoutTheKey(api)
        let old = try #require(phone.backup.lockedOut)
        await api.failNextStartOver(trouble)
        if trouble == .replyLost {
            try await phone.startOver(losing: old)
        } else {
            await #expect(throws: PoopalzServiceError.unreachable) { try await phone.startOver(losing: old) }
            await api.setOffline(false)
            phone.relaunch()
        }
        await phone.sync()
        #expect(phone.backup.status == .saved)
        #expect(phone.backup.keyToCopy(accountID: account) != nil)
        let saved = try #require(await api.lockedLog?.keyId)
        #expect(!keyIDs.contains(saved), "Starting over makes a new key")
    }

    /// Starting over changed nothing, so another phone turning backup off afterwards still counts.
    @Test func startingOverThatNeverArrivesStillHearsAnotherPhoneTurnBackupOff() async throws {
        let api = FakePoopalzService(account: Account(id: "acct-1", name: "Ari", handle: "ari_g", inviteCode: "x"))
        let (phone, other, _) = try await phoneWithoutTheKey(api)
        let old = await api.lockedLog
        await api.failNextStartOver(.neverArrives)
        await #expect(throws: PoopalzServiceError.unreachable) { try await phone.startOver(losing: #require(phone.backup.lockedOut)) }
        #expect(await api.lockedLog == old)
        phone.relaunch()
        try await other.backup.turnOff(accountID: account)
        await phone.sync()
        #expect(phone.backup.status == .off)
        #expect(await api.lockedLog == nil)
        #expect(phone.log.count == 1)
    }

    /// Your other phone saves while this one asks if you're sure. You agreed to lose the backup from before that (#487).
    @Test(arguments: [true, false]) func aBackupSavedWhileYouWereAskedIsKept(_ startedOver: Bool) async throws {
        let api = FakePoopalzService(account: Account(id: "acct-1", name: "Ari", handle: "ari_g", inviteCode: "x"))
        let (phone, other, _) = try await phoneWithoutTheKey(api)
        let asked = try #require(phone.backup.lockedOut)
        if startedOver {
            let third = Phone(api, MemoryLogKeyStore())
            third.drop(.spicy)
            await third.sync()
            try await third.startOver(losing: #require(third.backup.lockedOut))
        } else {
            other.drop(.spicy)
            await other.sync()
        }
        let newer = try #require(await api.lockedLog)
        #expect(newer.version > asked)
        await #expect(throws: LogBackup.NewerBackup.self) { try await phone.startOver(losing: asked) }
        #expect(await api.lockedLog == newer)
        #expect(phone.backup.status == .needsKey)
        // Asked again, you're asked about the newer one.
        #expect(phone.backup.lockedOut == newer.version)
        try await phone.startOver(losing: newer.version)
        await phone.sync()
        #expect(phone.backup.status == .saved)
        #expect(await api.lockedLog?.keyId != newer.keyId)
    }

    /// Starting over isn't turning backup off, so your other phone asks for the new key and then has both logs (#487).
    @Test func startingOverLeavesBackupOnOnYourOtherPhone() async throws {
        let api = FakePoopalzService(account: Account(id: "acct-1", name: "Ari", handle: "ari_g", inviteCode: "x"))
        let (phone, other) = (Phone(api, MemoryLogKeyStore()), Phone(api, MemoryLogKeyStore()))
        other.drop(.spicy)
        await other.sync()
        #expect(other.backup.status == .saved)
        phone.drop()
        await phone.sync()
        try await phone.startOver(losing: #require(phone.backup.lockedOut))
        // Before the phone that started over has synced.
        await other.sync()
        #expect(other.backup.status == .needsKey)
        #expect(!other.backup.isOff(accountID: account))
        #expect(try other.backup.paste(#require(phone.backup.keyToCopy(accountID: account)), accountID: account))
        await other.sync()
        await phone.sync()
        #expect(other.backup.status == .saved)
        #expect(other.log.count == 2)
        #expect(phone.log == other.log)
    }

    /// A phone that can't open the backup. `savedBefore` says whether it has ever backed up itself.
    private func phoneLockedOut(_ api: FakePoopalzService, savedBefore: Bool) async throws -> (phone: Phone, other: Phone) {
        if savedBefore {
            let made = try await phoneWithoutTheKey(api)
            return (made.phone, made.other)
        }
        let (phone, other) = (Phone(api, MemoryLogKeyStore()), Phone(api, MemoryLogKeyStore()))
        other.drop(.spicy)
        await other.sync()
        phone.drop()
        await phone.sync()
        #expect(phone.backup.status == .needsKey)
        return (phone, other)
    }

    private func expectOffUntilTurnedOn(_ phone: Phone, _ api: FakePoopalzService) async {
        await phone.sync()
        #expect(phone.backup.status == .off)
        #expect(phone.backup.isOff(accountID: account))
        #expect(await api.lockedLog == nil, "A backup somebody stopped came back")
        phone.backup.turnOn(accountID: account)
        await phone.sync()
        #expect(phone.backup.status == .saved)
    }

    private func held(_ count: Int, _ api: FakePoopalzService) async throws {
        for _ in 0..<2000 where await api.heldBackupCount != count { try await Task.sleep(for: .milliseconds(1)) }
        #expect(await api.heldBackupCount == count)
    }

    private func heldLanded(_ api: FakePoopalzService) async throws {
        for _ in 0..<2000 where await !api.isHoldingLanded { try await Task.sleep(for: .milliseconds(1)) }
        #expect(await api.isHoldingLanded)
    }

    /// Your other phone stops the backup while this one asks if you're sure (#487).
    @Test(arguments: [true, false], [true, false])
    func aBackupStoppedWhileYouWereAskedStaysOff(_ savedBefore: Bool, _ syncsFirst: Bool) async throws {
        let api = FakePoopalzService(account: Account(id: "acct-1", name: "Ari", handle: "ari_g", inviteCode: "x"))
        let (phone, other) = try await phoneLockedOut(api, savedBefore: savedBefore)
        let asked = try #require(phone.backup.lockedOut)
        try await other.backup.turnOff(accountID: account)
        if syncsFirst { await phone.sync() }
        await #expect(throws: LogBackup.Stopped.self) { try await phone.startOver(losing: asked) }
        await expectOffUntilTurnedOn(phone, api)
    }

    /// Starting over didn't get through, or its answer didn't. Then your other phone stops the backup.
    @Test(arguments: [true, false], [FakePoopalzService.StartOverTrouble.neverArrives, .signalGone])
    func aBackupStoppedAfterStartingOverFailedStaysOff(_ savedBefore: Bool, _ trouble: FakePoopalzService.StartOverTrouble) async throws {
        let api = FakePoopalzService(account: Account(id: "acct-1", name: "Ari", handle: "ari_g", inviteCode: "x"))
        let (phone, other) = try await phoneLockedOut(api, savedBefore: savedBefore)
        await api.failNextStartOver(trouble)
        await #expect(throws: PoopalzServiceError.unreachable) { try await phone.startOver(losing: #require(phone.backup.lockedOut)) }
        await api.setOffline(false)
        phone.relaunch()
        try await other.backup.turnOff(accountID: account)
        await expectOffUntilTurnedOn(phone, api)
    }

    @Test func aBackupStoppedBeforeThisPhoneHadItsKeyStaysOff() async throws {
        let api = FakePoopalzService(account: Account(id: "acct-1", name: "Ari", handle: "ari_g", inviteCode: "x"))
        let (phone, other) = try await phoneLockedOut(api, savedBefore: false)
        try await other.backup.turnOff(accountID: account)
        await expectOffUntilTurnedOn(phone, api)
    }

    /// You cancel while starting over is on its way to the server, and stop backing up instead.
    @Test(arguments: [true, false]) func stoppingWhileStartingOverIsOnItsWayWins(_ turnsOnAgain: Bool) async throws {
        let api = FakePoopalzService(account: Account(id: "acct-1", name: "Ari", handle: "ari_g", inviteCode: "x"))
        let (phone, _) = try await phoneLockedOut(api, savedBefore: false)
        let asked = try #require(phone.backup.lockedOut)
        await api.holdBackups(true)
        let startingOver = Task { try await phone.startOver(losing: asked) }
        try await held(1, api)
        await api.letBackupsGo()
        try await held(1, api)
        await api.holdNoMoreBackups()
        try await phone.backup.turnOff(accountID: account)
        if turnsOnAgain { phone.backup.turnOn(accountID: account) }
        await api.letBackupsGo()
        if turnsOnAgain {
            try await startingOver.value
            await phone.sync()
            #expect(phone.backup.status == .saved)
        } else {
            await #expect(throws: LogBackup.Stopped.self) { try await startingOver.value }
            await expectOffUntilTurnedOn(phone, api)
        }
    }

    /// A sync asked before you stopped the backup, and hears only after you've turned it on again.
    @Test func turningItOnAgainDuringASyncKeepsItOn() async throws {
        let api = FakePoopalzService(account: Account(id: "acct-1", name: "Ari", handle: "ari_g", inviteCode: "x"))
        let (phone, _) = try await phoneLockedOut(api, savedBefore: false)
        await api.holdBackups(true)
        let syncing = Task { await phone.sync() }
        try await held(1, api)
        await api.holdNoMoreBackups()
        try await phone.backup.turnOff(accountID: account)
        phone.backup.turnOn(accountID: account)
        await api.letBackupsGo()
        await syncing.value
        await phone.sync()
        #expect(phone.backup.status == .saved)
    }

    /// As above, but only the save's answer is late: it landed, and stopping deleted it.
    @Test func turningItOnAgainWhileASavesAnswerIsLateKeepsItOn() async throws {
        let api = FakePoopalzService(account: Account(id: "acct-1", name: "Ari", handle: "ari_g", inviteCode: "x"))
        let phone = Phone(api, MemoryLogKeyStore())
        phone.drop()
        await api.holdNext(.save)
        let saving = Task { await phone.sync() }
        try await heldLanded(api)
        try await phone.backup.turnOff(accountID: account)
        phone.backup.turnOn(accountID: account)
        await api.holdBackups(true)
        let syncing = Task { await phone.sync() }
        try await held(1, api)
        await api.letLandedGo()
        await saving.value
        await api.holdBackups(false)
        await syncing.value
        #expect(phone.backup.status == .saved)
        #expect(!phone.backup.isOff(accountID: account))
        try await expectAnotherPhoneGets(1, from: phone, api)
    }

    /// You stop the backup and hear nothing, so you cancel and stop it again, then turn it on. Then the first answer comes.
    @Test(arguments: [true, false], [true, false]) func anEarlierStopsLateAnswerKeepsItOn(_ deleted: Bool, _ stopsAgain: Bool) async throws {
        let api = FakePoopalzService(account: Account(id: "acct-1", name: "Ari", handle: "ari_g", inviteCode: "x"))
        let phone = Phone(api, MemoryLogKeyStore())
        phone.drop()
        await phone.sync()
        if deleted { await api.holdNext(.delete) } else { await api.holdBackups(true) }
        let stopping = Task { try await phone.backup.turnOff(accountID: account) }
        if deleted { try await heldLanded(api) } else { try await held(1, api) }
        await api.holdNoMoreBackups()
        // Without a second stop, a sync finds the backup gone: deleted by the first one, or by your other phone.
        if !stopsAgain, !deleted { try await Phone(api, MemoryLogKeyStore()).backup.turnOff(accountID: account) }
        if stopsAgain { try await phone.backup.turnOff(accountID: account) } else { await phone.sync() }
        #expect(phone.backup.status == .off)
        phone.backup.turnOn(accountID: account)
        await phone.sync()
        if deleted { await api.letLandedGo() } else { await api.letBackupsGo() }
        try await stopping.value
        #expect(!phone.backup.isOff(accountID: account))
        await phone.sync()
        #expect(phone.backup.status == .saved)
        try await expectAnotherPhoneGets(1, from: phone, api)
    }

    enum AfterTheLastStop: CaseIterable { case nothing, onAgain, otherPhoneSaves }

    /// The first save is still on its way while you stop, turn on and stop again. It lands after all of it.
    @Test(arguments: AfterTheLastStop.allCases, [true, false])
    func aSaveThatOutlastsTwoStopsLeavesNoBackup(_ then: AfterTheLastStop, _ syncsBetween: Bool) async throws {
        let api = FakePoopalzService(account: Account(id: "acct-1", name: "Ari", handle: "ari_g", inviteCode: "x"))
        let phone = Phone(api, MemoryLogKeyStore())
        phone.drop()
        await api.holdBackups(true)
        let saving = Task { await phone.sync() }
        try await held(1, api)
        await api.letBackupsGo()
        try await held(1, api)
        await api.holdNoMoreBackups()
        try await phone.backup.turnOff(accountID: account)
        phone.backup.turnOn(accountID: account)
        if syncsBetween { await phone.sync() }
        try await phone.backup.turnOff(accountID: account)
        let other = Phone(api, MemoryLogKeyStore())
        if then == .onAgain { phone.backup.turnOn(accountID: account) }
        if then == .otherPhoneSaves {
            other.drop()
            await other.sync()
        }
        let before = await api.lockedLog
        await api.letBackupsGo()
        await saving.value
        if then == .onAgain {
            await phone.sync()
            #expect(phone.backup.status == .saved)
            #expect(!phone.backup.isOff(accountID: account))
            return try await expectAnotherPhoneGets(1, from: phone, api)
        }
        #expect(phone.backup.status == .off)
        #expect(phone.backup.isOff(accountID: account))
        #expect(await api.lockedLog == before)
        #expect((before != nil) == (then == .otherPhoneSaves))
    }

    /// Starting over is still reading the backup when you cancel, stop, and turn backup on again. Or your other phone did the stopping.
    @Test(arguments: [true, false]) func turningItOnAgainBeforeStartingOverHearsKeepsItOn(_ otherStopped: Bool) async throws {
        let api = FakePoopalzService(account: Account(id: "acct-1", name: "Ari", handle: "ari_g", inviteCode: "x"))
        let (phone, other) = try await phoneLockedOut(api, savedBefore: false)
        let asked = try #require(phone.backup.lockedOut)
        if otherStopped { try await other.backup.turnOff(accountID: account) }
        await api.holdBackups(true)
        let startingOver = Task { try await phone.startOver(losing: asked) }
        try await held(1, api)
        await api.holdNoMoreBackups()
        if !otherStopped { try await phone.backup.turnOff(accountID: account) }
        phone.backup.turnOn(accountID: account)
        if otherStopped { await phone.sync() }
        await api.letBackupsGo()
        try await startingOver.value
        await phone.sync()
        #expect(phone.backup.status == .saved)
        #expect(!phone.backup.isOff(accountID: account))
        try await expectAnotherPhoneGets(1, from: phone, api)
    }

    /// This phone opened the backup, or found a newer app's, but has never saved. Then your other phone stops it.
    @Test(arguments: [true, false]) func aBackupStoppedAfterThisPhoneOnlyReadItStaysOff(_ fromANewerApp: Bool) async throws {
        let (api, keys) = (FakePoopalzService(account: Account(id: "acct-1", name: "Ari", handle: "ari_g", inviteCode: "x")), MemoryLogKeyStore())
        let (old, new) = (Phone(api, keys), Phone(api, keys))
        old.drop()
        await old.sync()
        new.drop(.spicy)
        if fromANewerApp {
            let saved = try #require(await api.lockedLog)
            await api.setLockedLog(LockedLog(version: saved.version, keyId: saved.keyId, blob: "_w"))
            await new.sync()
            #expect(new.backup.status == .needsUpdate)
        } else {
            await api.holdBackups(true)
            let syncing = Task { await new.sync() }
            try await held(1, api)
            await api.setOffline(true)
            await api.holdBackups(false)
            await syncing.value
            #expect(new.backup.status != .saved)
            await api.setOffline(false)
        }
        new.relaunch()
        try await old.backup.turnOff(accountID: account)
        await expectOffUntilTurnedOn(new, api)
    }

    /// The phone gave up on the first try, looked, and found the old backup. Then the try landed.
    @Test(arguments: [true, false]) func aStartOverThatLandsLateCanStillBeOpened(_ triesAgain: Bool) async throws {
        let api = FakePoopalzService(account: Account(id: "acct-1", name: "Ari", handle: "ari_g", inviteCode: "x"))
        let (phone, _) = try await phoneLockedOut(api, savedBefore: false)
        let asked = try #require(phone.backup.lockedOut)
        await api.failNextStartOver(.landsLate)
        await #expect(throws: PoopalzServiceError.unreachable) { try await phone.startOver(losing: asked) }
        await api.landLateStartOver()
        if triesAgain { try await phone.startOver(losing: asked) }
        await phone.sync()
        #expect(phone.backup.status == .saved)
        try await expectAnotherPhoneGets(1, from: phone, api)
    }

    /// iCloud Keychain brings the key after this phone said it couldn't open the backup (#487).
    @Test(arguments: [true, false]) func aBackupWhoseKeyHasArrivedIsOpenedNotReplaced(_ syncsFirst: Bool) async throws {
        let api = FakePoopalzService(account: Account(id: "acct-1", name: "Ari", handle: "ari_g", inviteCode: "x"))
        let (old, new) = (Phone(api, MemoryLogKeyStore()), Phone(api, MemoryLogKeyStore()))
        old.drop()
        old.drop(.spicy)
        await old.sync()
        new.drop()
        await new.sync()
        let asked = try #require(new.backup.lockedOut)
        #expect(try new.backup.paste(#require(old.backup.keyToCopy(accountID: account)), accountID: account))
        if syncsFirst { await new.sync() }
        try await new.startOver(losing: asked)
        await new.sync()
        #expect(new.backup.status == .saved)
        #expect(new.log.count == 3)
        await old.sync()
        #expect(old.backup.status == .saved, "The old phone was locked out")
        #expect(old.log.count == 3)
    }

    @Test func aWrongKeyDoesntStopYouStartingOver() async throws {
        let api = FakePoopalzService(account: Account(id: "acct-1", name: "Ari", handle: "ari_g", inviteCode: "x"))
        let (phone, _) = try await phoneLockedOut(api, savedBefore: false)
        let lost = await api.lockedLog?.keyId
        #expect(try phone.backup.paste(String(repeating: "A", count: 43), accountID: account))
        try await phone.startOver(losing: #require(phone.backup.lockedOut))
        await phone.sync()
        #expect(phone.backup.status == .saved)
        #expect(await api.lockedLog?.keyId != lost)
    }

    /// The first try landed and the answer got lost, so the backup there is this phone's own.
    @Test(arguments: [true, false]) func startingOverAgainFindsWhatTheFirstTrySaved(_ relaunches: Bool) async throws {
        let api = FakePoopalzService(account: Account(id: "acct-1", name: "Ari", handle: "ari_g", inviteCode: "x"))
        let (phone, _) = try await phoneLockedOut(api, savedBefore: false)
        let asked = try #require(phone.backup.lockedOut)
        await api.failNextStartOver(.signalGone)
        await #expect(throws: PoopalzServiceError.unreachable) { try await phone.startOver(losing: asked) }
        await api.setOffline(false)
        if relaunches { phone.relaunch() }
        phone.drop()
        try await phone.startOver(losing: asked)
        await phone.sync()
        #expect(phone.backup.status == .saved)
        try await expectAnotherPhoneGets(2, from: phone, api)
    }

    /// You cancel a slow try and confirm again, and both reach the server.
    @Test func startingOverTwiceAtOnceIsStartingOverOnce() async throws {
        let api = FakePoopalzService(account: Account(id: "acct-1", name: "Ari", handle: "ari_g", inviteCode: "x"))
        let (phone, _) = try await phoneLockedOut(api, savedBefore: false)
        let asked = try #require(phone.backup.lockedOut)
        await api.holdBackups(true)
        let tries = [Task { try await phone.startOver(losing: asked) }, Task { try await phone.startOver(losing: asked) }]
        try await held(2, api)
        await api.letBackupsGo()
        try await held(2, api)
        await api.holdBackups(false)
        for one in tries { try await one.value }
        await phone.sync()
        #expect(phone.backup.status == .saved)
        try await expectAnotherPhoneGets(1, from: phone, api)
    }

    private func expectAnotherPhoneGets(_ count: Int, from phone: Phone, _ api: FakePoopalzService) async throws {
        let next = Phone(api, MemoryLogKeyStore())
        #expect(try next.backup.paste(#require(phone.backup.keyToCopy(accountID: account)), accountID: account))
        await next.sync()
        #expect(next.backup.status == .saved)
        #expect(next.log.count == count)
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
        two.backup.turnOn(accountID: account)
        await two.sync()
        #expect(two.backup.status == .saved)
    }

    /// This phone has never synced, so the Stop is the first it hears of the backup.
    @Test func aStopWhoseAnswerGotLostStaysOff() async throws {
        let (api, keys) = (FakePoopalzService(account: Account(id: "acct-1", name: "Ari", handle: "ari_g", inviteCode: "x")), MemoryLogKeyStore())
        let (one, two) = (Phone(api, keys), Phone(api, keys))
        one.drop()
        await one.sync()
        two.drop()
        await api.loseNextDeletesAnswer()
        await #expect(throws: (any Error).self) { try await two.backup.turnOff(accountID: account) }
        #expect(await api.lockedLog == nil)
        await two.sync()
        #expect(two.backup.status == .off)
        #expect(await api.lockedLog == nil)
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
