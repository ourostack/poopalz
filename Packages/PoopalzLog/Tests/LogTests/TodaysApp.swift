#if canImport(PoopalzCore)
import CryptoKit
import Foundation
@testable import PoopalzCore

/// The iPhone app's own locks, in a file of their own because both packages name some things alike.
enum TodaysApp {
    static func open(_ blob: String, key: Data, accountID: String) throws -> GutLog {
        try LogSeal.open(blob, key: SymmetricKey(data: key), accountID: accountID)
    }

    static func opensTheSame(_ one: String, _ other: String, key: Data, accountID: String) throws -> Bool {
        let key = SymmetricKey(data: key)
        return try LogSeal.open(one, key: key, accountID: accountID) == LogSeal.open(other, key: key, accountID: accountID)
    }
}
#endif
