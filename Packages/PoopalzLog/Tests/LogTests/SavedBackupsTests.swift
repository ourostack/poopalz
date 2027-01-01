import Foundation
@testable import Locks
import Testing

/// Any JSON, so a log is compared with nothing left out. The app keeps a list of words in no order, so those are sorted.
enum JSON: Decodable, Equatable {
    case object([String: JSON]), list([JSON]), text(String), flag(Bool), number(Double), null

    init(from decoder: any Decoder) throws {
        let value = try decoder.singleValueContainer()
        if let text = try? value.decode(String.self) { self = .text(text) }
        else if let object = try? value.decode([String: JSON].self) { self = .object(object) }
        else if let list = try? value.decode([JSON].self) { self = .list(list.allSatisfy { $0.text != nil } ? list.sorted { $0.text! < $1.text! } : list) }
        else if let flag = try? value.decode(Bool.self) { self = .flag(flag) }
        else if let number = try? value.decode(Double.self) { self = .number(number) }
        else if value.decodeNil() { self = .null }
        else { throw DecodingError.dataCorruptedError(in: value, debugDescription: "This isn't JSON") }
    }

    init(_ data: Data) throws { self = try JSONDecoder().decode(JSON.self, from: data) }

    subscript(_ name: String) -> JSON? { if case .object(let all) = self { all[name] } else { nil } }
    var items: [JSON] { if case .list(let all) = self { all } else { [] } }
    var text: String? { if case .text(let text) = self { text } else { nil } }
}

/// A made-up person's backup, as a released iPhone app locked it, with the key from that phone's Keychain. From pages/saved.
struct SavedBackup: CustomTestStringConvertible {
    private struct Locked: Decodable { var keyId, blob: String }
    private struct Item: Decodable { var account, data: String }

    let set, account, keyID, blob: String
    let key: Data
    let files: URL
    var testDescription: String { "\(set) \(account)" }

    /// What the phone itself had. Nothing, if that was damaged.
    var onThePhone: JSON? {
        let own = files.appendingPathComponent("gut-log-\(account).json"), first = files.appendingPathComponent("gut-log.json")
        return try? JSON(Data(contentsOf: FileManager.default.fileExists(atPath: own.path) ? own : first))
    }

    static let all: [SavedBackup] = {
        let here = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../../../pages/saved").path
        let saved = URL(fileURLWithPath: ProcessInfo.processInfo.environment["SAVED_SETS"] ?? here)
        func names(in folder: URL) -> [String] { try! FileManager.default.contentsOfDirectory(atPath: folder.path).filter { !$0.hasPrefix(".") }.sorted() }
        func read<T: Decodable>(_ file: URL) -> T { try! JSONDecoder().decode(T.self, from: Data(contentsOf: file)) }
        return names(in: saved).flatMap { build in
            names(in: saved.appendingPathComponent(build)).flatMap { set in
                let place = saved.appendingPathComponent(build).appendingPathComponent(set)
                let backups: [String: Locked] = read(place.appendingPathComponent("backups.json"))
                let keychain: [Item] = read(place.appendingPathComponent("keychain.json"))
                return backups.sorted { $0.key < $1.key }.map { account, locked in
                    let key = keychain.first { $0.account == "\(account).\(locked.keyId)" }!
                    return SavedBackup(set: "\(build)/\(set)", account: account, keyID: locked.keyId, blob: locked.blob, key: Data(base64Encoded: key.data)!, files: place.appendingPathComponent("files"))
                }
            }
        }
    }()
}

@Suite struct SavedBackupsTests {
    @Test func hasEverySetWithABackup() {
        let kinds = Set(SavedBackup.all.map { $0.set.split(separator: "/").last! })
        #expect(kinds == ["long-log", "damaged-log", "damaged-log-moved-aside", "unsent-drops", "two-accounts", "signed-out"])
    }

    @Test(arguments: SavedBackup.all) func opensWhatTheReleasedAppLocked(_ saved: SavedBackup) throws {
        #expect(LogLock.keyID(saved.key) == saved.keyID)
        let log = try LogLock.open(saved.blob, key: saved.key, accountID: saved.account)
        let entries = try #require(JSON(log)["entries"]).items
        // Most sets were backed up before the first poo. The long one has to have something in it.
        if saved.set.hasSuffix("/long-log") { #expect(entries.count > 1000) }
        let phone = Dictionary(uniqueKeysWithValues: (saved.onThePhone?["entries"]?.items ?? []).map { ($0["id"]?.text, $0) })
        #expect(entries.allSatisfy { phone[$0["id"]?.text] == $0 }, "The backup isn't what the phone had")

        let kinds = Set(entries.compactMap { $0["type"]?.text })
        let again = try LogLock.lock(log, kinds: kinds, key: saved.key, accountID: saved.account)
        #expect(Data(base64URL: again)?.first == Data(base64URL: saved.blob)?.first, "It says the same about which apps can read it")
        #expect(try LogLock.open(again, key: saved.key, accountID: saved.account) == log)
        #if canImport(PoopalzCore)
        #expect(try TodaysApp.opensTheSame(again, saved.blob, key: saved.key, accountID: saved.account), "Today's app can't open what this locked")
        #endif
    }

    @Test(arguments: SavedBackup.all) func refusesAChangedByteAndAnotherAccount(_ saved: SavedBackup) throws {
        #expect(throws: (any Error).self) { try LogLock.open(saved.blob, key: saved.key, accountID: "someone-else") }
        let bytes = try #require(Data(base64URL: saved.blob))
        // Its number, the start and end of the log, and the seal. LocksTests changes every byte of a short one.
        for place in [1, 13, bytes.count / 2, bytes.count - 17, bytes.count - 1] {
            var changed = bytes
            changed[place] ^= 1
            #expect(throws: (any Error).self) { try LogLock.open(changed.base64URL, key: saved.key, accountID: saved.account) }
        }
    }
}
