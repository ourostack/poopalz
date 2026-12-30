import Foundation
import Testing
@testable import PoopalzCore

/// The same two cases in the shape of the code before the fix. Both should fail there.
@MainActor @Suite struct Probe487 {
    @MainActor final class Phone {
        var log = GutLog()
        let backup: LogBackup
        init(_ api: FakePoopalzService) { backup = LogBackup(api: api, keys: MemoryLogKeyStore(), defaults: UserDefaults(suiteName: "probe.\(UUID())")!) }
        func drop() { log.add(GutLogEntry(type: .perfect, at: Date())) }
        func sync() async { await backup.sync(accountID: "acct-1", log: { self.log }, adopt: { self.log = $0 }) }
    }
    let api = FakePoopalzService(account: Account(id: "acct-1", name: "Ari", handle: "ari_g", inviteCode: "x"))

    @Test func aBackupSavedWhileYouWereAskedIsKept() async throws {
        let (phone, other) = (Phone(api), Phone(api))
        other.drop(); await other.sync()
        phone.drop(); await phone.sync()
        #expect(phone.backup.status == .needsKey)
        // The question is open here, about the backup from before this one.
        other.drop(); await other.sync()
        let newer = try #require(await api.lockedLog)
        try? await phone.backup.turnOn(accountID: "acct-1", droppingBackup: true)
        #expect(await api.lockedLog == newer, "The newer backup was deleted")
    }

    @Test func theOtherPhoneStaysOn() async throws {
        let (phone, other) = (Phone(api), Phone(api))
        other.drop(); await other.sync()
        phone.drop(); await phone.sync()
        try await phone.backup.turnOn(accountID: "acct-1", droppingBackup: true)
        await other.sync()
        #expect(!other.backup.isOff(accountID: "acct-1"), "The other phone turned its backup off")
    }
}
