#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

/// Something a person did to a part of the page, by the part's id.
struct Event {
    var id: String
    /// What the part calls it, such as `press`. A part's spec in ouro-ui-core lists its events.
    var name: String
    /// What a field says now.
    var text: String?
    /// Which of a field's edits this is.
    var edit: Int?
}

/// One page, or a sheet over one. How to add one is in pages/README.md.
protocol Page {
    /// Hears what somebody did, and may ask the host for something.
    mutating func hear(_ event: Event, now: Date) -> Job?
    mutating func answer(_ id: String, _ outcome: Outcome, now: Date) -> Job?
    func page(now: Date) -> Node
    /// When something on the page next reads differently.
    func nextChange(after now: Date) -> Date?
    /// Where typing should go, read once.
    mutating func takeFocus() -> String?
    /// The name of the page that comes after this one, once this one is done.
    var next: String? { get }
}

extension Page {
    mutating func answer(_ id: String, _ outcome: Outcome, now: Date) -> Job? { nil }
    func nextChange(after now: Date) -> Date? { nil }
    mutating func takeFocus() -> String? { nil }
    var next: String? { nil }
}
