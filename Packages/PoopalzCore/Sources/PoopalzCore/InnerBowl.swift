import CryptoKit
import Foundation
import Observation

/// How a poo went, as a pal in your inner bowl sees it: everything on its page but what you typed.
public struct ShownDetails: Codable, Equatable, Sendable {
    public var bristol: Int?
    /// By name, so one from a newer app doesn't hide the rest.
    public var notices: [String]?
    public var ate: [String]?

    /// Nil when there's nothing to show.
    public init?(_ entry: GutLogEntry) {
        bristol = entry.bristol?.rawValue
        notices = entry.notices.isEmpty ? nil : GutNotice.allCases.filter(entry.notices.contains).map(\.rawValue)
        ate = entry.foods.isEmpty ? nil : entry.foods.map(\.rawValue)
        if bristol == nil, notices == nil, ate == nil { return nil }
    }

    /// "Type 4: smooth and soft, like a snake · Bloated · 🌶️🍺"
    public var words: String {
        let shape = bristol.flatMap(BristolType.init).map { "Type \($0.rawValue): \($0.summary.lowercased())" }
        let food = (ate ?? []).compactMap(Food.init).map(\.emoji).joined()
        return ([shape] + (notices ?? []).map { GutNotice(rawValue: $0)?.label } + [food.isEmpty ? nil : food]).compactMap(\.self).joined(separator: " · ")
    }
}

/// Locks details for one pal's key, and opens them: HPKE, as in RFC 9180. The server passes keys and blobs along, and holds
/// none that opens one.
enum BowlSeal {
    typealias Private = Curve25519.KeyAgreement.PrivateKey
    typealias Public = Curve25519.KeyAgreement.PublicKey
    private static let suite = HPKE.Ciphersuite.Curve25519_SHA256_ChachaPoly
    /// Every blob is a multiple of this and a little more, so its length says nothing about what's in it.
    private static let step = 512

    static func keyID(_ key: Public) -> String { LogSeal.keyID(SymmetricKey(data: key.rawRepresentation)) }

    static func lock(_ details: ShownDetails, for key: Public, from: String, to: String, drop: String) throws -> String {
        var plain = try JSONEncoder.poopalz.encode(details)
        plain.append(Data(repeating: UInt8(ascii: " "), count: step - plain.count % step))
        var sender = try HPKE.Sender(recipientKey: key, ciphersuite: suite, info: bound(from, to, drop))
        let sealed = try sender.seal(plain)
        return (sender.encapsulatedKey + sealed).base64URL
    }

    static func open(_ blob: String, with key: Private, from: String, to: String, drop: String) throws -> ShownDetails {
        guard let bytes = Data(base64URL: blob), bytes.count > 32 else { throw CocoaError(.coderInvalidValue) }
        var opener = try HPKE.Recipient(privateKey: key, ciphersuite: suite, info: bound(from, to, drop), encapsulatedKey: Data(bytes.prefix(32)))
        return try JSONDecoder.poopalz.decode(ShownDetails.self, from: opener.open(Data(bytes.dropFirst(32))))
    }

    /// One pal's can't be passed off as another's, or as about another poo.
    private static func bound(_ from: String, _ to: String, _ drop: String) -> Data { Data("poopalz.bowl.v1:\(from):\(to):\(drop)".utf8) }
}

/// Your key to what pals show you, and theirs to what you show them. The private half stays with the log's keys, in the
/// person's own keychain.
@MainActor @Observable
public final class InnerBowl {
    /// Your pals' keys, by account id. A pal without one has an app from before this.
    public private(set) var pals: [String: [String]] = [:]
    /// Whose this is.
    private var accountID: String?
    @ObservationIgnored private var opened: [String: ShownDetails?] = [:]
    @ObservationIgnored private let keys: any LogKeyStore
    @ObservationIgnored private let defaults: UserDefaults

    public init(keys: any LogKeyStore, defaults: UserDefaults) { (self.keys, self.defaults) = (keys, defaults) }

    /// Gets everybody's keys, and makes yours if this phone holds none of the ones pals have. `isHere` says whether they're
    /// still signed in.
    public func refresh(accountID: String, api: any LockedLogService, isHere: () -> Bool) async throws {
        let known = try await api.bowlKeys()
        guard isHere() else { return }
        if self.accountID != accountID { opened = [:] }
        // iCloud Keychain may have brought a key since.
        opened = opened.filter { $0.value != nil }
        (self.accountID, pals) = (accountID, known.pals)
        let held = try known.mine.contains { key in try publicKey(key).map { try keys.key(name(BowlSeal.keyID($0)), accountID: accountID) != nil } == true }
        guard !held else { return }
        let key = BowlSeal.Private()
        let id = BowlSeal.keyID(key.publicKey)
        try keys.save(key.rawRepresentation, keyID: name(id), accountID: accountID)
        defaults.set((defaults.stringArray(forKey: made(accountID)) ?? []) + [id], forKey: made(accountID))
        try await api.addBowlKey(key.publicKey.rawRepresentation.base64URL)
    }

    /// Whether refresh has worked for them since the app opened.
    public func isReady(for accountID: String) -> Bool { self.accountID == accountID }

    /// How a pal's poo went, if they've shown you.
    public func details(of item: FeedItem) -> ShownDetails? {
        guard let locked = item.details, !item.mine, let accountID else { return nil }
        let memory = item.id + (locked.values.min() ?? "")
        if let known = opened[memory] { return known }
        var found: ShownDetails?
        for (id, blob) in locked where found == nil {
            guard let bytes = try? keys.key(name(id), accountID: accountID), let key = try? BowlSeal.Private(rawRepresentation: bytes) else { continue }
            found = try? BowlSeal.open(blob, with: key, from: item.from.id, to: accountID, drop: item.id)
        }
        // All of it from a newer app.
        if found?.words.isEmpty == true { found = nil }
        opened[memory] = .some(found)
        return found
    }

    /// Locked for every phone of every one of these pals. A key that doesn't work is skipped, so it can't hold up the others.
    public func lock(_ details: ShownDetails, for ids: Set<String>, drop: String) -> [String: [String: String]] {
        guard let accountID else { return [:] }
        var all: [String: [String: String]] = [:]
        for id in ids {
            for key in (pals[id] ?? []).compactMap(publicKey) {
                guard let blob = try? BowlSeal.lock(details, for: key, from: accountID, to: id, drop: drop) else { continue }
                all[id, default: [:]][BowlSeal.keyID(key)] = blob
            }
        }
        return all
    }

    /// The account is gone.
    public func forget(accountID: String) {
        for id in defaults.stringArray(forKey: made(accountID)) ?? [] { try? keys.delete(name(id), accountID: accountID) }
        defaults.removeObject(forKey: made(accountID))
        if self.accountID == accountID { (self.accountID, pals, opened) = (nil, [:], [:]) }
    }

    private func publicKey(_ text: String) -> BowlSeal.Public? { Data(base64URL: text).flatMap { try? BowlSeal.Public(rawRepresentation: $0) } }
    private func name(_ keyID: String) -> String { "bowl.\(keyID)" }
    private func made(_ accountID: String) -> String { "poopalz.bowl.\(accountID)" }
}
