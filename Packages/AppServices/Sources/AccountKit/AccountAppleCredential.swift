import AuthenticationServices
import CryptoKit
import Foundation

/// The nonce for a Sign in with Apple request: the app keeps the raw value and hands Apple its SHA-256, so the identity
/// token Apple returns is bound to this one request. Moved here from Spoonjoy.
public enum AccountAppleNonce {
    static let charset = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz-._")

    public static func random(length: Int = 32) -> String {
        precondition(length > 0)
        var generator = SystemRandomNumberGenerator()
        return String((0..<length).map { _ in charset[Int.random(in: 0..<charset.count, using: &generator)] })
    }

    /// Lowercase hex SHA-256, the form `ASAuthorizationAppleIDRequest.nonce` expects.
    public static func sha256(_ input: String) -> String {
        SHA256.hash(data: Data(input.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

/// What the app sends its server after Sign in with Apple. The server trusts only the signed `identityToken`; the name
/// comes once, on the first authorization, and is a suggestion.
public struct AccountAppleCredential: Equatable, Sendable {
    public let identityToken: String
    public let rawNonce: String
    /// Good for five minutes and one exchange. The server needs it to revoke the sign-in when the account is deleted.
    public let authorizationCode: String?
    public let email: String?
    public let fullName: String?

    public init(identityToken: String, rawNonce: String, authorizationCode: String? = nil, email: String? = nil, fullName: String? = nil) {
        self.identityToken = identityToken
        self.rawNonce = rawNonce
        self.authorizationCode = authorizationCode
        self.email = email
        self.fullName = fullName
    }

    /// Reads Apple's answer to the request that carried `rawNonce`.
    public init(_ authorization: ASAuthorization, rawNonce: String?) throws {
        guard let apple = authorization.credential as? ASAuthorizationAppleIDCredential else { throw AccountAppleProblem.noCredential }
        guard let rawNonce else { throw AccountAppleProblem.noNonce }
        guard let token = apple.identityToken.flatMap({ String(data: $0, encoding: .utf8) }) else { throw AccountAppleProblem.noIdentityToken }
        let name = apple.fullName.map { PersonNameComponentsFormatter().string(from: $0) }
        self.init(
            identityToken: token,
            rawNonce: rawNonce,
            authorizationCode: apple.authorizationCode.flatMap { String(data: $0, encoding: .utf8) },
            email: apple.email,
            fullName: name?.isEmpty == false ? name : nil
        )
    }
}

/// Apple answered, but without what a sign-in needs. Each one is worth trying again.
public enum AccountAppleProblem: String, Error, Sendable {
    case noCredential, noNonce, noIdentityToken
}
