import Foundation

/// A finished Sign in with Apple, or a link opened from an email.
public enum SignIn: Sendable, Equatable {
    case apple(identityToken: String, nonce: String, code: String?)
    /// `verifier` is the secret made when the link was asked for, so a link works only on the phone that asked.
    case link(String, verifier: String)
}

public enum SignInResult: Sendable, Equatable {
    case signedIn(Account)
    /// Someone new: make their account with this proof, within the hour.
    case isNew(proof: String)
}

/// Everything Poopalz counts. The server adds one to today's total, so it never learns who did it.
public enum ProductEvent: String, Sendable, Codable {
    case signupDone = "signup_done"
    case inviteSent = "invite_sent"
    case inviteAccepted = "invite_accepted"
    case dropLogged = "drop_logged"
}
