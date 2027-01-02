import Foundation
@testable import OuroApp
@testable import Poopalz
import PoopalzCore
import Security
import Synchronization
import Testing

/// Ouro's store, which keeps things for the shared pages, opens every file, setting and key today's app saved, and keeps
/// each under its name and as it was when it saves it again, so today's app still finds everything. A page that writes
/// one of these itself needs its own test of what it wrote.
@MainActor struct SavedSetsBothWaysTests {
    @Test(arguments: SavedSetsTests.sets) func theSharedStoreOpensEverythingAndTodaysAppOpensWhatItSaves(in set: String) async throws {
        let files = FileManager.default
        let place = SavedSetsTests.saved.appendingPathComponent(set), kept = place.appendingPathComponent("files")
        let keychain = Keychain()
        defer { keychain.empty() }
        let phone = try SavedSetsTests.Phone(place, tokens: KeychainTokenStore(service: keychain.tokens), keys: KeychainLogKeyStore(service: keychain.logKeys))
        defer { phone.defaults.removePersistentDomain(forName: phone.suite) }
        let (names, settings, items) = try savedThings(in: place)
        try #require(try keychain.items() == items, "today's app doesn't keep its keys as it did")

        let own = files.temporaryDirectory.appendingPathComponent("poopalz.tests.\(UUID().uuidString)", isDirectory: true)
        defer { try? files.removeItem(at: own) }
        let store = sharedStore(own, on: phone, keychain)

        #expect(try list(store) == names, "it doesn't list what today's app saved")
        var opened: [String: Data] = [:], openedSettings: [String: OuroAppValue] = [:], openedKeys: [String: Data] = [:]
        for name in names {
            let data = try store.fileData(name)
            #expect(try data == Data(contentsOf: kept.appendingPathComponent(name)), "\(name) isn't the same")
            opened[name] = data
        }
        for name in settings.keys { openedSettings[name] = try store.setting(name) }
        for item in items {
            let data = try store.key(item.sharedName)
            #expect(data == Data(base64Encoded: item.data), "\(item.sharedName) isn't the same")
            openedKeys[item.sharedName] = data
        }

        // Only what the store saves is left for today's app to find.
        try files.removeItem(at: phone.folder)
        for name in settings.keys { phone.defaults.removeObject(forKey: name) }
        try #require(settings.keys.allSatisfy { phone.defaults.object(forKey: $0) == nil })
        keychain.empty()
        try #require(try keychain.items().isEmpty)
        for (name, data) in opened {
            // A simulator can't say how a file is locked, so this looks at what iOS was asked for. Today's app asks for the same.
            // The first is for the file, and any after it are for the store's own.
            let asked = Mutex<[FileProtectionType]>([]), ask = OuroAppFiles.setProtection
            try OuroAppFiles.$setProtection.withValue({ url, protection in
                asked.withLock { $0.append(protection) }
                try ask?(url, protection)
            }) {
                try store.writeFile(name, data, OuroAppSavePermit())
            }
            #expect(asked.withLock { $0.first } == (name.hasPrefix("pictures/") ? .complete : .completeUntilFirstUserAuthentication), "\(name) isn't locked as it was")
        }
        for (name, value) in openedSettings { try store.writeSetting(name, value, OuroAppSavePermit()) }
        for (name, data) in openedKeys { try store.writeKey(name, data, OuroAppSavePermit()) }

        for name in names {
            #expect(try Data(contentsOf: phone.folder.appendingPathComponent(name)) == Data(contentsOf: kept.appendingPathComponent(name)), "\(name) changed when it was saved again")
        }
        for (name, before) in settings {
            let now = try #require(phone.defaults.object(forKey: name), "\(name) is gone")
            #expect(try written(now) == written(before), "\(name) changed when it was saved again")
        }
        #expect(try keychain.items() == items)
        #expect(try list(store) == names)
        try await phone.findsEverything()
        if set.hasSuffix("/long-log") { try await phone.opensTheBackup() }
    }

    /// Signing out and deleting a log need this. It deletes one thing at a time, so a delete that takes more with it shows.
    @Test(arguments: SavedSetsTests.sets) func whatTheSharedStoreDeletesIsGoneForTodaysApp(in set: String) throws {
        let place = SavedSetsTests.saved.appendingPathComponent(set)
        let keychain = Keychain()
        defer { keychain.empty() }
        let phone = try SavedSetsTests.Phone(place, tokens: KeychainTokenStore(service: keychain.tokens), keys: KeychainLogKeyStore(service: keychain.logKeys))
        defer { phone.defaults.removePersistentDomain(forName: phone.suite) }
        var (names, settings, items) = try savedThings(in: place)
        let own = FileManager.default.temporaryDirectory.appendingPathComponent("poopalz.tests.\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: own) }
        let store = sharedStore(own, on: phone, keychain)

        for name in settings.keys.sorted() {
            try store.deleteSetting(name, OuroAppSavePermit())
            settings[name] = nil
            #expect(phone.defaults.object(forKey: name) == nil, "\(name) is still there")
            #expect(try written(phone.defaults.persistentDomain(forName: phone.suite) ?? [:]) == written(settings), "deleting \(name) changed another")
        }
        for item in items {
            try store.deleteKey(item.sharedName, OuroAppSavePermit())
            items.removeAll { $0 == item }
            #expect(try keychain.items() == items, "\(item.sharedName) is still there, or deleting it changed another")
        }
        #expect(phone.tokens.token() == nil)
        for name in names.sorted() {
            try store.deleteFile(name, OuroAppSavePermit())
            names.remove(name)
            #expect(try list(store) == names, "\(name) is still there, or deleting it took another")
        }
        let log = GutLogFile(url: phone.folder.appendingPathComponent("gut-log.json"))
        #expect(!log.exists && log.shelved.isEmpty)
        #expect(OutboxFile(url: phone.folder.appendingPathComponent("outbox.json")).shelved.isEmpty)
    }

    @Test(arguments: SavedSetsTests.sets) func whatTodaysAppDeletesIsGoneForTheSharedStore(in set: String) throws {
        let place = SavedSetsTests.saved.appendingPathComponent(set)
        let keychain = Keychain()
        defer { keychain.empty() }
        let phone = try SavedSetsTests.Phone(place, tokens: KeychainTokenStore(service: keychain.tokens), keys: KeychainLogKeyStore(service: keychain.logKeys))
        defer { phone.defaults.removePersistentDomain(forName: phone.suite) }
        let (names, settings, items) = try savedThings(in: place)
        let own = FileManager.default.temporaryDirectory.appendingPathComponent("poopalz.tests.\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: own) }
        let store = sharedStore(own, on: phone, keychain)
        try #require(try list(store) == names)

        for name in settings.keys {
            phone.defaults.removeObject(forKey: name)
            #expect(throws: OuroAppFailure.missing, "\(name) is still there") { try store.setting(name) }
        }
        for item in items {
            if item.service == Keychain.logKeys {
                let name = item.account.split(separator: ".", maxSplits: 1).map(String.init)
                try phone.keys.delete(name[1], accountID: name[0])
            } else { phone.tokens.setToken(nil) }
            #expect(throws: OuroAppFailure.missing, "\(item.sharedName) is still there") { try store.key(item.sharedName) }
        }
        let log = GutLogFile(url: phone.folder.appendingPathComponent("gut-log.json"))
        for log in [log] + log.shelved.map(log.shelf) { try log.delete() }
        let outbox = OutboxFile(url: phone.folder.appendingPathComponent("outbox.json"))
        for outbox in outbox.shelved.map(outbox.shelf) { try outbox.delete() }
        // A picture goes with its log entry, which this didn't delete.
        #expect(try list(store) == names.filter { $0.hasPrefix("pictures/") })
    }

    /// What a saved set has: the files' names, the settings and what was in the Keychain.
    private func savedThings(in place: URL) throws -> (names: Set<String>, settings: [String: Any], items: [Keychain.Item]) {
        let files = FileManager.default, kept = place.appendingPathComponent("files")
        let names = try files.subpathsOfDirectory(atPath: kept.path).filter { name in
            var isFolder: ObjCBool = false
            return files.fileExists(atPath: kept.appendingPathComponent(name).path, isDirectory: &isFolder) && !isFolder.boolValue
        }
        try #require(!names.isEmpty)
        let settings = try #require(try PropertyListSerialization.propertyList(from: Data(contentsOf: place.appendingPathComponent("settings.plist")), format: nil) as? [String: Any])
        try #require(!settings.isEmpty)
        let items = try JSONDecoder().decode([Keychain.Item].self, from: Data(contentsOf: place.appendingPathComponent("keychain.json")))
        try #require(!items.isEmpty)
        return (Set(names), settings, items)
    }

    /// The shared pages' store, told where today's app keeps everything.
    private func sharedStore(_ own: URL, on phone: SavedSetsTests.Phone, _ keychain: Keychain) -> OuroAppStorage {
        var places = OuroAppStore(folder: own, files: phone.folder, keychainService: keychain.tokens)
        places.keepSettingsInUserDefaults(suite: phone.suite)
        places.keepKeys(startingWith: "log-key/", inService: keychain.logKeys, synced: true)
        places.protectFiles(in: "pictures")
        return OuroAppStorage(places)
    }

    /// Every file the shared pages can find by listing: today's app has them in one folder, and its pictures in another.
    private func list(_ store: OuroAppStorage) throws -> Set<String> {
        try Set(store.fileNames(in: "") + store.fileNames(in: "pictures").map { "pictures/\($0)" })
    }

    /// As a property list, where yes isn't 1 and a whole number isn't a fraction, as they are when compared in memory.
    private func written(_ setting: Any) throws -> Data { try PropertyListSerialization.data(fromPropertyList: [setting], format: .xml, options: 0) }

    /// The phone's own Keychain, under names of this test's own.
    private struct Keychain {
        /// One thing in it, as `MakeSavedSets` wrote it down.
        struct Item: Decodable, Equatable {
            var service, account, data: String; var synced: Bool; var kept: String
            /// What the shared pages call it.
            var sharedName: String { service == Keychain.logKeys ? "log-key/\(account)" : account }
        }

        static let tokens = "com.poopalz.app", logKeys = "com.poopalz.app.log-key"
        private let id = UUID().uuidString
        var tokens: String { "\(Self.tokens).tests.\(id)" }
        var logKeys: String { "\(Self.logKeys).tests.\(id)" }
        private var services: [(name: String, here: String)] { [(Self.tokens, tokens), (Self.logKeys, logKeys)] }

        private func query(_ service: String) -> [CFString: Any] {
            [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrSynchronizable: kSecAttrSynchronizableAny]
        }

        /// Everything in it, under the names the app uses, in the order of a saved set.
        func items() throws -> [Item] {
            try services.flatMap { service -> [Item] in
                let all: [CFString: Any] = [kSecMatchLimit: kSecMatchLimitAll, kSecReturnAttributes: true, kSecReturnData: true]
                var found: CFTypeRef?
                let status = SecItemCopyMatching(query(service.here).merging(all) { $1 } as CFDictionary, &found)
                if status == errSecItemNotFound { return [] }
                try #require(status == errSecSuccess, "The Keychain answered \(status)")
                return try #require(found as? [[CFString: Any]]).map {
                    Item(service: service.name, account: $0[kSecAttrAccount] as? String ?? "", data: ($0[kSecValueData] as? Data ?? Data()).base64EncodedString(),
                         synced: ($0[kSecAttrSynchronizable] as? NSNumber)?.boolValue == true, kept: $0[kSecAttrAccessible] as? String ?? "")
                }.sorted { $0.account < $1.account }
            }
        }

        func empty() { for service in services { SecItemDelete(query(service.here) as CFDictionary) } }
    }
}
