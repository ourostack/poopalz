#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

/// Export: your log as a spreadsheet or a report. Nobody has described it yet.
struct Export: Page {
    init(given: Value, now: Date) {}

    mutating func hear(_ event: Event, now: Date) -> Job? { nil }

    func page(now: Date) -> Node { unmade("Export", "export") }
}
