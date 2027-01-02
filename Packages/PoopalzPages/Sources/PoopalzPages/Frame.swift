#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

/// Poopalz: Drop, Feed, Pals and Me, and the page of the one that's showing, each from its own file. The app opens on it, and
/// whoever names a tab's page, such as `/pals`, gets this with that tab chosen. So does `frame?tab=pals`.
///
/// A page stays as you left it while another tab shows. It hears `shown` each time its tab comes up, not only the first.
///
/// Opened by itself, it goes to first run unless somebody is signed in and has been through it, as the iPhone app does. Where
/// nothing is kept, such as the web for now, and for a link that names a tab, whoever is made up is there.
///
/// First run's "pooping?" comes before the tabs until it's answered, also when the app was closed meanwhile. Until the phone has
/// said whether it still waits and who's here, nothing shows, or the wheel would flash by. Whatever takes you to a tab, such as a link, ends it.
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
        /// On the bar over its page.
        var title: String {
            switch self {
            case .drop: "Poopalz"
            case .feed: "The Toilet"
            case .pals: "My Pals"
            case .me: "Me"
            }
        }
        var icon: String {
            switch self {
            case .drop: "target"
            case .feed: "chat"
            case .pals: "people"
            case .me: "person"
            }
        }
    }

    /// How much of the frame this platform's kit draws. One that doesn't know a part draws nothing at all.
    enum Kit {
        /// No bar or tabs yet: ourostack/ouro-ui-apple#919 and #922.
        case plain
        /// The bar. Its tabs are ourostack/ouro-ui#7855.
        case bar
        case barAndTabs

        #if os(Android)
        static let here = Self.barAndTabs
        #elseif os(WASI)
        static let here = Self.bar
        #else
        static let here = Self.plain
        #endif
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
    private enum Offer {
        /// The phone hasn't said whether it still waits for an answer, and if not, who is signed in and whether they've been through
        /// first run.
        case unknown, asking, whose, welcomed
        /// It shows over this.
        case showing
        /// Not to be shown again, which the phone has yet to hear.
        case ended
        case gone
    }
    private var offer: Offer
    /// The phone had none, so there's nothing for it to forget.
    private var hadNoOffer = false
    /// What a tab asked for as it showed, which goes out once the phone has forgotten the offer.
    private var held: Job?
    /// Here because the frame stays open under the other pages, so there's only ever one sending.
    private var times = NewTimes()
    private var latest: Date
    private let kit: Kit
    private let find: @Sendable (String, Value, Date) -> (any Page)?

    init(given: Value, now: Date) { self.init(given: given, now: now) { Pages.open($0, given: $1, now: $2) } }

    /// With pages of its own, for a test.
    init(given: Value, now: Date, kit: Kit = .here, find: @escaping @Sendable (String, Value, Date) -> (any Page)?) {
        let asked = given["tab"]?.text.flatMap(Tab.init(rawValue:))
        (self.kit, self.find, latest, offer) = (kit, find, now, asked == nil ? .unknown : .ended)
        if let asked { tab = asked }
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
        // The platform's own tabs say by themselves which one is showing.
        if event.name == "select", event.id == Self.id {
            guard let chosen = Tab.allCases.first(where: { $0.id == event.value["tab"]?.text }), chosen != tab else { return nil }
            return show(chosen, now: now)
        }
        if event.name == "shown" {
            if event.value["tab"] == nil {
                switch offer {
                case .unknown:
                    offer = .asking
                    return Job(id: Self.offerJob, work: .read(setting: PoopingAsk.offerKey))
                case .asking, .whose, .welcomed: return nil
                case .showing, .ended, .gone: break
                }
            }
            return show(event.value["tab"]?.text.flatMap(Tab.init(rawValue:)) ?? tab, saying: event.value, now: now)
        }
        // The phone's own back.
        if event.name == "returned", offer == .showing { return show(tab, now: now) }
        return ours(pages[tab]?.hear(event, now: now), for: tab)
    }

    /// Has a tab's page hear something that isn't about what's on the screen, if it has been opened.
    mutating func tell(_ tab: Tab, _ event: Event, now: Date) -> Job? {
        latest = now
        return ours(pages[tab]?.hear(event, now: now), for: tab)
    }

    /// What all its tabs hear about may be for the frame too.
    mutating func overhear(_ event: Event) { times.hear(event) }

    /// What the frame asks for itself, next to what its tabs do. Nothing until it's clear who's here.
    mutating func takeJob() -> Job? { [.ended, .gone].contains(offer) ? times.takeJob() : nil }

    /// Goes to a tab. Its page stays as you left it, unless there's something new it needs to know.
    mutating func choose(_ next: Tab, given: Value = .nothing, now: Date) {
        (tab, isUntold) = (next, true)
        endOffer()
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
        endOffer()
        if pages[next] == nil { open(next, now: now) }
        let job = ours(pages[next]?.hear(Event(id: next.page, name: "shown", value: value), now: now), for: next)
        guard offer == .ended else { return job }
        // First, because a tab's page can have many jobs, and an app closed during them would show the offer again.
        (offer, held) = (.gone, job)
        return Job(id: Self.forgetJob, work: .delete(setting: PoopingAsk.offerKey))
    }

    private mutating func endOffer() { if offer != .gone { offer = .ended } }

    private static let id = "frame"
    private static let offerJob = "frame-offer", accountJob = "frame-account", welcomedJob = "frame-welcomed", forgetJob = "frame-offer-forget"

    /// Two tabs may call their jobs the same, so each goes out with its tab's name and number before it.
    private func ours(_ job: Job?, for tab: Tab) -> Job? { job.map { Job(id: "\(tab.rawValue)/\(numbers[tab] ?? 0)/\($0.id)", work: $0.work) } }

    /// The tab that asked may not be the one showing by now.
    mutating func answer(_ id: String, _ outcome: Outcome, now: Date) -> Job? {
        latest = now
        if NewTimes.isMine(id) { return times.answer(id, outcome) }
        switch (id, offer) {
        case (Self.accountJob, .whose):
            guard outcome == .failed("unsupported") || YouAndPals.Who(outcome, before: .nobody) != .nobody else {
                go = .start("hello")
                return nil
            }
            offer = .welcomed
            return Job(id: Self.welcomedJob, work: .read(setting: SavedAccount.onboarded))
        case (Self.welcomedJob, .welcomed):
            if outcome == .failed("missing") || outcome == .failed("damaged") || outcome == .value(.flag(false), bytes: []) {
                go = .start("hello", given: .fields(["again": .flag(true)]))
                return nil
            }
            // Not shown now is never shown, so it can't turn up over the tabs some other day.
            offer = hadNoOffer ? .gone : .ended
            return show(tab, now: now)
        default: break
        }
        if id == Self.offerJob {
            guard offer == .asking else { return nil }
            if case .value(let saved, _) = outcome, let saved = saved.text {
                offer = .showing
                go = .open("pooping", given: .fields(["firstRun": .flag(true), "offer": .text(saved)]))
                return nil
            }
            (offer, hadNoOffer) = (.whose, outcome == .failed("missing"))
            return Job(id: Self.accountJob, work: .read(setting: SavedAccount.account))
        }
        if id == Self.forgetJob {
            // Tried again the next time a tab shows.
            if case .failed(let why) = outcome, !["missing", "unsupported"].contains(why) { offer = .ended }
            defer { held = nil }
            return held
        }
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

    func nextWork(after now: Date) -> Date? { pages.values.compactMap { $0.nextWork(after: now) }.min() }

    mutating func takeNews(of tab: Tab) -> Value? { pages[tab]?.takeNews() }

    mutating func takeErrandsDone() -> [String] { Tab.allCases.flatMap { pages[$0]?.takeErrandsDone() ?? [] } }

    func nextChange(after now: Date) -> Date? { pages[tab]?.nextChange(after: now) }
    mutating func passed(now: Date) {
        latest = now
        pages[tab]?.passed(now: now)
    }

    // MARK: The page

    /// The tabs are buttons where the kit has none of its own.
    func page(now: Date) -> Node {
        if [.unknown, .asking, .whose, .welcomed, .showing].contains(offer) { return Node("Stack", Self.id) }
        let shown = pages[tab].map { [$0.page(now: now)] } ?? []
        switch kit {
        case .plain: return Node("Stack", Self.id, ["gap": "medium"], [buttons] + shown)
        case .bar: return titled(Self.id, [buttons] + shown.map(\.untitled))
        case .barAndTabs:
            return Node("Screen.TabView", Self.id, ["label": "Main", "current": .text(tab.id)], Tab.allCases.map { one in
                Node("Screen.Tab", one.id, ["label": .text(one.label), "icon": .text(one.icon)],
                     one == tab ? [titled("\(one.id)-page", shown.map(\.untitled))] : [])
            })
        }
    }

    private func titled(_ id: String, _ children: [Node]) -> Node {
        Node("Screen.Page", id, ["title": .text(tab.title), "fill": .text(Self.brown)], children)
    }

    /// `Palette.brown` in the iPhone app.
    private static let brown = "#71421D"

    private var buttons: Node {
        Node("Stack", "frame-tabs", ["direction": "horizontal", "gap": "small"], Tab.allCases.map { one in
            Node("Screen.Button", one.id, ["label": .text(one.label), "size": "sm", "variant": one == tab ? "solid" : "plain"]
                .merging(one == tab ? ["@label": .text("\(one.label), showing")] : [:]) { $1 })
        })
    }
}

private extension Node {
    /// Without its own title, which the bar over it says. The kits refuse a page that has both.
    var untitled: Node {
        var node = self
        node.children.removeAll { $0.component == "Heading" && $0.props["level"] == 1 }
        return node
    }
}
