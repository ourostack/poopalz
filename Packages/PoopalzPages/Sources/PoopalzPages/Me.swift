#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

/// Me: your profile, your counts and your badges. Nobody has described it yet.
struct Me: Page {
    init(given: Value, now: Date) {}

    mutating func hear(_ event: Event, now: Date) -> Job? { nil }

    func page(now: Date) -> Node { unmade("Me", "me") }
}
