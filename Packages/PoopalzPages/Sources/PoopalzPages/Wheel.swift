#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

/// Drop: the wheel, who gets it, and what they get. Nobody has described it yet.
struct Wheel: Page {
    init(given: Value, now: Date) {}

    mutating func hear(_ event: Event, now: Date) -> Job? { nil }

    func page(now: Date) -> Node { unmade("Drop", "drop") }
}
