#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

/// Hello: what somebody new meets before the wheel. Nobody has described it yet.
struct FirstRun: Page {
    init(given: Value, now: Date) {}

    mutating func hear(_ event: Event, now: Date) -> Job? { nil }

    func page(now: Date) -> Node { unmade("Hello", "hello") }
}
