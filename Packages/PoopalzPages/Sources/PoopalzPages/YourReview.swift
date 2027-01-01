#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

/// Your review: your year, a card at a time. Nobody has described it yet.
struct YourReview: Page {
    init(given: Value, now: Date) {}

    mutating func hear(_ event: Event, now: Date) -> Job? { nil }

    func page(now: Date) -> Node { unmade("Your review", "review") }
}
