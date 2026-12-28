import DeviceCheck
import Foundation

/// Apple's App Attest on this phone. Tests use their own.
public protocol AppAttester: Sendable {
    var isSupported: Bool { get }
    func makeKey() async throws -> String
    /// Asks Apple to say that our app made this key.
    func attest(_ key: String, hash: Data) async throws -> Data
    func sign(_ key: String, hash: Data) async throws -> Data
}

struct SystemAppAttester: AppAttester {
    var isSupported: Bool { DCAppAttestService.shared.isSupported }
    func makeKey() async throws -> String { try await DCAppAttestService.shared.generateKey() }
    func attest(_ key: String, hash: Data) async throws -> Data { try await DCAppAttestService.shared.attestKey(key, clientDataHash: hash) }
    func sign(_ key: String, hash: Data) async throws -> Data { try await DCAppAttestService.shared.generateAssertion(key, clientDataHash: hash) }
}
