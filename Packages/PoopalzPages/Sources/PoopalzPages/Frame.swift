#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

/// Poopalz: Drop, Feed, Pals and Me, and the page of the one that's showing, each from its own file. The app opens on it, and
/// whoever names a tab's page, such as `/pals`, gets this with that tab chosen. So does `frame?tab=pals`.
///
/// A page stays as you left it while another tab shows. It hears `shown` each time its tab comes up, not only the first.
struct Frame: Page {
    enum Tab: String, CaseIterable {
        case drop, feed, pals, me

        /// The one that holds this page, by its name in `Pages`.
        init?(page: String) {
            guard let tab = Self.allCases.first(where: { $0.page == page }) else { return nil }
            self = tab
        }

        /// Its name in `Pages`.
        var page: String { self == .feed ? "toilet" : rawValue }
        var label: String { rawValue.prefix(1).uppercased() + rawValue.dropFirst() }
        var id: String { "frame-\(rawValue)" }
    }

    private(set) var tab = Tab.drop
    /// The ones that have been opened.
    private var pages: [Tab: any Page] = [:]
    /// Which of its tab's pages each one is, so an answer never reaches one that took its place.
    private var numbers: [Tab: Int] = [:]
    private var say: String?
    private var go: Go?
    /// The tab that's showing has come up and hasn't heard `shown`. `Brain` then has the frame hear it.
    private(set) var isUntold = false
    private var latest: Date
    private let find: @Sendable (String, Value, Date) -> (any Page)?

    init(given: Value, now: Date) { self.init(given: given, now: now) { Pages.open($0, given: $1, now: $2) } }

    /// With pages of its own, for a test.
    init(given: Value, now: Date, find: @escaping @Sendable (String, Value, Date) -> (any Page)?) {
        (self.find, latest) = (find, now)
        if let asked = given["tab"]?.text.flatMap(Tab.init(rawValue:)) { tab = asked }
        open(tab, now: now)
    }

    private mutating func open(_ tab: Tab, given: Value = .nothing, now: Date) {
        pages[tab] = find(tab.page, given, now)
        numbers[tab, default: 0] += 1
    }

    // MARK: What happens

    mutating func hear(_ event: Event, now: Date) -> Job? {
        latest = now
        if event.name == "press", let pressed = Tab.allCases.first(where: { $0.id == event.id }) {
            guard pressed != tab else { return nil }
            say = pressed.label
            return show(pressed, now: now)
        }
        if event.name == "shown" {
            return show(event.value["tab"]?.text.flatMap(Tab.init(rawValue:)) ?? tab, saying: event.value, now: now)
        }
        return ours(pages[tab]?.hear(event, now: now), for: tab)
    }

    /// Goes to a tab. Its page stays as you left it, unless there's something new it needs to know.
    mutating func choose(_ next: Tab, given: Value = .nothing, now: Date) {
        (tab, isUntold) = (next, true)
        if pages[next] == nil || given != .nothing { open(next, given: given, now: now) }
    }

    /// A tab's page that sends you to another tab's page chooses that tab. Anything else is for whoever holds the frame.
    private mutating func follow(now: Date) {
        go = pages[tab]?.takeGo() ?? go
        switch go {
        case .to(let name, let given), .open(let name, let given):
            guard let next = Tab(page: name) else { return }
            go = nil
            choose(next, given: given, now: now)
        case .start, .back, nil: break
        }
    }

    private mutating func show(_ next: Tab, saying value: Value = .nothing, now: Date) -> Job? {
        (tab, isUntold) = (next, false)
        if pages[next] == nil { open(next, now: now) }
        return ours(pages[next]?.hear(Event(id: next.page, name: "shown", value: value), now: now), for: next)
    }

    /// Two tabs may call their jobs the same, so each goes out with its tab's name and number before it.
    private func ours(_ job: Job?, for tab: Tab) -> Job? { job.map { Job(id: "\(tab.rawValue)/\(numbers[tab] ?? 0)/\($0.id)", work: $0.work) } }

    /// The tab that asked may not be the one showing by now.
    mutating func answer(_ id: String, _ outcome: Outcome, now: Date) -> Job? {
        latest = now
        let parts = id.split(separator: "/", maxSplits: 2, omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 3, let asked = Tab(rawValue: parts[0]), Int(parts[1]) == numbers[asked] else { return nil }
        return ours(pages[asked]?.answer(parts[2], outcome, now: now), for: asked)
    }

    /// Only the one that's showing sends you anywhere. Another's waits until you're back on its tab.
    mutating func takeGo() -> Go? {
        follow(now: latest)
        defer { go = nil }
        return go
    }

    mutating func takeFocus() -> String? { pages[tab]?.takeFocus() }

    mutating func takeSay() -> String? {
        defer { say = nil }
        return pages[tab]?.takeSay() ?? say
    }

    func nextChange(after now: Date) -> Date? { pages[tab]?.nextChange(after: now) }
    mutating func passed(now: Date) {
        latest = now
        pages[tab]?.passed(now: now)
    }

    // MARK: The page

    /// The tabs are buttons until every kit draws `Screen.TabView`.
    func page(now: Date) -> Node {
        let tabs = Tab.allCases.map { one in
            Node("Screen.Button", one.id, ["label": .text(one.label), "size": "sm", "variant": one == tab ? "solid" : "plain"]
                .merging(one == tab ? ["@label": .text("\(one.label), showing")] : [:]) { $1 })
        }
        return Node("Stack", "frame", ["gap": "medium"], [Node("Stack", "frame-tabs", ["direction": "horizontal", "gap": "small"], tabs)]
            + (pages[tab].map { [$0.page(now: now)] } ?? []))
    }
}
