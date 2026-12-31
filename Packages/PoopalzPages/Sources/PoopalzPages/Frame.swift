#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

/// Poopalz: the tabs, and the page each one shows. Nobody has described it yet.
struct Frame: Page {
    init(given: Value, now: Date) {}

    mutating func hear(_ event: Event, now: Date) -> Job? { nil }

    func page(now: Date) -> Node { unmade("Poopalz", "frame") }
}
