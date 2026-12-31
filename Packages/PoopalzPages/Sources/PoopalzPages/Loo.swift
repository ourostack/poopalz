#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

/// The loo: you and your pals on the toilet at the same time. Nobody has described it yet.
struct Loo: Page {
    init(given: Value, now: Date) {}

    mutating func hear(_ event: Event, now: Date) -> Job? { nil }

    func page(now: Date) -> Node { unmade("The loo", "loo") }
}
