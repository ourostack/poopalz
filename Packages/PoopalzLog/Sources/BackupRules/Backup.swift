#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif
import Locks
import PoopalzRules

/// Brings one account's log and its locked backup together, by the rules in api/LOG-FORMAT.md.
/// It does nothing itself. It asks for one thing at a time, and each answer says how that went. Anything it can't be sure
/// of ends the job, so a backup it can't open, or doesn't know it can't, is never replaced.
public struct Backup {
    /// What this device remembers about the account's backup.
    public struct Memory: Codable, Equatable, Sendable {
        public var keyID: String?
        /// The last version it saw, whether or not it could open it. When that backup is gone, somebody stopped it.
        public var version: Int?
        public var off: Bool

        public init(keyID: String? = nil, version: Int? = nil, off: Bool = false) { (self.keyID, self.version, self.off) = (keyID, version, off) }
    }

    /// The log as the server keeps it.
    public struct Locked: Codable, Equatable, Sendable {
        public var version: Int
        public var keyId: String
        public var blob: String

        public init(version: Int, keyId: String, blob: String) { (self.version, self.keyId, self.blob) = (version, keyId, blob) }
    }

    public enum Job: Equatable, Sendable {
        case sync, turnOff, turnOn
        /// Swaps a backup this device can't open for its own log. `losing` is the version the person agreed to lose, and any other is left alone.
        case startOver(losing: Int)
    }

    /// One thing for the app to do.
    public enum Ask: Equatable, Sendable {
        case recall
        case remember(Memory)
        case readKey(id: String)
        case writeKey(id: String, Data)
        case random(count: Int)
        /// `GET /v1/log`
        case fetch
        /// `PUT /v1/log`, with `startOver` only when it's true
        case upload(blob: String, keyID: String, base: Int, startOver: Bool)
        /// `DELETE /v1/log?version=`
        case delete(version: Int)
        /// This is the log now: show it, and save it.
        case keep(GutLog)
    }

    /// How an ask went.
    public enum Answer: Equatable, Sendable {
        /// Saved, or deleted.
        case done
        /// Nil when nothing was ever remembered.
        case recalled(Memory?)
        /// Nil only when there surely is no such key. A key that can't be read right now is `failed`.
        case key(Data?)
        case random(Data)
        /// Nil when there's no backup.
        case fetched(Locked?)
        case uploaded(version: Int)
        /// The server's 409: it isn't that version any more.
        case changed
        case failed(String)
    }

    public enum Ending: Equatable, Sendable {
        /// `again` when the log changed while it was being saved, so there's more to save.
        case saved(again: Bool)
        case off
        /// There's a backup, and this device doesn't have its key.
        case needsKey(version: Int)
        /// A newer app wrote the backup.
        case needsUpdate
        /// Ready for a sync: backup was just turned on, or started over.
        case ready
        /// Another device saved this version after the person was asked about losing the one before it. Nothing was replaced.
        case newer(version: Int)
        /// Somebody stopped the backup after the person was asked about replacing it.
        case stopped
        /// Nobody is signed in any more.
        case signedOut
        case failed(String)
    }

    public enum Next: Equatable, Sendable {
        case ask(Ask)
        case finished(Ending)
    }

    private enum Step {
        case recalling, fetching, noticing(Locked), readingKey(Locked), readingFirstKey, makingKey, savingKey(Data), rememberingKey
        case uploading(GutLog, keyID: String), rememberingUpload(GutLog), keeping(again: Bool)
        case deleting, ending(Ending)
        /// Starting over: what went wrong, while it looks at what the server has now.
        case checking(keyID: String, wasRefused: Bool, problem: String), checkingKey(Locked, wasRefused: Bool, problem: String)
    }

    public let job: Job
    private let accountID: String
    private var step = Step.recalling
    private var memory = Memory()
    private var remote: Locked?
    private var key = Data()
    private var tries = 0

    /// Do one job for an account at a time, the next once this one has finished. The first thing to do is `recall`.
    public init(_ job: Job, accountID: String) { (self.job, self.accountID) = (job, accountID) }

    /// `log` is the log as it is now, since a drop may have been added while it was waiting, or nil once they've signed out.
    public mutating func hear(_ answer: Answer, log: GutLog?) -> Next {
        guard let log else { return .finished(.signedOut) }
        switch (step, answer) {
        case (.recalling, .recalled(let known)):
            memory = known ?? Memory()
            switch job {
            case .turnOn:
                memory = Memory()
                return remember(then: .ending(.ready))
            case .sync where memory.off: return .finished(.off)
            case .startOver where memory.off: return .finished(.stopped)
            default: return fetch()
            }
        case (.fetching, .fetched(let found)):
            remote = found
            guard let found else { return gone() }
            if job == .turnOff {
                step = .deleting
                return .ask(.delete(version: found.version))
            }
            guard job == .sync, found.version != memory.version else { return readKey(found) }
            memory.version = found.version
            return remember(then: .noticing(found))
        case (.noticing(let found), .done): return readKey(found)
        case (.readingKey(let found), .key(let held)): return heard(held, for: found, log)
        case (.readingFirstKey, .key(let held)):
            // One made before a first backup that failed is used again.
            guard let held, held.count == 32, LogLock.keyID(held) == memory.keyID else { return makeKey() }
            key = held
            return upload(log)
        case (.makingKey, .random(let bytes)) where bytes.count == 32:
            step = .savingKey(bytes)
            return .ask(.writeKey(id: LogLock.keyID(bytes), bytes))
        case (.savingKey(let bytes), .done):
            // Nothing is locked with a key that isn't kept.
            key = bytes
            if case .startOver = job { memory.version = remote?.version } else { memory.keyID = LogLock.keyID(bytes) }
            return remember(then: .rememberingKey)
        case (.rememberingKey, .done): return upload(log)
        case (.uploading(let sent, let keyID), .uploaded(let version)):
            (memory.keyID, memory.version) = (keyID, version)
            return remember(then: .rememberingUpload(sent))
        case (.uploading, .changed):
            if case .startOver = job { return check(wasRefused: true, "") }
            return fetch()
        case (.uploading, .failed(let problem)):
            guard case .startOver = job else { return .finished(.failed(problem)) }
            return check(wasRefused: false, problem)
        case (.rememberingUpload(let sent), .done): return keep(GutLog.merging(phone: log, server: sent), sent)
        case (.keeping(let again), .done): return .finished(.saved(again: again))
        case (.deleting, .done): return gone()
        case (.deleting, .changed): return fetch()
        case (.ending(let ending), .done): return .finished(ending)
        case (.checking(let keyID, let wasRefused, let problem), .fetched(let found)):
            remote = found
            guard let found else { return gone() }
            if found.keyId == keyID {
                // It landed after all. Only its answer was lost.
                (memory.keyID, memory.version) = (keyID, found.version)
                return remember(then: .ending(.ready))
            }
            step = .checkingKey(found, wasRefused: wasRefused, problem: problem)
            return .ask(.readKey(id: found.keyId))
        case (.checkingKey(let found, let wasRefused, let problem), .key(let held)):
            if held != nil { return .finished(.ready) }
            return .finished(wasRefused ? .newer(version: found.version) : .failed(problem))
        case (_, .failed(let problem)): return .finished(.failed(problem))
        default: return .finished(.failed("Something answered out of turn."))
        }
    }

    private mutating func fetch() -> Next {
        tries += 1
        guard tries <= 5 else { return .finished(.failed("Your other phone keeps saving. We'll try again soon.")) }
        step = .fetching
        return .ask(.fetch)
    }

    private mutating func remember(then next: Step) -> Next {
        step = next
        return .ask(.remember(memory))
    }

    private mutating func readKey(_ found: Locked) -> Next {
        step = .readingKey(found)
        return .ask(.readKey(id: found.keyId))
    }

    private mutating func makeKey() -> Next {
        step = .makingKey
        return .ask(.random(count: 32))
    }

    /// The server has no backup.
    private mutating func gone() -> Next {
        // Another device turned backup off. It stays off until it's turned on again.
        if job != .turnOff, memory.version == nil {
            guard job == .sync else { return .finished(.ready) }
            guard let keyID = memory.keyID else { return makeKey() }
            step = .readingFirstKey
            return .ask(.readKey(id: keyID))
        }
        memory = Memory(off: true)
        if case .startOver = job { return remember(then: .ending(.stopped)) }
        return remember(then: .ending(.off))
    }

    /// The key to a backup, or nil if this device doesn't have it.
    private mutating func heard(_ held: Data?, for found: Locked, _ log: GutLog) -> Next {
        if case .startOver(let losing) = job {
            // It can be opened after all, so nothing is lost and the next sync opens it.
            if held != nil { return .finished(.ready) }
            return found.version == losing ? makeKey() : .finished(.newer(version: found.version))
        }
        guard let held else { return .finished(.needsKey(version: found.version)) }
        let server: GutLog
        do {
            var reader = LogReader([UInt8](try LogLock.open(found.blob, key: held, accountID: accountID)))
            while !reader.step(.max) {}
            server = try reader.get()
        } catch is LogLock.TooNew { return .finished(.needsUpdate) } catch { return .finished(.failed("The backup didn't open.")) }
        key = held
        let merged = GutLog.merging(phone: log, server: server)
        guard merged == server else { return upload(merged) }
        guard memory.keyID != found.keyId else { return keep(merged, merged) }
        memory.keyID = found.keyId
        return remember(then: .rememberingUpload(merged))
    }

    private mutating func upload(_ log: GutLog) -> Next {
        var writer = LogWriter(log)
        while !writer.step(.max) {}
        guard !writer.failed, let blob = try? LogLock.lock(Data(writer.bytes), kinds: log.kinds, key: key, accountID: accountID) else { return .finished(.failed("The log couldn't be locked.")) }
        let keyID = LogLock.keyID(key), startsOver = job != .sync
        step = .uploading(log, keyID: keyID)
        return .ask(.upload(blob: blob, keyID: keyID, base: remote?.version ?? 0, startOver: startsOver))
    }

    private mutating func keep(_ log: GutLog, _ sent: GutLog) -> Next {
        step = .keeping(again: log != sent)
        return .ask(.keep(log))
    }

    private mutating func check(wasRefused: Bool, _ problem: String) -> Next {
        step = .checking(keyID: LogLock.keyID(key), wasRefused: wasRefused, problem: problem)
        return .ask(.fetch)
    }
}
