#if LEAN
import FoundationEssentials
#else
import Foundation
#endif
#if canImport(Android)
import Android
#elseif canImport(WASILibc)
import WASILibc
#elseif canImport(Glibc)
import Glibc
#endif

public enum PoopalzServiceError: Error, Equatable, Sendable {
    case api(status: Int, code: String, message: String), signedOut, unreachable, badResponse
}
public struct Says: Codable, Sendable, Equatable { public var line: Int?; public var words: String? }
#if LEAN
// FoundationEssentials has no character sets.
enum Trim { case whitespacesAndNewlines }
extension String {
    func trimmingCharacters(in _: Trim) -> String {
        var s = self[...]
        while s.first?.isWhitespace == true { s.removeFirst() }
        while s.last?.isWhitespace == true { s.removeLast() }
        return String(s)
    }
}
#endif
