#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

/// Pooping?: telling your pals by itself when you're on the toilet. Nobody has described it yet.
struct PoopingAsk: Page {
    init(given: Value, now: Date) {}

    mutating func hear(_ event: Event, now: Date) -> Job? { nil }

    func page(now: Date) -> Node { unmade("pooping?", "pooping") }
}
