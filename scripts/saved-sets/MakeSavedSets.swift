import Foundation
import PoopalzCore
import Security
import Testing
import UIKit
@testable import Poopalz

/// Saves what a released app keeps on a phone, on made-up people, for `pages/saved`. `.github/workflows/saved-sets.yml`
/// puts this file into that release's own tests, so its own code does the saving.
@MainActor @Suite(.serialized) struct MakeSavedSets {
    /// When every set was saved. Whoever opens one says it's still then, or its unsent drops are too old to go.
    static let made = Date(timeIntervalSince1970: 1_798_718_400)
    static let robin = Account(id: "robin-made-up", name: "Robin", handle: "robin_rolls", inviteCode: "robin123", signIns: ["apple"])
    static let sam = Account(id: "sam-made-up", name: "Sam", handle: "sam_sits", inviteCode: "sam12345", signIns: ["apple"])

    /// What has to be there when a set is opened, as the released app had it in memory.
    struct There: Encodable {
        /// Who's signed in, if anybody.
        var account: String?
        /// Each person's log entries, by id.
        var logs: [String: [UUID]] = [:]
        var unsent: [String: [String]] = [:]
        var pictures: [UUID] = []
    }

    private let suite = "poopalz.made-up.\(UUID().uuidString)"
    private let defaults: UserDefaults
    private let folder: URL
    private let out: URL
    private var log: GutLogFile { GutLogFile(url: folder.appendingPathComponent("gut-log.json")) }

    init() throws {
        defaults = try #require(UserDefaults(suiteName: suite))
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite, isDirectory: true)
        out = URL(fileURLWithPath: try #require(ProcessInfo.processInfo.environment["SAVED_SETS"]), isDirectory: true)
        Self.emptyKeychain()
    }

    private func open(_ fake: FakePoopalzService) -> AppModel {
        AppModel(api: fake, tokens: KeychainTokenStore(), logFile: log, defaults: defaults, logKeys: KeychainLogKeyStore(), now: { Self.made })
    }

    private func signIn(_ account: Account, _ model: AppModel, _ fake: FakePoopalzService) async throws {
        await fake.setAccount(account)
        try await model.signIn(.apple(identityToken: "made-up", nonce: "made-up", code: nil))
        // The stand-in server gives no token, so this one is saved as the app saves a real one.
        KeychainTokenStore().setToken("made-up-token-\(account.id)")
        model.finishOnboarding()
        await model.syncBowl()
        try #require(model.account?.id == account.id)
    }

    private func backedUp(_ model: AppModel) async throws {
        for _ in 0..<500 where model.backup.status != .saved {
            await model.syncLog()
            try await Task.sleep(for: .milliseconds(20))
        }
        try #require(model.backup.status == .saved)
    }

    private func unsent(_ id: String) -> [String] { OutboxFile(url: folder.appendingPathComponent("outbox.json")).shelf(for: id).load().items.map(\.id) }

    // MARK: The sets

    /// Three years, with every kind, every detail and a few deleted. Backed up, shown to pals, and with a picture.
    @Test func longLog() async throws {
        var long = GutLog()
        let (start, step) = (Date(timeIntervalSince1970: 1_704_096_000.123), 13 * 3600.0 + 7)
        for index in 0..<2000 {
            let at = start + Double(index) * step
            let entry = GutLogEntry(type: PooType.allCases[index % PooType.allCases.count], at: at)
            long.add(entry)
            if index % 3 == 0 {
                long.edit(entry.id, now: at + 60) {
                    $0.bristol = BristolType.allCases[index % BristolType.allCases.count]
                    $0.notices = [GutNotice.allCases[index % GutNotice.allCases.count], GutNotice.allCases[index / 3 % GutNotice.allCases.count]]
                    $0.ate = Set([Food.allCases[index % Food.allCases.count], Food.allCases[index / 5 % Food.allCases.count]].map(\.rawValue))
                    if index % 9 == 0 { $0.ateNote = "Grandma’s “five-bean” chilli 🌶️, crème brûlée\nand \(index) olives" }
                }
            }
            if index % 7 == 0 { long.setSpot([51.51, -0.13], on: entry.id) }
            if index % 11 == 0 { long.move(entry.id, to: at + 90, now: at + 120) }
            if index % 13 == 0 { long.setDropID("made-up-drop-\(index)", on: entry.id) }
        }
        for index in [100, 700, 1300] { long.remove(long.entries[index].id, now: Self.made - 3600) }
        try log.save(long)

        let fake = FakePoopalzService(seed: .crowd(now: Self.made))
        await fake.setBowl(["pal-felix", "pal-maya"])
        let model = open(fake)
        try await signIn(Self.robin, model, fake)
        await model.refreshPals()
        let last = await model.drop(.goodOl, to: .all, says: Says(words: "All of that, and now this")).entry
        model.addDetails(to: last, bristol: .four, notices: [.rushed])
        model.show(last, to: ["pal-felix"])
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let picture = UIGraphicsImageRenderer(size: CGSize(width: 64, height: 48), format: format).image { UIColor.brown.setFill(); $0.fill(CGRect(x: 0, y: 0, width: 64, height: 48)) }
        try await model.keepPicture(picture, for: last)
        await model.syncBowl()
        try await backedUp(model)
        try #require(model.log.count == 1998)
        try await keep("long-log", There(account: Self.robin.id, logs: [Self.robin.id: model.log.entries.map(\.id)], pictures: [last]), fake)
    }

    /// The app closed while the log was being written over, and hasn't been opened since.
    @Test func damagedLog() async throws {
        let fake = FakePoopalzService(seed: .crowd(now: Self.made)), model = open(fake)
        try await signIn(Self.robin, model, fake)
        for type in [PooType.goodOl, .coffee, .giant] { _ = await model.drop(type, to: .all) }
        let whole = try Data(contentsOf: log.url)
        try whole.prefix(whole.count / 2).write(to: log.url)
        try await keep("damaged-log", There(account: Self.robin.id, logs: [Self.robin.id: []]), fake)
    }

    /// The same, but opened since, so the damaged one has been moved aside and a new log begun.
    @Test func damagedLogMovedAside() async throws {
        let fake = FakePoopalzService(seed: .crowd(now: Self.made)), before = open(fake)
        try await signIn(Self.robin, before, fake)
        before.logPrivately(.goodOl)
        await before.signOut()
        try Data("{\"entries\": [{\"bro".utf8).write(to: log.url)
        let model = open(fake)
        try await signIn(Self.robin, model, fake)
        model.logPrivately(.pizza)
        try #require(try FileManager.default.contentsOfDirectory(atPath: folder.path).contains { $0.contains(".damaged-") })
        try await keep("damaged-log-moved-aside", There(account: Self.robin.id, logs: [Self.robin.id: model.log.entries.map(\.id)]), fake)
    }

    /// No signal: one for everybody, one for a single pal in their own words, one from yesterday, one to delete and one to move.
    @Test func unsentDrops() async throws {
        let fake = FakePoopalzService(seed: .crowd(now: Self.made)), model = open(fake)
        try await signIn(Self.robin, model, fake)
        let toDelete = await model.drop(.goodOl, to: .all), toMove = await model.drop(.brick, to: .all)
        try #require(toDelete.dropID != nil && toMove.dropID != nil)
        await fake.setOffline(true)
        _ = await model.drop(.coffee, to: .all)
        _ = await model.drop(.explosive, to: .pals(["pal-felix"]), says: Says(words: "Felix, you’ll never guess 💥"))
        model.addEarlier(.gassy, at: Self.made - 86_400, showing: .all)
        model.deletePoo(toDelete.entry)
        model.changeTime(of: toMove.entry, to: Self.made - 7200)
        try await Task.sleep(for: .seconds(1))
        let waiting = unsent(Self.robin.id)
        try #require(waiting.count == 3)
        try await keep("unsent-drops", There(account: Self.robin.id, logs: [Self.robin.id: model.log.entries.map(\.id)], unsent: [Self.robin.id: waiting]), fake)
    }

    @Test func backupOff() async throws {
        let fake = FakePoopalzService(seed: .crowd(now: Self.made)), model = open(fake)
        try await signIn(Self.robin, model, fake)
        for type in [PooType.goodOl, .stanky] { _ = await model.drop(type, to: .all) }
        try await backedUp(model)
        try await model.turnOffBackup()
        try #require(model.backup.isOff(accountID: Self.robin.id))
        try await keep("backup-off", There(account: Self.robin.id, logs: [Self.robin.id: model.log.entries.map(\.id)]), fake)
    }

    /// Robin was here first. Now Sam is, with one that hasn't gone. Then Sam signs out, and somebody logs one.
    @Test func twoAccounts() async throws {
        let fake = FakePoopalzService(seed: .crowd(now: Self.made)), model = open(fake)
        try await signIn(Self.robin, model, fake)
        for type in [PooType.goodOl, .beer, .perfect] { _ = await model.drop(type, to: .all) }
        await fake.setOffline(true)
        _ = await model.drop(.spicy, to: .all)
        var there = There(account: Self.sam.id, logs: [Self.robin.id: model.log.entries.map(\.id)])
        await model.signOut()
        await fake.setOffline(false)
        try await signIn(Self.sam, model, fake)
        _ = await model.drop(.baby, to: .all)
        try await backedUp(model)
        await fake.setOffline(true)
        _ = await model.drop(.watery, to: .all)
        there.logs[Self.sam.id] = model.log.entries.map(\.id)
        for id in [Self.robin.id, Self.sam.id] { there.unsent[id] = unsent(id) }
        try #require(there.logs.mapValues(\.count) == [Self.robin.id: 4, Self.sam.id: 2] && there.unsent.values.allSatisfy { $0.count == 1 })
        try await keep("two-accounts", there, fake)

        await model.signOut()
        there.account = nil
        // Sam's log is still the one on screen, so it goes there.
        model.logPrivately(.giant)
        there.logs[Self.sam.id] = model.log.entries.map(\.id)
        for id in [Self.robin.id, Self.sam.id] { there.unsent[id] = unsent(id) }
        try await keep("signed-out", there, fake)
    }

    // MARK: Saving one

    private func keep(_ name: String, _ there: There, _ fake: FakePoopalzService) async throws {
        let files = FileManager.default, set = out.appendingPathComponent(name, isDirectory: true)
        try files.createDirectory(at: set, withIntermediateDirectories: true)
        try files.copyItem(at: folder, to: set.appendingPathComponent("files"))
        defaults.synchronize()
        let settings = try #require(defaults.persistentDomain(forName: suite))
        try PropertyListSerialization.data(fromPropertyList: settings, format: .xml, options: 0).write(to: set.appendingPathComponent("settings.plist"))
        let json = JSONEncoder()
        json.outputFormatting = [.prettyPrinted, .sortedKeys]
        try json.encode(try Self.keychain()).write(to: set.appendingPathComponent("keychain.json"))
        try json.encode(there).write(to: set.appendingPathComponent("there.json"))
        // What our server holds for them, so a log key can be tried on the backup it locked.
        var backups: [String: LockedLog] = [:]
        for id in there.logs.keys { backups[id] = await fake.lockedLog(of: id) }
        try json.encode(backups).write(to: set.appendingPathComponent("backups.json"))
    }

    struct Item: Encodable { var service, account, data: String; var synced: Bool; var kept: String }

    private static let services = ["com.poopalz.app", "com.poopalz.app.log-key"]

    /// Read straight from the Keychain, so the names are the ones the released app used.
    private static func keychain() throws -> [Item] {
        try services.flatMap { service -> [Item] in
            var found: CFTypeRef?
            let status = SecItemCopyMatching([kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrSynchronizable: kSecAttrSynchronizableAny, kSecMatchLimit: kSecMatchLimitAll,
                                              kSecReturnAttributes: true, kSecReturnData: true] as CFDictionary, &found)
            if status == errSecItemNotFound { return [] }
            try #require(status == errSecSuccess, "The Keychain answered \(status)")
            return try #require(found as? [[CFString: Any]]).map {
                Item(service: service, account: $0[kSecAttrAccount] as? String ?? "", data: ($0[kSecValueData] as? Data ?? Data()).base64EncodedString(),
                     synced: ($0[kSecAttrSynchronizable] as? NSNumber)?.boolValue == true, kept: $0[kSecAttrAccessible] as? String ?? "")
            }.sorted { $0.account < $1.account }
        }
    }

    private static func emptyKeychain() {
        for service in services { SecItemDelete([kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrSynchronizable: kSecAttrSynchronizableAny] as CFDictionary) }
    }
}
