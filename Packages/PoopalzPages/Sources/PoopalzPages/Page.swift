#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

/// Who is signed in on this device. Nobody is while `token` is nil.
struct Session: Equatable {
    /// What the server knows them by, for a request's `authorization`.
    var token: String?
    /// Their account's id.
    var account: String?
    /// The device has a sign-in, or may have one, that it couldn't open yet. It's worth waiting for before saying nobody is in.
    var isUnsure = false
}

/// Something a person did to a part of the page, by the part's id.
struct Event {
    var id: String
    /// What the part calls it, such as `press`. A part's spec in ouro-ui-core lists its events.
    var name: String
    /// What it says, in the fields its spec lists, such as `value["tab"]?.text`.
    var value = Value.nothing

    /// What a field says now, and which of its edits this is.
    var text: String? { value["text"]?.text }
    var edit: Int? { value["edit"]?.number.flatMap { Int(exactly: $0) } }
}

/// Where a page sends the person.
enum Go: Equatable {
    /// To another page in place of this one, by its name in `Pages`. `given` is what it needs to know, such as which entry.
    case to(String, given: Value = .nothing)
    /// To a page or a sheet over this one, which stays as it is underneath.
    case open(String, given: Value = .nothing)
    /// Back to what is under this one, which hears an event called `returned` with this page's name for its id and `said`.
    case back(said: Value = .nothing)
}

/// One page, or a sheet over one, whose `page` is then a `Screen.Sheet`. How to add one is in pages/README.md.
protocol Page {
    /// Comes once the page is open and the device has said who is signed in, and again when that changes.
    /// The place to ask for what it shows.
    mutating func begin(_ session: Session, now: Date) -> Job?
    /// The network is back or the app came to the front, so what couldn't be reached is worth another try.
    mutating func reach(now: Date) -> Job?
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
    mutating func begin(_ session: Session, now: Date) -> Job? { nil }
    mutating func reach(now: Date) -> Job? { nil }
    mutating func answer(_ id: String, _ outcome: Outcome, now: Date) -> Job? { nil }
    func nextChange(after now: Date) -> Date? { nil }
    mutating func takeFocus() -> String? { nil }
    mutating func takeGo() -> Go? { nil }
}

/// A page nobody has described yet. A button with the id `back` goes back on any page.
func unmade(_ title: String, _ id: String) -> Node {
    Node("Stack", id, [:], [
        Node("Heading", "\(id)-title", ["text": .text(title), "level": 2]),
        Node("Text", "\(id)-unmade", ["text": "Nobody has drawn this page yet.", "tone": "muted"]),
        Node("Screen.Button", "back", ["label": "Back"]),
    ])
}
