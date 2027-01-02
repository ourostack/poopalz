#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif
import PoopalzRules

/// Something a person did to a part of the page, by the part's id. A page also hears one called `shown`, with its own name for the
/// id: when it opens, when the app comes back to the front with it on the screen, and when a link names it. `value` is then what
/// the link says after its `?`, as texts.
///
/// Every open page hears these too, also under another one or in a tab that isn't showing, for work it has going:
/// - `again`, when the signal is back or the app comes to the front, to try what didn't work
/// - `due`, when a time some page gave in `nextWork` has come
/// - `news`, with the name of the page whose `takeNews` it was for its id, and what that page said
/// - `folded`, when a phone that folds, such as an iPhone Duo, has been folded shut or is no longer. `isFoldedShut` then says which
/// - `errand`, with the errand's id, for what the system did or got for us while nobody was looking. It can come twice.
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
    /// A tab's page, such as `drop`, shows in the frame, and whatever was over the frame closes.
    case to(String, given: Value = .nothing)
    /// To a page or a sheet over this one, which stays as it is underneath.
    case open(String, given: Value = .nothing)
    /// To a page with nothing under it, for when there's no way back to what was open, such as after signing out.
    case start(String, given: Value = .nothing)
    /// Back to what is under this one, which hears an event called `returned` with this page's name for its id and `said`.
    /// With nothing under it, to the page the app starts with.
    case back(said: Value = .nothing)
}

/// One page, or a sheet over one, whose `page` is then a `Screen.Sheet`. How to add one is in pages/README.md.
protocol Page {
    /// It's on the cover screen of a phone that is folded shut: an iPhone Duo, or an Android one that folds. Set as the page opens
    /// and before it hears `folded`. Half folded isn't shut, and neither is a phone that doesn't fold. A page that looks the same either way leaves this out.
    var isFoldedShut: Bool { get set }
    /// For a tab's page that a person can pull down for what's new: whether that's on its way. It hears `refresh` when they do.
    /// Nothing when there's nothing new to get.
    var isRefreshing: Bool? { get }
    /// Hears what somebody did, and may ask the host for something.
    mutating func hear(_ event: Event, now: Date) -> Job?
    mutating func answer(_ id: String, _ outcome: Outcome, now: Date) -> Job?
    func page(now: Date) -> Node
    /// When something on the page next reads differently.
    func nextChange(after now: Date) -> Date?
    /// It's this late now, and the page is on the screen. Comes after everything that happens, and when `nextChange` is due,
    /// for a page that does something by itself, such as close.
    mutating func passed(now: Date)
    /// Where typing should go, read once.
    mutating func takeFocus() -> String?
    /// What a screen reader says now, read once. For news that nobody who can't see the page would hear of otherwise.
    mutating func takeSay() -> String?
    /// Where to go after what just happened, read once.
    mutating func takeGo() -> Go?
    /// When it has something to do, whether it's on the screen or not. It hears `due` then.
    func nextWork(after now: Date) -> Date?
    /// Something for the other open pages to know, read once. They hear it as `news`, those that just opened too.
    mutating func takeNews() -> Value?
    /// The errands it has dealt with, by their ids, read once. The host forgets each when the saves asked for so far have worked.
    mutating func takeErrandsDone() -> [String]
    /// What to add to the day's totals, read once. Nothing is sent while the person has that off.
    mutating func takeCounts() -> [ProductEvent]
}

extension Page {
    var isFoldedShut: Bool { get { false } set {} }
    var isRefreshing: Bool? { nil }
    mutating func answer(_ id: String, _ outcome: Outcome, now: Date) -> Job? { nil }
    func nextChange(after now: Date) -> Date? { nil }
    mutating func passed(now: Date) {}
    mutating func takeFocus() -> String? { nil }
    mutating func takeSay() -> String? { nil }
    mutating func takeGo() -> Go? { nil }
    func nextWork(after now: Date) -> Date? { nil }
    mutating func takeNews() -> Value? { nil }
    mutating func takeErrandsDone() -> [String] { [] }
    mutating func takeCounts() -> [ProductEvent] { [] }
}

/// A page nobody has described yet. A button with the id `back` goes back on any page.
func unmade(_ title: String, _ id: String) -> Node {
    Node("Stack", id, [:], [
        Node("Heading", "\(id)-title", ["text": .text(title), "level": 2]),
        Node("Text", "\(id)-unmade", ["text": "Nobody has drawn this page yet.", "tone": "muted"]),
    ] + (Frame.Tab(page: id) == nil ? [Node("Screen.Button", "back", ["label": "Back"])] : []))
}
