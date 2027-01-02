import Foundation
@testable import OuroApp
@testable import Poopalz
import Security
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
        let names = try files.subpathsOfDirectory(atPath: kept.path).filter { name in
            var isFolder: ObjCBool = false
            return files.fileExists(atPath: kept.appendingPathComponent(name).path, isDirectory: &isFolder) && !isFolder.boolValue
        }
        try #require(!names.isEmpty)
        let settings = try #require(try PropertyListSerialization.propertyList(from: Data(contentsOf: place.appendingPathComponent("settings.plist")), format: nil) as? [String: Any])
        try #require(!settings.isEmpty)
        let items = try JSONDecoder().decode([Keychain.Item].self, from: Data(contentsOf: place.appendingPathComponent("keychain.json")))
        try #require(!items.isEmpty)
        try #require(try keychain.items() == items, "today's app doesn't keep its keys as it did")

        let own = files.temporaryDirectory.appendingPathComponent("poopalz.tests.\(UUID().uuidString)", isDirectory: true)
        defer { try? files.removeItem(at: own) }
        var places = OuroAppStore(folder: own, files: phone.folder, keychainService: keychain.tokens)
        places.keepSettingsInUserDefaults(suite: phone.suite)
        places.keepKeys(startingWith: "log-key/", inService: keychain.logKeys, synced: true)
        let store = OuroAppStorage(places)

        var opened: [String: Data] = [:], openedSettings: [String: OuroAppValue] = [:], openedKeys: [String: Data] = [:]
        for name in names {
            let data = try store.fileData(name)
            #expect(try data == Data(contentsOf: kept.appendingPathComponent(name)), "\(name) isn't the same")
            opened[name] = data
        }
        for name in settings.keys { openedSettings[name] = try store.setting(name) }
        for item in items {
            let name = item.service == Keychain.logKeys ? "log-key/\(item.account)" : item.account
            let data = try store.key(name)
            #expect(data == Data(base64Encoded: item.data), "\(name) isn't the same")
            openedKeys[name] = data
        }

        // Only what the store saves is left for today's app to find.
        try files.removeItem(at: phone.folder)
        for name in settings.keys { phone.defaults.removeObject(forKey: name) }
        try #require(settings.keys.allSatisfy { phone.defaults.object(forKey: $0) == nil })
        keychain.empty()
        try #require(try keychain.items().isEmpty)
        for (name, data) in opened { try store.writeFile(name, data, OuroAppSavePermit()) }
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
        try await phone.findsEverything()
        if set.hasSuffix("/long-log") { try await phone.opensTheBackup() }
    }

    /// As a property list, where yes isn't 1 and a whole number isn't a fraction, as they are when compared in memory.
    private func written(_ setting: Any) throws -> Data { try PropertyListSerialization.data(fromPropertyList: [setting], format: .xml, options: 0) }

    /// The phone's own Keychain, under names of this test's own.
    private struct Keychain {
        /// One thing in it, as `MakeSavedSets` wrote it down.
        struct Item: Decodable, Equatable { var service, account, data: String; var synced: Bool; var kept: String }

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
