import Crypto
#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

/// Locks how a poo went for one pal's key, and opens it: HPKE, as in RFC 9180. The details are their JSON here. The server
/// passes keys and blobs along, and holds none that opens one.
public enum BowlLock {
    public struct Unreadable: Error {}

    private static let suite = HPKE.Ciphersuite.Curve25519_SHA256_ChachaPoly
    /// Every blob is a multiple of this and a little more, so its length says nothing about what's in it.
    private static let step = 512

    /// A new private key. It never leaves the person's own key store.
    public static func newKey() -> Data { Curve25519.KeyAgreement.PrivateKey().rawRepresentation }

    /// The half that pals get.
    public static func publicKey(of key: Data) throws -> Data {
        try Curve25519.KeyAgreement.PrivateKey(rawRepresentation: key).publicKey.rawRepresentation
    }

    /// That half as it's sent, in base64url.
    public static func publicText(of key: Data) throws -> String { try publicKey(of: key).base64URL }

    /// What the server calls the one whose sent half this is.
    public static func keyID(ofSent text: String) -> String? { Data(base64URL: text).map(LogLock.keyID) }

    public static func lock(_ details: Data, for publicKey: Data, from: String, to: String, drop: String) throws -> String {
        let plain = details + Data(repeating: UInt8(ascii: " "), count: step - details.count % step)
        let key = try Curve25519.KeyAgreement.PublicKey(rawRepresentation: publicKey)
        var sender = try HPKE.Sender(recipientKey: key, ciphersuite: suite, info: bound(from, to, drop))
        let sealed = try sender.seal(plain)
        return (sender.encapsulatedKey + sealed).base64URL
    }

    /// The details, with the spaces that hid their length.
    public static func open(_ blob: String, key: Data, from: String, to: String, drop: String) throws -> Data {
        guard let bytes = Data(base64URL: blob), bytes.count > 32 else { throw Unreadable() }
        let key = try Curve25519.KeyAgreement.PrivateKey(rawRepresentation: key)
        var opener = try HPKE.Recipient(privateKey: key, ciphersuite: suite, info: bound(from, to, drop), encapsulatedKey: Data(bytes.prefix(32)))
        return try opener.open(Data(bytes.dropFirst(32)))
    }

    /// One pal's can't be passed off as another's, or as about another poo.
    private static func bound(_ from: String, _ to: String, _ drop: String) -> Data { Data("poopalz.bowl.v1:\(from):\(to):\(drop)".utf8) }
}
