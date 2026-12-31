#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

/// Your log: everything you've dropped, for you only. Nobody has described it yet.
struct LogBook: Page {
    init(given: Value, now: Date) {}

    mutating func hear(_ event: Event, now: Date) -> Job? { nil }

    func page(now: Date) -> Node { unmade("Your log", "log") }
}
