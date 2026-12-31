import Foundation
@testable import Locks
import Testing

/// The examples every platform's tests open, from api/test/log-vectors.json.
struct Examples: Decodable {
    struct Seal: Decodable { var accountId, key, keyId, plaintext, blob: String }
    var seal: Seal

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

    // PROBE: prints what goes in the shared examples, and times a long log.
    @Test func probe() throws {
        #if os(WASI)
        let by = "web"
        #elseif os(Android)
        let by = "android"
        #elseif canImport(CryptoKit)
        let by = "iphone"
        #else
        let by = "linux"
        #endif
        let me = Data((1...32).map { UInt8($0) })
        print("PROBE \(by) log", try LogLock.lock(Data(example.plaintext.utf8), kinds: ["perfect"], key: key, accountID: example.accountId))
        print("PROBE \(by) bowl", try BowlLock.lock(Data(#"{"ate":["spicy"],"bristol":6,"notices":["bloating"]}"#.utf8), for: BowlLock.publicKey(of: me), from: "ari", to: "sam", drop: "d1"))
        let long = Data(("[" + (0..<1500).map { #"{"at":"2026-12-22T08:00:00.\#($0 % 1000)Z","id":"\#(UUID().uuidString)","notices":["bloating"],"type":"perfect","bristol":\#($0 % 7 + 1)}"# }.joined(separator: ",") + "]").utf8)
        let start = Date()
        let blob = try LogLock.lock(long, kinds: ["perfect"], key: key, accountID: "a")
        let middle = Date()
        _ = try LogLock.open(blob, key: key, accountID: "a")
        print("PROBE \(by) 1500 entries: \(long.count) bytes, blob \(blob.count), lock \(middle.timeIntervalSince(start) * 1000) ms, open \(Date().timeIntervalSince(middle) * 1000) ms")
    }
}
