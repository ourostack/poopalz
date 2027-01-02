import AccountKit
import Foundation
import PoopalzCore

/// The API token in the Keychain, on this device only, readable after first unlock (so a push can refresh the feed).
struct KeychainTokenStore: TokenStore {
    /// The tests give their own, so they never touch what the app has here.
    var service = "com.poopalz.app"
    private var item: AccountKeychain { AccountKeychain(service: service, account: "api-token") }

    func token() -> String? { (try? item.read()).flatMap { String(data: $0, encoding: .utf8) } }

    func setToken(_ token: String?) {
        if let token { try? item.save(Data(token.utf8)) } else { try? item.delete() }
    }
}

/// The keys to your backed-up gut log. iCloud Keychain brings them to your next phone; Poopalz never gets them.
struct KeychainLogKeyStore: LogKeyStore {
    /// The tests give their own here too.
    var service = "com.poopalz.app.log-key"

    private func item(_ keyID: String, _ accountID: String) -> AccountKeychain {
        AccountKeychain(service: service, account: "\(accountID).\(keyID)", synced: true)
    }

    func key(_ keyID: String, accountID: String) throws -> Data? { try item(keyID, accountID).read() }
    func save(_ key: Data, keyID: String, accountID: String) throws { try item(keyID, accountID).save(key) }
    func delete(_ keyID: String, accountID: String) throws { try item(keyID, accountID).delete() }
}
