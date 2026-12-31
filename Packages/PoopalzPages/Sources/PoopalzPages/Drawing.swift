#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

/// A drawing: a reaction you draw. Nobody has described it yet.
struct Drawing: Page {
    init(given: Value, now: Date) {}

    mutating func hear(_ event: Event, now: Date) -> Job? { nil }

    func page(now: Date) -> Node { unmade("A drawing", "drawing") }
}
