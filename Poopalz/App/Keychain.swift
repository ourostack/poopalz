import AccountKit
import Foundation
import PoopalzCore

/// The API token in the Keychain, on this device only, readable after first unlock (so a push can refresh the feed).
struct KeychainTokenStore: TokenStore {
    private let item = AccountKeychain(service: "com.poopalz.app", account: "api-token")

    func token() -> String? { (try? item.read()).flatMap { String(data: $0, encoding: .utf8) } }

    func setToken(_ token: String?) {
        if let token { try? item.save(Data(token.utf8)) } else { try? item.delete() }
    }
}
