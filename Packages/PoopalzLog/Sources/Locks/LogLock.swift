import Crypto
#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

/// Locks and opens the private log's backup, as api/LOG-FORMAT.md says. The log is its JSON here.
public enum LogLock {
    /// A newer app wrote it. Never replace it.
    public struct TooNew: Error {}

    /// The first app only reads `original`, and can't read a log with any other kind in it. So `anyKind` tells it to ask for an update.
    private enum Format { static let original: UInt8 = 1, anyKind: UInt8 = 2 }
    private static let originalKinds: Set<String> = [
        "warning", "gassy", "baby", "perfect", "watery", "coffee", "pizza", "beer", "stanky", "giant", "spicy", "explosive", "goodOl",
    ]

    /// What the server calls a key, which says nothing about the key itself.
    public static func keyID(_ key: Data) -> String {
        SHA256.hash(data: key).prefix(8).map { ($0 < 16 ? "0" : "") + String($0, radix: 16) }.joined()
    }

    /// `kinds` is every `type` in the log.
    public static func lock(_ log: Data, kinds: Set<String>, key: Data, accountID: String) throws -> String {
        let box = try AES.GCM.seal(Deflate.pack(log), using: SymmetricKey(data: key), authenticating: bound(to: accountID))
        let format = kinds.isSubset(of: originalKinds) ? Format.original : Format.anyKind
        return (Data([format]) + box.nonce + box.ciphertext + box.tag).base64URL
    }

    public static func open(_ blob: String, key: Data, accountID: String) throws -> Data {
        guard let bytes = Data(base64URL: blob), let format = bytes.first, format == Format.original || format == Format.anyKind else { throw TooNew() }
        let box = try AES.GCM.SealedBox(combined: Data(bytes.dropFirst()))
        return try Deflate.unpack(AES.GCM.open(box, using: SymmetricKey(data: key), authenticating: bound(to: accountID)))
    }

    /// One account's log never opens as another's.
    private static func bound(to accountID: String) -> Data { Data("poopalz.log.v1:\(accountID)".utf8) }
}
