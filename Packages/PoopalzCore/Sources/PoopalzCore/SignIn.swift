import Foundation

/// A finished Sign in with Apple, or a code or link sent to a phone number or an email address.
public enum SignIn: Sendable, Equatable {
    case apple(identityToken: String, nonce: String, code: String?)
    /// `verifier` is the secret made when the code and link were asked for, so they work only on the phone that asked.
    case code(String, verifier: String)
    case link(String, verifier: String)
}

public enum SignInResult: Sendable, Equatable {
    case signedIn(Account)
    /// Someone new: make their account with this proof, within the hour. `foundBy` is what a pal could find them by: `phone`
    /// or `email`, or nothing when Apple hid their address.
    case isNew(proof: String, foundBy: [String] = [])
}
