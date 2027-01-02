import Foundation
import Testing
@testable import Poopalz
import PoopalzCore

/// Opens what a released app kept on a phone, from `pages/saved`, and finds everything still there. `pages/on-the-phone.md`
/// says what each thing is. Made-up people only.
@MainActor struct SavedSetsTests {
    nonisolated static let sets: [String] = {
        let files = FileManager.default
        let builds = (try? files.contentsOfDirectory(atPath: saved.path)) ?? []
        return builds.flatMap { build in ((try? files.contentsOfDirectory(atPath: saved.appendingPathComponent(build).path)) ?? []).map { "\(build)/\($0)" } }
            .filter { files.fileExists(atPath: saved.appendingPathComponent($0).appendingPathComponent("there.json").path) }.sorted()
    }()
    nonisolated static let saved = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("pages/saved", isDirectory: true)

    @Test func hasEverySet() {
        let kinds = Set(Self.sets.map { $0.split(separator: "/").last! })
        #expect(kinds == ["long-log", "damaged-log", "damaged-log-moved-aside", "unsent-drops", "backup-off", "two-accounts", "signed-out", "saved-by-a-page"])
    }

    @Test(arguments: sets) func todaysAppFindsEverything(in set: String) async throws {
        let phone = try Phone(Self.saved.appendingPathComponent(set))
        try await phone.findsEverything()
    }

    /// A phone with one set on it, as if the app had just been updated.
    @MainActor struct Phone {
        struct There: Decodable {
            var account: String?
            var logs: [String: [UUID]]
            var unsent: [String: [String]]
            var pictures: [UUID]
        }
        private struct Item: Decodable { var service, account, data: String }

        let there: There
        private let set: URL
        let folder: URL
        /// The name its settings are under.
        let suite = "poopalz.tests.\(UUID().uuidString)"
        let defaults: UserDefaults
        let tokens: any TokenStore
        let keys: any LogKeyStore
        let fake = FakePoopalzService(seed: .crowd(now: Phone.made))
        private let backups: [String: LockedLog]
        /// When the sets were saved. Any later and their unsent drops are too old to go.
        static let made = Date(timeIntervalSince1970: 1_798_718_400)

        init(_ set: URL, tokens: any TokenStore = MemoryTokenStore(), keys: any LogKeyStore = MemoryLogKeyStore()) throws {
            func read<T: Decodable>(_ name: String, _ kind: T.Type) throws -> T { try JSONDecoder().decode(kind, from: Data(contentsOf: set.appendingPathComponent(name))) }
            (self.set, self.tokens, self.keys) = (set, tokens, keys)
            there = try read("there.json", There.self)
            backups = try read("backups.json", [String: LockedLog].self)
            defaults = try #require(UserDefaults(suiteName: suite))
            let settings = try PropertyListSerialization.propertyList(from: Data(contentsOf: set.appendingPathComponent("settings.plist")), format: nil)
            for (name, value) in try #require(settings as? [String: Any]) { defaults.set(value, forKey: name) }
            folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite, isDirectory: true)
            try FileManager.default.copyItem(at: set.appendingPathComponent("files"), to: folder)
            for item in try read("keychain.json", [Item].self) {
                let data = try #require(Data(base64Encoded: item.data))
                if item.service == "com.poopalz.app" { tokens.setToken(String(data: data, encoding: .utf8)); continue }
                // An account's id has no dot in it, so the key's own id is what comes after the first.
                let name = item.account.split(separator: ".", maxSplits: 1).map(String.init)
                try keys.save(data, keyID: name[1], accountID: name[0])
            }
        }

        private func person(_ id: String) -> Account { Account(id: id, name: "Made-up", handle: id, inviteCode: "madeup12", signIns: ["apple"]) }

        func until(_ done: () -> Bool) async throws { for _ in 0..<500 where !done() { try await Task.sleep(for: .milliseconds(20)) } }

        /// The model a person meets when they open the app, with no signal so that nothing unsent goes.
        func open() async -> AppModel {
            for (id, backup) in backups {
                await fake.setAccount(person(id))
                await fake.setLockedLog(backup)
            }
            await fake.setAccount(there.account.map(person))
            await fake.setOffline(true)
            return AppModel(api: fake, tokens: tokens, logFile: GutLogFile(url: folder.appendingPathComponent("gut-log.json")), defaults: defaults, logKeys: keys, now: { Self.made })
        }

        /// A file as it was saved, or nothing if it can't be read. Never through the app's own types, which could leave something out.
        private func saved(_ name: String) -> [String: Any] {
            (try? JSONSerialization.jsonObject(with: Data(contentsOf: set.appendingPathComponent("files/\(name)")))) as? [String: Any] ?? [:]
        }
        private func savedLog(of id: String) -> [String: Any] { saved(id == defaults.string(forKey: "poopalz.logOwner") ? "gut-log.json" : "gut-log-\(id).json") }

        private func json(_ value: some Encodable) throws -> Any { try JSONSerialization.jsonObject(with: JSONEncoder.poopalz.encode(value)) }

        /// What was saved and isn't the same now. A newer app may add to it.
        private func lost(_ saved: Any, _ now: Any?, at path: String) -> [String] {
            if let saved = saved as? [String: Any], let now = now as? [String: Any] { return saved.flatMap { lost($1, now[$0], at: "\(path).\($0)") } }
            // The app keeps these in no order.
            if let saved = saved as? [String], let now = now as? [String] { return saved.sorted() == now.sorted() ? [] : [path] }
            if let saved = saved as? [Any], let now = now as? [Any], saved.count == now.count { return zip(saved, now).enumerated().flatMap { lost($1.0, $1.1, at: "\(path)[\($0)]") } }
            return (saved as? NSObject)?.isEqual(now) == true ? [] : [path]
        }

        private func damaged(in folder: URL) throws -> [String: Data] {
            let names = try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0.contains(".damaged-") }
            return try Dictionary(uniqueKeysWithValues: names.map { ($0, try Data(contentsOf: folder.appendingPathComponent($0))) })
        }

        func findsEverything() async throws {
            let model = await open()
            // Whoever was here last still has theirs on screen once they've signed out.
            let here = try #require(there.account ?? defaults.string(forKey: "poopalz.lastHere"))
            #expect(model.account?.id == there.account)
            #expect(model.isOnboarded == (there.account != nil))
            #expect((tokens.token() != nil) == (there.account != nil))
            let mine = there.logs[here] ?? []
            try await until { model.log.count == mine.count }
            #expect(model.log.entries.map(\.id) == mine)
            let log = try json(model.log)
            if !mine.isEmpty { #expect(lost(savedLog(of: here), log, at: "log") == []) }
            let aside = try damaged(in: folder)
            for (name, data) in try damaged(in: set.appendingPathComponent("files")) { #expect(aside[name] == data) }
            for (id, drops) in there.unsent {
                let found = OutboxFile(url: folder.appendingPathComponent("outbox.json")).shelf(for: id).load().items
                #expect(found.map(\.id) == drops)
                // It may have been tried again since.
                let before = try #require(saved("outbox-\(id).json")["items"] as? [[String: Any]]).map { $0.filter { !["attempts", "nextAttempt"].contains($0.key) } }
                let now = try json(found)
                #expect(lost(before, now, at: "unsent") == [])
            }
            #expect(model.outbox.items.map(\.id) == there.account.flatMap { there.unsent[$0] } ?? [])
            for id in there.pictures { #expect(model.privatePictures.picture(of: id) != nil) }

            // Each of the others still has theirs when they sign in.
            for (id, log) in there.logs where id != there.account {
                await model.signOut()
                await fake.setAccount(person(id))
                await fake.setOffline(false)
                try await model.signIn(.apple(identityToken: "made-up", nonce: "made-up", code: nil))
                try await until { Set(log).isSubset(of: model.log.entries.map(\.id)) }
                #expect(Set(log).isSubset(of: model.log.entries.map(\.id)), "\(id)'s log is gone")
                let now = Dictionary(uniqueKeysWithValues: model.log.entries.map { ($0.id.uuidString, $0) })
                for entry in try #require(savedLog(of: id)["entries"] as? [[String: Any]]) {
                    let found = try json(#require((entry["id"] as? String).flatMap { now[$0] }))
                    #expect(lost(entry, found, at: "\(id)'s log") == [])
                }
            }
        }

        /// The key is still there and still opens the backup, or the app would stop backing up.
        func opensTheBackup() async throws {
            let model = await open()
            await fake.setOffline(false)
            await model.syncLog()
            #expect(model.backup.status == .saved)
            let id = try #require(there.account)
            #expect(model.backup.trouble(accountID: id) == nil)
        }
    }

    @Test(arguments: sets.filter { $0.hasSuffix("/long-log") }) func theBackupStillOpens(in set: String) async throws {
        try await Phone(Self.saved.appendingPathComponent(set)).opensTheBackup()
    }

    /// The server hears of one deleted and one moved with no signal.
    @Test(arguments: sets.filter { $0.hasSuffix("/unsent-drops") }) func aDeleteAndAMoveStillGo(in set: String) async throws {
        let phone = try Phone(Self.saved.appendingPathComponent(set)), id = try #require(phone.there.account)
        let waiting = ["poopalz.toDelete.\(id)", "poopalz.toMove.\(id)"]
        let deleted = try #require(phone.defaults.stringArray(forKey: waiting[0])), toMove = try #require(phone.defaults.stringArray(forKey: waiting[1]))
        #expect(deleted.count == 1)
        try #require(toMove.count == 1)
        let model = await phone.open()
        let moved = try #require(model.log.entries.first { $0.id.uuidString == toMove[0] }), drop = try #require(moved.dropID)
        await phone.fake.setOffline(false)
        await model.flushOutbox(force: true)
        try await phone.until { waiting.allSatisfy { phone.defaults.object(forKey: $0) == nil } }
        for name in waiting { #expect(phone.defaults.object(forKey: name) == nil) }
        #expect(await phone.fake.deletedKeys.isSuperset(of: deleted))
        #expect(await phone.fake.moves == [drop: moved.at])
    }

    /// What can't be read is kept beside the new log, never written over.
    @Test(arguments: sets.filter { $0.hasSuffix("/damaged-log") }) func aDamagedLogIsKept(in set: String) async throws {
        let phone = try Phone(Self.saved.appendingPathComponent(set))
        let damaged = try Data(contentsOf: phone.folder.appendingPathComponent("gut-log.json"))
        let model = await phone.open()
        model.logPrivately(.pizza)
        await model.syncLog()
        let kept = try FileManager.default.contentsOfDirectory(at: phone.folder, includingPropertiesForKeys: nil).filter { $0.lastPathComponent.contains(".damaged-") }
        #expect(try kept.map { try Data(contentsOf: $0) } == [damaged])
    }

    @Test(arguments: sets.filter { $0.hasSuffix("/backup-off") }) func aBackupTurnedOffStaysOff(in set: String) async throws {
        let phone = try Phone(Self.saved.appendingPathComponent(set)), model = await phone.open()
        await phone.fake.setOffline(false)
        await model.syncLog()
        let id = try #require(phone.there.account)
        #expect(model.backup.isOff(accountID: id))
        #expect(await phone.fake.lockedLog(of: id) == nil)
    }
}
