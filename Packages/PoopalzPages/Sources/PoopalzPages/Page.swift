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

/// Where a page sends the person.
enum Go: Equatable {
    /// To another page in place of this one, by its name in `Pages`.
    case to(String)
    /// To a page or a sheet over this one, which stays as it is underneath.
    case open(String)
    /// Back to what is under this one.
    case back
}

/// One page, or a sheet over one, whose `page` is then a `Screen.Sheet`. How to add one is in pages/README.md.
protocol Page {
    /// Hears what somebody did, and may ask the host for something.
    mutating func hear(_ event: Event, now: Date) -> Job?
    mutating func answer(_ id: String, _ outcome: Outcome, now: Date) -> Job?
    func page(now: Date) -> Node
    /// When something on the page next reads differently.
    func nextChange(after now: Date) -> Date?
    /// Where typing should go, read once.
    mutating func takeFocus() -> String?
    /// Where to go after what just happened, read once.
    mutating func takeGo() -> Go?
}

extension Page {
    mutating func answer(_ id: String, _ outcome: Outcome, now: Date) -> Job? { nil }
    func nextChange(after now: Date) -> Date? { nil }
    mutating func takeFocus() -> String? { nil }
    mutating func takeGo() -> Go? { nil }
}

/// A page nobody has described yet.
func unmade(_ title: String, _ id: String) -> Node {
    Node("Stack", id, [:], [
        Node("Heading", "\(id)-title", ["text": .text(title), "level": 2]),
        Node("Text", "\(id)-unmade", ["text": "Nobody has drawn this page yet.", "tone": "muted"]),
    ])
}
