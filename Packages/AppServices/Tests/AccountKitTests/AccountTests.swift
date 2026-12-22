import Foundation
import Security
import Synchronization
import Testing
@testable import AccountKit

@Suite("Sign-in parts")
struct AccountTests {
    @Test("a nonce is long, new each time and hashed as Apple expects")
    func nonce() {
        let one = AccountAppleNonce.random()
        #expect(one.count == 32)
        #expect(one != AccountAppleNonce.random())
        #expect(one.allSatisfy { AccountAppleNonce.charset.contains($0) })
        #expect(AccountAppleNonce.sha256("abc") == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    }

    @Test("a sign-in link gives its token only on our host, over https, at its own path")
    func link() throws {
        let token = String(repeating: "aB3_-", count: 8)
        func read(_ text: String) throws -> String? { AccountEmailLink.token(in: try #require(URL(string: text)), hosts: ["poopalz.com"]) }
        #expect(try read("https://poopalz.com/signin#\(token)") == token)
        #expect(try read("https://POOPALZ.com/signin/#\(token)") == token)
        #expect(try read("http://poopalz.com/signin#\(token)") == nil)
        #expect(try read("https://evil.example/signin#\(token)") == nil)
        #expect(try read("https://poopalz.com/p/abc#\(token)") == nil)
        #expect(try read("https://poopalz.com/signin?t=\(token)") == nil)
        #expect(try read("https://poopalz.com/signin#short") == nil)
    }

    @Test("an address is trimmed, and one that can't be real is refused")
    func address() {
        #expect(AccountEmailLink.cleanAddress("  sam@example.co.uk ") == "sam@example.co.uk")
        for bad in ["", "sam", "sam@", "@example.com", "sam@example", "sam@example.", "a b@example.com", "a@b@example.com"] {
            #expect(AccountEmailLink.cleanAddress(bad) == nil, "\(bad)")
        }
    }

    @Test("the keychain saves, replaces, reads and deletes one value")
    func keychain() throws {
        let item = AccountKeychain(service: "s", account: "a", calls: FakeKeychain())
        #expect(try item.read() == nil)
        try item.save(Data("one".utf8))
        try item.save(Data("two".utf8))
        #expect(try item.read() == Data("two".utf8))
        try item.delete()
        try item.delete()
        #expect(try item.read() == nil)
    }

    @Test("only a synced value may leave this device", arguments: [true, false])
    func synced(_ synced: Bool) throws {
        let calls = FakeKeychain()
        try AccountKeychain(service: "s", account: "a", synced: synced, calls: calls).save(Data())
        let added = calls.added.withLock { $0 }
        #expect(added?.synced == synced)
        #expect(added?.access == (synced ? kSecAttrAccessibleAfterFirstUnlock : kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly) as String)
    }

    @Test("a keychain that can't be read is an error, never signed out")
    func locked() {
        let item = AccountKeychain(service: "s", account: "a", calls: FakeKeychain(failing: errSecInteractionNotAllowed))
        #expect(throws: AccountKeychain.Failure(status: errSecInteractionNotAllowed)) { try item.read() }
        #expect(throws: AccountKeychain.Failure(status: errSecInteractionNotAllowed)) { try item.save(Data()) }
        #expect(throws: AccountKeychain.Failure(status: errSecInteractionNotAllowed)) { try item.delete() }
    }
}

private final class FakeKeychain: AccountKeychainCalls {
    private let value = Mutex<Data?>(nil)
    let added = Mutex<(synced: Bool?, access: String?)?>(nil)
    private let failing: OSStatus?
    init(failing: OSStatus? = nil) { self.failing = failing }

    func copy(_ query: [String: Any]) -> (OSStatus, Data?) {
        let data = value.withLock { $0 }
        return (failing ?? (data == nil ? errSecItemNotFound : errSecSuccess), data)
    }
    func update(_ query: [String: Any], _ values: [String: Any]) -> OSStatus {
        let data = values[kSecValueData as String] as? Data
        return failing ?? value.withLock { if $0 == nil { return errSecItemNotFound }; $0 = data; return errSecSuccess }
    }
    func add(_ query: [String: Any]) -> OSStatus {
        let data = query[kSecValueData as String] as? Data
        let how = (query[kSecAttrSynchronizable as String] as? Bool, query[kSecAttrAccessible as String] as? String)
        added.withLock { $0 = how }
        return failing ?? value.withLock { $0 = data; return errSecSuccess }
    }
    func delete(_ query: [String: Any]) -> OSStatus {
        failing ?? value.withLock { if $0 == nil { return errSecItemNotFound }; $0 = nil; return errSecSuccess }
    }
}
