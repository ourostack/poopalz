import Foundation
@testable import Locks
import PoopalzRules
import Testing

/// The examples every platform's tests open, from api/test/log-vectors.json.
struct Examples: Decodable {
    struct Seal: Decodable { var accountId, key, keyId, plaintext, blob: String }
    struct Bowl: Decodable { var key, from, to, drop, plaintext: String }
    /// The same log and details, locked somewhere else.
    struct Locked: Decodable { var by, log, bowl: String }
    var seal: Seal
    var bowl: Bowl
    var locked: [Locked]

    static let file: Data = {
        let here = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../../../api/test/log-vectors.json").path
        let file = ProcessInfo.processInfo.environment["LOG_VECTORS"] ?? here
        return try! Data(contentsOf: URL(fileURLWithPath: file))
    }()
    static let shared = try! JSONDecoder().decode(Examples.self, from: file)
}

@Suite struct LocksTests {
    let example = Examples.shared.seal
    var key: Data { Data(base64URL: example.key)! }
    let first: Set<String> = ["perfect"]
    let log = Data(#"{"entries":[]}"#.utf8)

    @Test func opensTheSharedExample() throws {
        #expect(LogLock.keyID(key) == example.keyId)
        #expect(try LogLock.open(example.blob, key: key, accountID: example.accountId) == Data(example.plaintext.utf8))
    }

    @Test(arguments: Examples.shared.locked.indices) func opensWhatEachPlatformLocked(_ index: Int) throws {
        let (made, bowl) = (Examples.shared.locked[index], Examples.shared.bowl)
        // An iPhone writes a log's fields in any order, so it's the log that has to match, read as the backup reads it.
        func read(_ json: Data) throws -> GutLog {
            var reader = LogReader([UInt8](json))
            while !reader.step(1000) {}
            return try reader.get()
        }
        #expect(try read(LogLock.open(made.log, key: key, accountID: example.accountId)) == read(Data(example.plaintext.utf8)), "\(made.by)")
        let details = try BowlLock.open(made.bowl, key: #require(Data(base64URL: bowl.key)), from: bowl.from, to: bowl.to, drop: bowl.drop)
        #expect(details.starts(with: Data(bowl.plaintext.utf8)), "\(made.by)")
    }

    @Test(arguments: [1, 70_000]) func opensWhatItLocked(_ count: Int) throws {
        let log = Data((0..<count).map { UInt8(truncatingIfNeeded: $0 &* $0 >> 3) })
        #expect(try LogLock.open(LogLock.lock(log, kinds: first, key: key, accountID: "a"), key: key, accountID: "a") == log)
    }

    @Test func aLogLocksDifferentlyEachTime() throws {
        #expect(try LogLock.lock(log, kinds: first, key: key, accountID: "a") != LogLock.lock(log, kinds: first, key: key, accountID: "a"))
    }

    @Test func refusesAChangedByteAnotherAccountAndAnotherKey() throws {
        #expect(throws: (any Error).self) { try LogLock.open(example.blob, key: key, accountID: "someone-else") }
        #expect(throws: (any Error).self) { try LogLock.open(example.blob, key: Data(repeating: 7, count: 32), accountID: example.accountId) }
        let bytes = try #require(Data(base64URL: example.blob))
        for place in 1..<bytes.count {
            var changed = bytes
            changed[place] ^= 1
            #expect(throws: (any Error).self) { try LogLock.open(changed.base64URL, key: key, accountID: example.accountId) }
        }
        #expect(throws: (any Error).self) { try LogLock.open(bytes.prefix(20).base64URL, key: key, accountID: example.accountId) }
    }

    @Test func aBackupFromANewerAppSaysSo() throws {
        #expect(throws: LogLock.TooNew.self) { try LogLock.open("Aw" + example.blob.dropFirst(2), key: key, accountID: example.accountId) }
    }

    /// The first app can't read a log with a brick in it, so that log says to update.
    @Test func onlyALogWithANewerKindNeedsAnUpdate() throws {
        #expect(try Data(base64URL: LogLock.lock(log, kinds: ["perfect", "goodOl"], key: key, accountID: "a"))?.first == 1)
        for kind in ["brick", "fromTheFuture"] {
            #expect(try Data(base64URL: LogLock.lock(log, kinds: ["perfect", kind], key: key, accountID: "a"))?.first == 2)
        }
    }

    @Test func onlyThatPalOpensThatPoo() throws {
        let (sams, kims) = (BowlLock.newKey(), BowlLock.newKey())
        let details = Data(#"{"bristol":6}"#.utf8)
        let blob = try BowlLock.lock(details, for: BowlLock.publicKey(of: sams), from: "ari", to: "sam", drop: "d1")
        #expect(try BowlLock.open(blob, key: sams, from: "ari", to: "sam", drop: "d1").starts(with: details))
        #expect(throws: (any Error).self) { try BowlLock.open(blob, key: kims, from: "ari", to: "sam", drop: "d1") }
        #expect(throws: (any Error).self) { try BowlLock.open(blob, key: sams, from: "ari", to: "sam", drop: "d2") }
        #expect(throws: (any Error).self) { try BowlLock.open(blob, key: sams, from: "kim", to: "sam", drop: "d1") }
        #expect(try BowlLock.lock(details + details, for: BowlLock.publicKey(of: sams), from: "ari", to: "sam", drop: "d1").count == blob.count, "Its length says nothing")
    }
}
