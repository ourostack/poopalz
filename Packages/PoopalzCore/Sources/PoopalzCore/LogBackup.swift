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
    /// The first app only reads `original`, and can't read a log with any other kind in it. So `anyKind` tells it to ask for an update.
    private enum Format { static let original: UInt8 = 1, anyKind: UInt8 = 2 }
    private static let originalKinds: Set<String> = [
        "warning", "gassy", "baby", "perfect", "watery", "coffee", "pizza", "beer", "stanky", "giant", "spicy", "explosive", "goodOl",
    ]

    public static func keyID(_ key: SymmetricKey) -> String {
        let bytes = key.withUnsafeBytes { Data($0) }
        return SHA256.hash(data: bytes).prefix(8).map { String(format: "%02x", $0) }.joined()
    }

    static func lock(_ log: GutLog, key: SymmetricKey, accountID: String) throws -> String {
        let packed = try (JSONEncoder.poopalz.encode(log) as NSData).compressed(using: .zlib) as Data
        let box = try AES.GCM.seal(packed, using: key, authenticating: bound(to: accountID))
        let format = log.entries.allSatisfy { originalKinds.contains($0.kind) } ? Format.original : Format.anyKind
        return (Data([format]) + box.combined!).base64URL
    }

    static func open(_ blob: String, key: SymmetricKey, accountID: String) throws -> GutLog {
        guard let bytes = Data(base64URL: blob), let format = bytes.first, format == Format.original || format == Format.anyKind else { throw TooNew() }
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
        /// The version starting over asked to delete, until we know if it went.
        var deleting: Int?
        /// When saving started to fail. Nil while it works.
        var failingSince: Date?
    }

    private let api: any PoopalzService
    private let keys: any LogKeyStore
    private let defaults: UserDefaults
    private let now: () -> Date
    /// Whose backup `status` is about.
    private var current: String?
    /// The one going now.
    private var run: Run?
    /// Whose delete is on its way, so a backup that is still there may be about to go.
    private var startingOver: String?

    public init(api: any PoopalzService, keys: any LogKeyStore, defaults: UserDefaults, now: @escaping () -> Date = { .now }) {
        self.api = api
        self.now = now
        self.keys = keys
        self.defaults = defaults
    }

    public func isOff(accountID: String) -> Bool { memory(accountID).off }

    /// What's worth saying outside Settings.
    public enum Trouble: Equatable, Sendable { case needsKey, needsUpdate, notSaving }

    /// A save that fails now and then sorts itself out, so that's only trouble after a day of it.
    public func trouble(accountID: String) -> Trouble? {
        switch status {
        case .idle, .saved, .off: nil
        case .needsKey: .needsKey
        case .needsUpdate: .needsUpdate
        case .failed: memory(accountID).failingSince.map { now().timeIntervalSince($0) >= 86_400 } == true ? .notSaving : nil
        }
    }

    /// One go at bringing a log and its backup together. It keeps to the account it started with, whoever signs in later.
    @MainActor private final class Run {
        let accountID: String
        let api: any LockedLogService
        /// The log as it is now, or nil once the person has signed out.
        let log: () -> GutLog?
        let adopt: (GutLog) -> Void
        var again = false
        /// Those who asked for a sync while this one was going.
        var waiting: [CheckedContinuation<Void, Never>] = []

        init(_ accountID: String, _ api: any LockedLogService, log: @escaping () -> GutLog?, adopt: @escaping (GutLog) -> Void) {
            (self.accountID, self.api, self.log, self.adopt) = (accountID, api, log, adopt)
        }
    }

    /// Brings this phone's log and the backup together. `log` is read again after the network, since you may have logged
    /// a drop meanwhile. It gives nil once `accountID` has signed out, even if they're back since: then this stops.
    /// Asked while one is going, it has that one go round again and returns when it's done, so `status` can be read then.
    public func sync(accountID: String, log: @escaping () -> GutLog?, adopt: @escaping (GutLog) -> Void) async {
        show(accountID)
        guard !memory(accountID).off else { return status = .off }
        if let run, run.accountID == accountID, run.log() != nil {
            run.again = true
            return await withCheckedContinuation { run.waiting.append($0) }
        }
        let mine = Run(accountID, api.lockedLogOfThisSession(), log: log, adopt: adopt)
        run = mine
        defer {
            if run === mine { run = nil }
            mine.waiting.forEach { $0.resume() }
        }
        repeat {
            mine.again = false
            let result: Status?
            do { result = try await syncOnce(mine) } catch { result = .failed(error.localizedDescription) }
            guard let result, run === mine, mine.log() != nil else { return }
            noteFailing(result, accountID)
            status = result
            // Without the key, the answer may be about a backup that starting over has deleted since.
        } while mine.again && (status == .saved || status == .needsKey)
    }

    private func noteFailing(_ result: Status, _ accountID: String) {
        var memory = memory(accountID)
        let since: Date? = if case .failed = result { memory.failingSince ?? now() } else { nil }
        guard since != memory.failingSince else { return }
        memory.failingSince = since
        remember(memory, accountID)
    }

    /// Makes `status` about this account.
    private func show(_ accountID: String) {
        if current != accountID { status = .idle }
        current = accountID
    }

    /// Nil when the person signed out on the way.
    private func syncOnce(_ run: Run) async throws -> Status? {
        let accountID = run.accountID
        for _ in 0..<5 {
            let asked = startingOver == accountID ? nil : memory(accountID).deleting
            let remote = try await run.api.backedUpLog()
            guard var toSave = run.log() else { return nil }
            // Read after the answer: it may have been turned off meanwhile.
            var memory = memory(accountID)
            guard !memory.off else { return .off }
            if remote == nil, memory.deleting != nil {
                // Starting over deleted it, and we never heard.
                memory = Memory(failingSince: memory.failingSince)
                remember(memory, accountID)
            } else if remote != nil, asked != nil, asked == memory.deleting {
                // It's still there after we asked, so it wasn't deleted.
                memory.deleting = nil
                remember(memory, accountID)
            }
            if remote == nil, memory.version != nil {
                // Another phone turned backup off. It stays off until you turn it on again.
                remember(Memory(off: true), accountID)
                return .off
            }
            let key: SymmetricKey
            if let remote {
                guard let held = try keys.key(remote.keyId, accountID: accountID) else { return .needsKey }
                key = SymmetricKey(data: held)
                let server: GutLog
                do { server = try LogSeal.open(remote.blob, key: key, accountID: accountID) } catch is LogSeal.TooNew { return .needsUpdate }
                toSave = GutLog.merging(phone: toSave, server: server)
                (memory.keyID, memory.version) = (remote.keyId, remote.version)
                if toSave == server {
                    remember(memory, accountID)
                    run.adopt(toSave)
                    return .saved
                }
            } else {
                key = try firstKey(&memory, accountID)
            }
            let blob = try LogSeal.lock(toSave, key: key, accountID: accountID)
            do {
                memory.version = try await run.api.backUpLog(blob, keyID: LogSeal.keyID(key), base: remote?.version ?? 0)
            } catch PoopalzServiceError.api(409, _, _) { continue }
            let latest = run.log()
            // It was turned off while this was on its way, so what just landed goes too.
            if self.memory(accountID).off {
                try await run.api.deleteBackedUpLog(version: memory.version!)
                return .off
            }
            // Saved for them even if they've signed out since, unless what this phone knew has been erased.
            if latest != nil || self.memory(accountID).keyID == memory.keyID { remember(memory, accountID) }
            guard let latest else { return nil }
            let now = GutLog.merging(phone: latest, server: toSave)
            run.adopt(now)
            if now != toSave { run.again = true }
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

    /// Deletes the backup and stops. Your phones keep their logs. Like a sync, it keeps to the account it started with.
    public func turnOff(accountID: String) async throws {
        show(accountID)
        try await deleteBackup()
        remember(Memory(off: true), accountID)
        if current == accountID { status = .off }
    }

    /// Forgets what came before, so the next sync starts afresh. `droppingBackup` deletes a backup this phone can't open.
    public func turnOn(accountID: String, droppingBackup: Bool = false) async throws {
        show(accountID)
        if droppingBackup { try await startOver(accountID) }
        remember(Memory(), accountID)
        if current == accountID { status = .idle }
    }

    /// Deletes the backup. If the answer gets lost, it looks whether the backup went, and if it can't, the next sync does. Otherwise
    /// a missing backup would read as another phone turning it off.
    private func startOver(_ accountID: String) async throws {
        let api = api.lockedLogOfThisSession()
        guard let remote = try await api.backedUpLog() else { return }
        func note(_ version: Int?) {
            var memory = memory(accountID)
            memory.deleting = version
            remember(memory, accountID)
        }
        startingOver = accountID
        defer { startingOver = nil }
        note(remote.version)
        do { try await api.deleteBackedUpLog(version: remote.version) } catch {
            if case PoopalzServiceError.api(409, _, _) = error {
                note(nil)
                throw error
            }
            let left: LockedLog?
            do { left = try await api.backedUpLog() } catch let unheard {
                note(remote.version)
                throw unheard
            }
            guard left != nil else { return }
            note(nil)
            throw error
        }
    }

    private func deleteBackup() async throws {
        let api = api.lockedLogOfThisSession()
        guard let remote = try await api.backedUpLog() else { return }
        try await api.deleteBackedUpLog(version: remote.version)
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
