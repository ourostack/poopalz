#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

/// Got an idea?: the suggestion board. Nobody has described it yet.
struct Ideas: Page {
    init(given: Value, now: Date) {}

    mutating func hear(_ event: Event, now: Date) -> Job? { nil }

    func page(now: Date) -> Node { unmade("Got an idea?", "ideas") }
}
