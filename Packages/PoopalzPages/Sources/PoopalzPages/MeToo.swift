#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

/// Me too!: what you're having as well. Nobody has described it yet.
struct MeToo: Page {
    init(given: Value, now: Date) {}

    mutating func hear(_ event: Event, now: Date) -> Job? { nil }

    func page(now: Date) -> Node { unmade("Me too!", "metoo") }
}
