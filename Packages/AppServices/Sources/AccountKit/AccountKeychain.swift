import Foundation
import Security

/// One value in the keychain, such as a sign-in token.
public struct AccountKeychain: Sendable {
    public struct Failure: Error, Equatable {
        public let status: OSStatus
    }

    public let service: String
    public let account: String
    public let accessGroup: String?
    /// Whether iCloud Keychain carries it to the person's other devices. It's end-to-end encrypted, so only they can read it.
    public let synced: Bool
    private let calls: any AccountKeychainCalls

    public init(service: String, account: String, accessGroup: String? = nil, synced: Bool = false) {
        self.init(service: service, account: account, accessGroup: accessGroup, synced: synced, calls: SystemKeychainCalls())
    }

    init(service: String, account: String, accessGroup: String? = nil, synced: Bool = false, calls: any AccountKeychainCalls) {
        self.service = service
        self.account = account
        self.accessGroup = accessGroup
        self.synced = synced
        self.calls = calls
    }

    /// Nil when nothing is saved. A keychain that couldn't be read throws, so an app never mistakes it for signed out.
    public func read() throws -> Data? {
        var query = base
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        let (status, data) = calls.copy(query)
        if status == errSecItemNotFound { return nil }
        try check(status)
        return data
    }

    /// Saves the value, readable after the first unlock, and on this device only unless it's `synced`.
    public func save(_ data: Data) throws {
        let values: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: synced ? kSecAttrAccessibleAfterFirstUnlock : kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        let status = calls.update(base, values)
        guard status == errSecItemNotFound else { return try check(status) }
        try check(calls.add(base.merging(values) { $1 }))
    }

    public func delete() throws {
        let status = calls.delete(base)
        if status != errSecItemNotFound { try check(status) }
    }

    private var base: [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrSynchronizable as String: synced,
        ]
        if let accessGroup { query[kSecAttrAccessGroup as String] = accessGroup }
        return query
    }

    private func check(_ status: OSStatus) throws {
        if status != errSecSuccess { throw Failure(status: status) }
    }
}

protocol AccountKeychainCalls: Sendable {
    func copy(_ query: [String: Any]) -> (OSStatus, Data?)
    func update(_ query: [String: Any], _ values: [String: Any]) -> OSStatus
    func add(_ query: [String: Any]) -> OSStatus
    func delete(_ query: [String: Any]) -> OSStatus
}

private struct SystemKeychainCalls: AccountKeychainCalls {
    func copy(_ query: [String: Any]) -> (OSStatus, Data?) {
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        return (status, result as? Data)
    }
    func update(_ query: [String: Any], _ values: [String: Any]) -> OSStatus { SecItemUpdate(query as CFDictionary, values as CFDictionary) }
    func add(_ query: [String: Any]) -> OSStatus { SecItemAdd(query as CFDictionary, nil) }
    func delete(_ query: [String: Any]) -> OSStatus { SecItemDelete(query as CFDictionary) }
}
