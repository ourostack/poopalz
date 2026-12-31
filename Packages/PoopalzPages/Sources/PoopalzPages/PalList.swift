#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

/// Pals: who your pals are, and asking more of them. Nobody has described it yet.
struct PalList: Page {
    init(given: Value, now: Date) {}

    mutating func hear(_ event: Event, now: Date) -> Job? { nil }

    func page(now: Date) -> Node { unmade("Pals", "pals") }
}
