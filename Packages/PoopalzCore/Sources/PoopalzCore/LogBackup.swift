import CryptoKit
import Foundation
import Observation

/// The gut log as the server keeps it: it can't be read there.
public struct LockedLog: Codable, Sendable, Equatable {
    public var version: Int
    public var keyId: String
    public var blob: String

    public init(version: Int, keyId: String, blob: String) {
        self.version = version
        self.keyId = keyId
        self.blob = blob
    }
}

/// Locks and opens the gut log. api/LOG-FORMAT.md is the format, and the Android app shares it.
public enum LogSeal {
    /// A newer app wrote it. Never replace it.
    public struct TooNew: Error {}
    private static let format: UInt8 = 1

    public static func keyID(_ key: SymmetricKey) -> String {
        let bytes = key.withUnsafeBytes { Data($0) }
        return SHA256.hash(data: bytes).prefix(8).map { String(format: "%02x", $0) }.joined()
    }

    static func lock(_ log: GutLog, key: SymmetricKey, accountID: String) throws -> String {
        let packed = try (JSONEncoder.poopalz.encode(log) as NSData).compressed(using: .zlib) as Data
        let box = try AES.GCM.seal(packed, using: key, authenticating: bound(to: accountID))
        return (Data([format]) + box.combined!).base64URL
    }

    static func open(_ blob: String, key: SymmetricKey, accountID: String) throws -> GutLog {
        guard let bytes = Data(base64URL: blob), bytes.first == format else { throw TooNew() }
        let packed = try AES.GCM.open(AES.GCM.SealedBox(combined: bytes.dropFirst()), using: key, authenticating: bound(to: accountID))
        return try JSONDecoder.poopalz.decode(GutLog.self, from: (packed as NSData).decompressed(using: .zlib) as Data)
    }

    /// One account's log never opens as another's.
    private static func bound(to accountID: String) -> Data { Data("poopalz.log.v1:\(accountID)".utf8) }
}

/// Where the log's key lives: the person's own keychain, which iCloud Keychain carries to their next phone.
public protocol LogKeyStore: Sendable {
    func key(_ keyID: String, accountID: String) throws -> Data?
    func save(_ key: Data, keyID: String, accountID: String) throws
    func delete(_ keyID: String, accountID: String) throws
}

/// Keeps a locked copy of the gut log on the server, so it's there on your next phone. Only your phones hold the key.
@MainActor @Observable
public final class LogBackup {
    public enum Status: Equatable, Sendable {
        case idle, saved, off
        /// There's a backup, and this phone doesn't have its key yet.
        case needsKey
        /// A newer app wrote the backup.
        case needsUpdate
        case failed(String)
    }

    public private(set) var status = Status.idle

    /// What this phone remembers about one account's backup.
    private struct Memory: Codable {
        var keyID: String?
        var version: Int?
        var off = false
    }

    private let api: any PoopalzService
    private let keys: any LogKeyStore
    private let defaults: UserDefaults
    /// Whose backup `status` is about.
    private var current: String?
    private var running = false
    private var again = false

    public init(api: any PoopalzService, keys: any LogKeyStore, defaults: UserDefaults) {
        self.api = api
        self.keys = keys
        self.defaults = defaults
    }

    public func isOff(accountID: String) -> Bool { memory(accountID).off }

    /// Brings this phone's log and the backup together. `log` is read again after the network, since you may have logged
    /// a drop meanwhile.
    public func sync(accountID: String, log: () -> GutLog, adopt: (GutLog) -> Void) async {
        current = accountID
        guard !memory(accountID).off else { return status = .off }
        guard !running else { return again = true }
        running = true
        defer { running = false }
        repeat {
            again = false
            do { status = try await syncOnce(accountID, log, adopt) } catch { status = .failed(error.localizedDescription) }
        } while again && status == .saved
    }

    private func syncOnce(_ accountID: String, _ log: () -> GutLog, _ adopt: (GutLog) -> Void) async throws -> Status {
        for _ in 0..<5 {
            var memory = memory(accountID)
            let remote = try await api.backedUpLog()
            if remote == nil, memory.version != nil {
                // Another phone turned backup off. It stays off until you turn it on again.
                remember(Memory(off: true), accountID)
                return .off
            }
            let key: SymmetricKey
            var toSave = log()
            if let remote {
                guard let held = try keys.key(remote.keyId, accountID: accountID) else { return .needsKey }
                key = SymmetricKey(data: held)
                let server: GutLog
                do { server = try LogSeal.open(remote.blob, key: key, accountID: accountID) } catch is LogSeal.TooNew { return .needsUpdate }
                toSave = GutLog.merging(phone: toSave, server: server)
                (memory.keyID, memory.version) = (remote.keyId, remote.version)
                if toSave == server {
                    remember(memory, accountID)
                    adopt(toSave)
                    return .saved
                }
            } else {
                key = try firstKey(&memory, accountID)
            }
            let blob = try LogSeal.lock(toSave, key: key, accountID: accountID)
            do {
                memory.version = try await api.backUpLog(blob, keyID: LogSeal.keyID(key), base: remote?.version ?? 0)
            } catch PoopalzServiceError.api(409, _, _) { continue }
            remember(memory, accountID)
            let now = GutLog.merging(phone: log(), server: toSave)
            adopt(now)
            if now != toSave { again = true }
            return .saved
        }
        return .failed("Your other phone keeps saving. We'll try again soon.")
    }

    /// The key is saved before anything is locked with it. One made before a failed first backup is used again.
    private func firstKey(_ memory: inout Memory, _ accountID: String) throws -> SymmetricKey {
        if let keyID = memory.keyID, let held = try keys.key(keyID, accountID: accountID) { return SymmetricKey(data: held) }
        let key = SymmetricKey(size: .bits256)
        memory.keyID = LogSeal.keyID(key)
        try keys.save(key.withUnsafeBytes { Data($0) }, keyID: memory.keyID!, accountID: accountID)
        remember(memory, accountID)
        return key
    }

    /// Deletes the backup and stops. Your phones keep their logs.
    public func turnOff(accountID: String) async throws {
        if let remote = try await api.backedUpLog() { try await api.deleteBackedUpLog(version: remote.version) }
        remember(Memory(off: true), accountID)
        status = .off
    }

    /// Forgets what came before, so the next sync starts afresh. `droppingBackup` deletes a backup this phone can't open.
    public func turnOn(accountID: String, droppingBackup: Bool = false) async throws {
        if droppingBackup, let remote = try await api.backedUpLog() { try await api.deleteBackedUpLog(version: remote.version) }
        remember(Memory(), accountID)
        status = .idle
    }

    /// This account's key, to carry to a phone that iCloud Keychain doesn't reach.
    public func keyToCopy(accountID: String) -> String? {
        memory(accountID).keyID.flatMap { try? keys.key($0, accountID: accountID) }?.base64URL
    }

    /// Takes a key copied from your other phone. False when it isn't one.
    public func paste(_ key: String, accountID: String) throws -> Bool {
        guard let bytes = Data(base64URL: key.trimmingCharacters(in: .whitespacesAndNewlines)), bytes.count == 32 else { return false }
        try keys.save(bytes, keyID: LogSeal.keyID(SymmetricKey(data: bytes)), accountID: accountID)
        return true
    }

    /// Everyone whose backup this phone remembers something about.
    public var remembered: [String] {
        defaults.dictionaryRepresentation().keys.filter { $0.hasPrefix(Self.name("")) }.map { String($0.dropFirst(Self.name("").count)) }
    }

    /// The account is gone, and its backup with it.
    public func forget(accountID: String) {
        if let keyID = memory(accountID).keyID { try? keys.delete(keyID, accountID: accountID) }
        defaults.removeObject(forKey: Self.name(accountID))
        if current == accountID { status = .idle }
    }

    private static func name(_ accountID: String) -> String { "poopalz.backup.\(accountID)" }

    private func memory(_ accountID: String) -> Memory {
        defaults.data(forKey: Self.name(accountID)).flatMap { try? JSONDecoder().decode(Memory.self, from: $0) } ?? Memory()
    }

    private func remember(_ memory: Memory, _ accountID: String) {
        defaults.set(try? JSONEncoder().encode(memory), forKey: Self.name(accountID))
    }
}

/// Keys kept in memory, for tests and the fake.
public final class MemoryLogKeyStore: LogKeyStore, @unchecked Sendable {
    private let lock = NSLock()
    private var keys: [String: Data] = [:]

    public init() {}

    public func key(_ keyID: String, accountID: String) -> Data? { lock.withLock { keys["\(accountID).\(keyID)"] } }
    public func save(_ key: Data, keyID: String, accountID: String) { lock.withLock { keys["\(accountID).\(keyID)"] = key } }
    public func delete(_ keyID: String, accountID: String) { lock.withLock { keys["\(accountID).\(keyID)"] = nil } }
}

extension Data {
    var base64URL: String {
        base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }

    init?(base64URL text: String) {
        let plain = text.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        self.init(base64Encoded: plain + String(repeating: "=", count: (4 - plain.count % 4) % 4))
    }
}
